#!/usr/bin/env bash
# tests/linux32_querschnitt_test.sh — #2555 (Querschnitt 32-Bit-Linux): W^X,
# Stack-Canary, Wertetest gegen x86-64. Ziele: linux-i386 (16), linux-arm32 (15).
#
# Jede Aussage wird am ERZEUGNIS oder an der WIRKUNG gemessen, nicht am Vorhandensein:
#  - W^X: readelf -lW zeigt kein Segment mit W und E zugleich, genau ein RW-Segment.
#  - Canary sauber: gleiche Ausgabe und gleicher Exit-Code wie x86-64.
#  - Canary gebrochen: Globalwert hinter dem Rahmen verstellt (poke64(@g - 8)) -> rc 134
#    und die Meldung "stack smashing detected" auf stderr, wie der x86-64-Pfad.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
SRC="$TMP/src"; mkdir -p "$SRC"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

QEMU_I386="$(command -v qemu-i386 || true)"
QEMU_ARM="$(command -v qemu-arm || true)"

# Programm mit Globalen (W^X-Lage) und Rueckgabe, die vom Globalwert abhaengt.
cat > "$SRC/glob.lyx" <<'LYXEOF'
var g: int64 := 7;
var h: int64;
fn bump(): int64 { g := g + 35; h := h + 1; return g; }
fn main(): int64 {
  var a: int64 := bump();
  PrintLn(a);
  var b: int64 := bump() + h;
  PrintLn(b);
  return h;
}
LYXEOF
# Gebrochener Canary: der Globalwert liegt direkt vor g (Datenanfang + 8 = g).
cat > "$SRC/smash.lyx" <<'LYXEOF'
var g: int64 := 7;
fn f(): int64 { var a: int64 := g; return a + 1; }
fn main(): int64 {
  var x: int64 := f();
  PrintLn(x);
  var p: int64 := @g;
  poke64(p - 8, 12345);
  var y: int64 := f();
  PrintLn(y);
  return 0;
}
LYXEOF

# Erzeugnis je Ziel bauen; $1 Name, $2 --target, $3 Tag.
baue() {  # $1 Name, $2 --target-Wert (leer = Host x86-64), $3 Tag
  local tgs=(); [ -n "$2" ] && tgs=(--target="$2")
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "${tgs[@]}" "$SRC/$1.lyx" -o "$TMP/$1.$3" ) >"$TMP/$1.$3.log" 2>&1
}
# Lauf: Ziel-Erzeugnis unter qemu (sonst nativ, nur i386 auf x86-64), Ausgabe in $TMP.
laufe() {  # $1 Datei, $2 Tag, $3 Lauf-Befehl (leer = nativ)
  if [ -n "$3" ]; then timeout 60 "$3" "$TMP/$1.$2" >"$TMP/$1.$2.out" 2>"$TMP/$1.$2.err"
  else timeout 60 "$TMP/$1.$2" >"$TMP/$1.$2.out" 2>"$TMP/$1.$2.err"; fi
  return $?
}

