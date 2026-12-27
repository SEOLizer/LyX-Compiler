#!/usr/bin/env bash
# tests/fdc_redundant_3778_test.sh -- #3778: @redundant als getrennte Pflichten
# D1..D5 im Belegbericht; D01..D05 am fertigen x86-64-Erzeugnis.
# Lagen der Kopien: global +0/+4096/+8192 (#2916), lokal +0/+8/+16 ab @name.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "HINWEIS: nur x86-64 Linux"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1
baue() { local q="$1" z="$2"; shift 2; "$LYXC" --std-path="$ROOT" "$q" -o "$z" "$@" > "$z.log" 2>&1; }

# ── D01: jedes Bit, jede Kopie, global und lokal ─────────────────────────────
# <name> <Deklaration oben> <Deklaration in main> <Abstand>
sweep() {
  cat > "$1.lyx" <<LYX
import std.io;
$2
fn main(): int64 {
  $3
  var p: int64 := @k;
  var falsch: int64 := 0;
  var lauf: int64 := 0;
  var kopie: int64 := 0;
  while (kopie < 3) {
    var bit: int64 := 0;
    while (bit < 64) {
      k := 1234567890123;
      var z: int64 := p + kopie * $4;
      poke64(z, peek64(z) ^ (1 << bit));
      var gelesen: int64 := k;
      if (gelesen != 1234567890123) { falsch := falsch + 1; }
      if (peek64(p) != 1234567890123 || peek64(p + $4) != 1234567890123 || peek64(p + 2 * $4) != 1234567890123) { falsch := falsch + 1; }
      lauf := lauf + 1;
      bit := bit + 1;
    }
    kopie := kopie + 1;
  }
  PrintInt(lauf); PrintStr(" "c); PrintInt(falsch); PrintStrLn(""c);
  return 0;
}
LYX
  baue "$1.lyx" "$1" || { no "$1" "$(tail -3 "$1.log")"; return; }
  out="$(timeout 5 "./$1" 2>&1)"
  [ "$out" = "192 0" ] && ok || no "D01 $1" "$out"
}
sweep d01_global '@redundant var k: int64 := 1;' '' 4096
sweep d01_lokal  '' '@redundant var k: int64 := 1;' 8
# Gegenprobe: ohne @redundant erkennt derselbe Lauf die Stoerung
sed 's/@redundant //' d01_lokal.lyx > d01_ohne.lyx
baue d01_ohne.lyx d01_ohne && { out="$(timeout 5 ./d01_ohne 2>&1)"; [ "$out" != "192 0" ] && ok || no "D01 Gegenprobe" "$out"; }

# ── D02/D03 ──────────────────────────────────────────────────────────────────
stoer() { # <name> <Stoerung>
  printf 'import std.io;\n@redundant var k: int64 := 11;\nfn main(): int64 {\n  var p: int64 := @k;\n  %s\n  PrintInt(k); PrintStrLn(""c);\n  return 0;\n}\n' "$2" > "$1.lyx"
  baue "$1.lyx" "$1" || { no "$1" "$(tail -3 "$1.log")"; return 1; }
  out="$(timeout 5 "./$1" 2>&1)"; rc=$?
}
stoer d02 'poke64(p, 1); poke64(p + 4096, 2); poke64(p + 8192, 3);' && {
  [ $rc -ne 0 ] && grep -qF 'TMR ohne Mehrheit' <<<"$out" && ok || no "D02" "rc=$rc $out"; }
# D03 ist die Garantiegrenze: zwei gleich falsche Kopien setzen sich durch.
stoer d03 'poke64(p, 9); poke64(p + 4096, 9);' && { [ $rc -eq 0 ] && [ "$out" = 9 ] && ok || no "D03" "rc=$rc $out"; }

