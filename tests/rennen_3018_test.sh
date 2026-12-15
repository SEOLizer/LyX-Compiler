#!/usr/bin/env bash
# tests/rennen_3018_test.sh -- Rennennachweis ohne TSAN (#3018).
#
# Es gibt keinen ThreadSanitizer fuer Lyx. Ersatz: Belastungslauf mit vielen
# Wiederholungen, Ergebnis gegen die erwartete Verteilung, und GEGENPROBE gegen
# den bekannten Defekt #3008 (alloc() ohne Schloss, Zeiger doppelt vergeben).
#
# Die Gegenprobe ist die Abnahme: der Test muss den Defekt im VORSTAND finden
# (dfd3ac13f^), sonst taugt er fuer die unbekannten Rennen nicht. Der Vorstand
# wird per git archive in ein Verzeichnis unter build/ gelegt; der Lauf nimmt
# dort die Quelle, nicht den Arbeitsbaum (CWD-Vorrang des Import-Resolvers).
#
# Erwartung:
#   aktueller Stand:  100 von 100 Laeufen ohne Dublette, ohne fremden Inhalt
#   Vorstand:         mindestens 1 von 3 Laeufen mit Dubletten (rot)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/dub.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;

con NT: int64 := 4;
con NM: int64 := 300;

var ergBlock: int64 := 0;
var inhBlock: int64 := 0;
var startTor: int64 := 0;

fn arbeiter(idx: int64): int64 {
  var basis: int64 := ergBlock + idx * NM * 8;
  var ibas:  int64 := inhBlock + idx * NM * 8;
  while (atomic_load(startTor) == 0) { }
  var i: int64 := 0;
  while (i < NM) {
    var p: int64 := alloc(64);
    poke64(basis + i * 8, p);
    if (p != 0) {
      var j: int64 := 0;
      while (j < 64) { poke64(p + j, idx + 1); j := j + 8; }
      poke64(ibas + i * 8, peek64(p + 56));
    }
    i := i + 1;
  }
  return 0;
}

fn main(): int64 {
  ergBlock := mmap(0, NT * NM * 8, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  inhBlock := mmap(0, NT * NM * 8, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  startTor := mmap(0, 4096, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  poke64(startTor, 0);
  var th: int64 := mmap(0, NT * 32, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  var k: int64 := 0;
  while (k < NT) {
    var t: Thread := ThreadCreate(arbeiter as int64, k);
    poke64(th + k * 32, t.handle);
    poke64(th + k * 32 + 8, t.tid);
    poke64(th + k * 32 + 16, t.stack);
    poke64(th + k * 32 + 24, t.stackBytes);
    k := k + 1;
  }
  var los: int64 := atomic_store(startTor, 1);
  k := 0;
  while (k < NT) {
    var tj: Thread;
    tj.handle := peek64(th + k * 32);
    tj.tid    := peek64(th + k * 32 + 8);
    tj.stack  := peek64(th + k * 32 + 16);
    tj.stackBytes := peek64(th + k * 32 + 24);
    ThreadJoin(tj);
    k := k + 1;
  }
  var n: int64 := NT * NM;
  var dub: int64 := 0;
  var nullp: int64 := 0;
  var fremd: int64 := 0;
  var i: int64 := 0;
  while (i < n) {
    var pi: int64 := peek64(ergBlock + i * 8);
    if (pi == 0) { nullp := nullp + 1; }
    var soll: int64 := (i / NM) + 1;
    if (pi != 0 && peek64(inhBlock + i * 8) != soll) { fremd := fremd + 1; }
    var j: int64 := i + 1;
    while (j < n) {
      if (pi != 0 && pi == peek64(ergBlock + j * 8)) { dub := dub + 1; }
      j := j + 1;
    }
    i := i + 1;
  }
  PrintLn("zeiger=" + IntToStr(n) + " dubletten=" + IntToStr(dub) + " null=" + IntToStr(nullp) + " fremdinhalt=" + IntToStr(fremd));
  return 0;
}
EOF

# Vorstand: Quelle aus der Historie, ohne den Arbeitsbaum zu beruehren.
VORSTAND="$ROOT/build/rennen/vorstand"
if git -C "$ROOT" cat-file -e "dfd3ac13f^{commit}" 2>/dev/null; then
  rm -rf "$VORSTAND"; mkdir -p "$VORSTAND"
  git -C "$ROOT" archive "dfd3ac13f^" std | tar -x -C "$VORSTAND"
  VORSTAND_OK=1
else
  VORSTAND_OK=0
fi

# Der Vorstand kennt weder stackBytes noch AllocNebenlaeufigZahl; der Probe
# gleicht dort nur die Felder an, die Speicherreihenfolge bleibt.
grep -v "stackBytes" "$TMP/dub.lyx" > "$TMP/dub_alt.lyx"

uebersetze() { # $1 Quelle, $2 Ziel, $3 std-Wurzel
  ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$3" "$1" -o "$2" ) > "$2.log" 2>&1
}

if uebersetze "$TMP/dub.lyx" "$TMP/dub" "$ROOT"; then
  ok "uebersetzt: Probe gegen den aktuellen Stand"
  ROT=0; DUB_MAX=0
  for i in $(seq 1 100); do
    AUS="$(timeout 20 "$TMP/dub" 2>&1)"
    if ! printf '%s\n' "$AUS" | grep -q '^zeiger=1200 dubletten=0 null=0 fremdinhalt=0$'; then
      ROT=$((ROT+1)); echo "  Lauf $i: $(printf '%s\n' "$AUS" | grep '^zeiger=')"
    fi
  done
  if [ "$ROT" -eq 0 ]; then ok "aktueller Stand: 100 von 100 Laeufen ohne Dublette und ohne fremden Inhalt"
  else nok "aktueller Stand: $ROT von 100 Laeufen rot"; fi
else
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/dub.log" 2>/dev/null)"
fi

if [ "$VORSTAND_OK" -eq 0 ]; then
  echo "UEBERSPRUNGEN Gegenprobe #3008: dfd3ac13f nicht in der Historie"
elif uebersetze "$TMP/dub_alt.lyx" "$TMP/dub_alt" "$VORSTAND"; then
  ROTV=0; DUBS=0
  for i in 1 2 3; do
    AUS="$(timeout 20 "$TMP/dub_alt" 2>&1)"
    D="$(printf '%s\n' "$AUS" | sed -n 's/^zeiger=[0-9]* dubletten=\([0-9]*\).*/\1/p')"
    if [ -n "$D" ] && [ "$D" -gt 0 ]; then ROTV=$((ROTV+1)); DUBS=$D; fi
  done
  if [ "$ROTV" -ge 1 ]; then ok "Gegenprobe: Vorstand reproduziert #3008 ($ROTV von 3 Laeufen mit Dubletten, letzter Lauf $DUBS)"
  else nok "Gegenprobe: Vorstand zeigt keine Dubletten -- der Test findet den bekannten Defekt nicht"; fi
else
  nok "Gegenprobe uebersetzt nicht: $(grep -m1 -i error "$TMP/dub_alt.lyx" "$TMP/dub_alt.log" 2>/dev/null | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