for paar in "i386:linux-i386:$QEMU_I386" "arm32:linux-arm32:$QEMU_ARM"; do
  tag="${paar%%:*}"; rest="${paar#*:}"; tg="${rest%%:*}"; run="${rest#*:}"
  if [ -n "$run" ] && ! command -v "$run" >/dev/null 2>&1; then nok "$tag: $run fehlt -- Lauf nicht moeglich"; continue; fi
  if [ -z "$run" ] && [ "$tag" = arm32 ]; then nok "$tag: qemu-arm fehlt -- Lauf nicht moeglich"; continue; fi
  if [ "$tag" = i386 ] && [ -z "$run" ]; then run=""; fi

  # 1. W^X am Erzeugnis
  if baue glob "$tg" "$tag"; then
    segs="$(readelf -lW "$TMP/glob.$tag" | grep ' LOAD ')"
    # Flags stehen zwischen memsz und Ausrichtung: "R E" oder "RW" (Spalten 7 bis NF-1).
    flags="$(echo "$segs" | awk '{ f=""; for (i=7; i<NF; i++) f = f $i; print f }')"
    if echo "$flags" | grep >/dev/null -c 'W' && echo "$flags" | grep >/dev/null -c 'E' && echo "$flags" | awk '{ if ($0 ~ /W/ && $0 ~ /E/) bad=1 } END { exit bad ? 0 : 1 }'; then
      nok "$tag: RWX-Segment gefunden: $(echo $flags)"
    else ok "$tag: kein Segment mit W und E zugleich (readelf: $(echo $flags))"; fi
    nrw="$(echo "$flags" | grep -c 'W')"
    if [ "$nrw" -eq 1 ]; then ok "$tag: genau ein beschreibbares Segment (Globals)"
    else nok "$tag: $nrw beschreibbare Segmente, erwartet 1"; fi
  else nok "$tag: Uebersetzung glob fehlgeschlagen: $(head -1 "$TMP/glob.$tag.log")"; fi

  # 2. Canary sauber: Ausgabe und rc wie x86-64
  if baue glob "" x64 && laufe glob x64 ""; then rc_x=0; else rc_x=$?; fi
  if laufe glob "$tag" "$run"; then rc_i=0; else rc_i=$?; fi
  if [ "$rc_i" -eq "$rc_x" ] && cmp -s "$TMP/glob.x64.out" "$TMP/glob.$tag.out"; then
    ok "$tag: Globals + Canary sauber, gleiche Ausgabe und rc ($rc_x) wie x86-64"
  else nok "$tag: Abweichung rc x86-64 $rc_x / $tag $rc_i"; fi

  # 3. Canary gebrochen: Abbruch mit rc 134 und Meldung
  if baue smash "$tg" "$tag"; then
    if laufe smash "$tag" "$run"; then rc_s=0; else rc_s=$?; fi
    if [ "$rc_s" -eq 134 ] && grep -q "stack smashing detected" "$TMP/smash.$tag.err"; then
      ok "$tag: gebrochener Canary -> rc 134 und \"stack smashing detected\""
    else nok "$tag: gebrochener Canary: rc $rc_s, stderr: $(head -c 120 "$TMP/smash.$tag.err")"; fi
    # Gegenprobe: vor dem Verstellen steht die erste Ausgabe
    if [ "$(head -1 "$TMP/smash.$tag.out")" = "8" ]; then ok "$tag: Ausgabe vor dem Abbruch unveraendert (8)"
    else nok "$tag: erste Zeile vor dem Abbruch: $(head -1 "$TMP/smash.$tag.out")"; fi
  else nok "$tag: Uebersetzung smash fehlgeschlagen: $(head -1 "$TMP/smash.$tag.log")"; fi
done