# ── D04: Reparatur zwischen Schreibzugriffen ─────────────────────────────────
cat > d04.lyx <<'LYX'
import std.io;
// Ungeschuetzt: die Reparatur laeuft zwischen den drei Schreibzugriffen.
var a: int64 := 1;
var b: int64 := 1;
var c: int64 := 1;
fn main(): int64 {
  a := 2;
  if (b == c) { a := b; }      // Leser repariert A auf den alten Wert
  b := 2;
  c := 2;
  if (a == b && b == c) { PrintStrLn("konsistent"c); } else { PrintStrLn("verletzt"c); }
  return 0;
}
LYX
baue d04.lyx d04 && { [ "$(./d04)" = verletzt ] && ok || no "D04 ungeschuetzt" "$(./d04)"; }
# geschuetzt separat: Signalbehandler liest waehrend des Schreibens (#4022/#4044)
if LYXC="$LYXC" timeout 600 bash "$ROOT/tests/tmr_unterbrechung_4022_test.sh" > d04g.log 2>&1; then ok; else no "D04 geschuetzt" "$(tail -3 d04g.log)"; fi

# ── Bericht: D1..D5 getrennt ─────────────────────────────────────────────────
printf 'import std.io;\n@redundant var g: int64 := 1;\nfn main(): int64 {\n  @redundant var k: int64 := 2;\n  g := g + k;\n  return 0;\n}\n' > r.lyx
# status <bericht> <symbol> -> "d1 d2 d3 d4 d5"
status() {
  python3 -I -c 'import json,sys
o={p["id"]:p for p in json.load(open(sys.argv[1]))["obligations"]}
print(" ".join(o["%s/redundant_d%d"%(sys.argv[2],i)]["status"] for i in range(1,6)))' "$1" "$2"
}
if command -v python3 >/dev/null; then
  baue r.lyx r --verify-tmr --evidence-report v.json || no "Bericht Bau" "$(tail -3 r.log)"
  s="$(status v.json r.g)";      [ "$s" = "PASS PASS UNPROVEN UNPROVEN UNPROVEN" ] && ok || no "global, --verify-tmr" "$s"
  s="$(status v.json r.main.k)"; [ "$s" = "UNPROVEN PASS UNPROVEN UNPROVEN UNPROVEN" ] && ok || no "lokal, --verify-tmr" "$s"
  grep -qF 'zwei gleich beschaedigte Kopien oder eine falsche Quelle setzen sich durch' v.json && ok || no "D03 Grenze im Bericht" "fehlt"
  grep -qF 'Selbstheilung zaehlt als Schreibzugriff' v.json && ok || no "D3 Text" "fehlt"
  grep -qF 'keine physische Zuordnung' v.json && ok || no "D05" "Trennung nicht als offen genannt"
  # ohne Zugriffsbilanz kein Beleg fuer D2
  baue r.lyx r --evidence-report o.json; s="$(status o.json r.g)"
  [ "$s" = "PASS UNPROVEN UNPROVEN UNPROVEN UNPROVEN" ] && ok || no "ohne --verify-tmr" "$s"
  # Inline-Assembler kann jede Zelle beschreiben
  sed 's/  g := g + k;/  asm { "nop" }\n&/' r.lyx > a.lyx
  if baue a.lyx a --verify-tmr --evidence-report a.json; then s="$(status a.json a.g)"; [ "$s" = "PASS UNPROVEN UNPROVEN UNPROVEN UNPROVEN" ] && ok || no "asm" "$s"; else no "asm Bau" "$(tail -3 a.log)"; fi
  # Fehlerhafte Variante: Adresse-von umgeht den Voter -> Build mit --verify-tmr scheitert
  sed 's/  g := g + k;/  var q: int64 := @g; poke64(q, 0);\n&/' r.lyx > u.lyx
  ! baue u.lyx u --verify-tmr --evidence-report u.json && [ ! -e u.json ] && ok || no "Umgehung" "$(tail -3 u.log)"
else
  echo "HINWEIS: python3 fehlt, Berichtsfaelle nicht gelaufen"
fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