# 4. Zeit: clock_gettime geht ueber clock_gettime64 (strace belegt den Pfad), Wert nahe x86-64.
cat > "$SRC/zeit.lyx" <<'LYXEOF'
import src.std.alloc;
fn main(): int64 {
  var ts: int64 := alloc(16);
  var rc: int64 := clock_gettime(0, ts);
  PrintLn(rc);
  PrintLn(peek64(ts));
  return 0;
}
LYXEOF
if baue zeit "" x64; then laufe zeit x64 ""; s_x=$(sed -n 2p "$TMP/zeit.x64.out"); fi
for paar in "i386:linux-i386:$QEMU_I386:qemu-i386" "arm32:linux-arm32:$QEMU_ARM:qemu-arm"; do
  tag="${paar%%:*}"; rest="${paar#*:}"; tg="${rest%%:*}"; rest="${rest#*:}"; run="${rest%%:*}"; qemu="${rest#*:}"
  [ -n "$run" ] || continue
  if baue zeit "$tg" "$tag"; then
    laufe zeit "$tag" "$run"; rc_z=$?
    s_i="$(sed -n 2p "$TMP/zeit.$tag.out")"
    if [ "$rc_z" -eq 0 ] && [ "$(head -1 "$TMP/zeit.$tag.out")" = "0" ] && [ -n "$s_i" ] && [ -n "${s_x:-}" ]; then
      d=$(( s_i - s_x )); d=${d#-}
      if [ "$d" -le 5 ]; then ok "$tag: clock_gettime(REALTIME) = x86-64 bis auf $d s (Wert $s_i)"
      else nok "$tag: clock_gettime weicht $d s von x86-64 ab"; fi
    else nok "$tag: clock_gettime rc $rc_z, Ausgabe: $(head -c 60 "$TMP/zeit.$tag.out")"; fi
    st="$($qemu -strace "$TMP/zeit.$tag" 2>&1 >/dev/null | grep -c 'clock_gettime64')"
    if [ "$st" -ge 1 ]; then ok "$tag: strace zeigt clock_gettime64 (time64-Raum)"
    else nok "$tag: strace zeigt kein clock_gettime64"; fi
  else nok "$tag: Uebersetzung zeit fehlgeschlagen: $(head -1 "$TMP/zeit.$tag.log")"; fi
done

# 5. Builtin-Zielauskunft: umulhi/rotl32 brechen auf 15/16 frueh MIT NAMEN ab; auf x86-64 gehen sie.
cat > "$SRC/rot.lyx" <<'LYXEOF'
fn main(): int64 {
  var v: int64 := rotl32(1, 3);
  PrintLn(v);
  return 0;
}
LYXEOF
if baue rot "" x64 && laufe rot x64 ""; then ok "x86-64: rotl32 uebersetzt und laeuft (Gegenprobe)"
else nok "x86-64: rotl32 nicht lauffaehig"; fi
for tg in linux-i386 linux-arm32; do
  tag="${tg#linux-}"
  if baue rot "$tg" "$tag"; then nok "$tg: rotl32 wurde uebersetzt, obwohl es nicht umgesetzt ist"
  elif grep -q "'rotl32' ist auf 32-Bit-Linux noch nicht umgesetzt (#2555)" "$TMP/rot.$tag.log"; then
    ok "$tg: rotl32 frueh und mit Namen abgewiesen (#2555)"
  else nok "$tg: unerwartete Meldung: $(head -1 "$TMP/rot.$tag.log")"; fi
done
# 6. --map-file: jede Karten-Adresse zeigt auf einen Funktionsanfang im Erzeugnis.
#    Wert gegen das Erzeugnis: die Bytes an (Adresse - Ladebasis) sind der Prolog.
for paar in "i386:linux-i386:0x08048000:55 89 e5" "arm32:linux-arm32:0x8000:00 48 2d e9"; do
  IFS=: read -r tag tg base pro <<< "$paar"
  if ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" --map-file "$SRC/glob.lyx" -o "$TMP/km.$tag" ) >"$TMP/km.$tag.log" 2>&1; then
    adr="$(awk '$NF == "main" { print $1 }' "$TMP/km.$tag.map")"
    fails=0; cnt=0
    for a in $(awk '$1 ~ /^0x/ && NF == 2 { print $1 }' "$TMP/km.$tag.map"); do
      off=$(( a - base )); cnt=$((cnt+1))
      got="$(od -An -tx1 -j "$off" -N4 "$TMP/km.$tag" | tr -s ' ' | sed 's/^ //; s/ $//')"
      [ "${got:0:${#pro}}" = "$pro" ] || { fails=$((fails+1)); echo "  $a: Bytes '$got', erwartet '$pro'"; }
    done
    if [ "$cnt" -ge 2 ] && [ "$fails" -eq 0 ]; then ok "$tag: --map-file: $cnt Symbole, jeder Eintrag zeigt auf den Prolog ($pro)"
    else nok "$tag: --map-file: $cnt Symbole, $fails ohne Prolog"; fi
    [ -n "$adr" ] && ok "$tag: main in der Karte bei $adr" || nok "$tag: main fehlt in der Karte"
  else nok "$tag: --map-file: $(grep -m1 '^error' "$TMP/km.$tag.log")"; fi
done

# 7. Print-Klassifikation (IR-Weg): Feldelement, Feld und Aufruf-Blatt im Ausdruck.
#    Wert gegen x86-64, je Ziel; vorher: "Print/PrintLn kann den Typ ... nicht bestimmen".
cat > "$SRC/prt.lyx" <<'LYXEOF'
import src.std.alloc;
pub type Huelle = class {
  p: [3]pchar;
  q: [3]int64;
  tag: int64;
}
fn main(): int64 {
  var h: Huelle := new Huelle();
  h.q[1] := 22;
  h.tag := 99;
  PrintLn(h.q[1]);
  PrintLn(h.q[1] - 2);
  PrintLn(h.tag + h.q[1]);
  var a: int64 := alloc(64);
  poke32(a + 8, 40);
  var x: int64 := 3;
  PrintLn(peek32(a + 8) - x);
  PrintLn(peek64(a + 8) * 2);
  return 0;
}
LYXEOF
if baue prt "" x64 && laufe prt x64 ""; then
  for tg in linux-i386 linux-arm32; do
    tag="${tg#linux-}"
    if baue prt "$tg" "$tag"; then
      if [ "$tag" = i386 ]; then run="$QEMU_I386"; else run="$QEMU_ARM"; fi
      if laufe prt "$tag" "$run" && cmp -s "$TMP/prt.x64.out" "$TMP/prt.$tag.out"; then
        ok "$tg: Print-Klassifikation (Feldelement, Feld, Aufruf-Blatt) gleiche Ausgabe wie x86-64"
      else nok "$tg: Ausgabe weicht von x86-64 ab"; fi
    else nok "$tg: Print-Klassifikation: $(grep -m1 'Print' "$TMP/prt.$tag.log")"; fi
  done
else nok "x86-64: prt laeuft nicht"; fi

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
