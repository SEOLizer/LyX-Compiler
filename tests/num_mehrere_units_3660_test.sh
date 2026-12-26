#!/usr/bin/env bash
# tests/num_mehrere_units_3660_test.sh — #3660: num in importierten Units. Je Unit
# eigenes Profil (gleiche Knotennummern in allen), alle 2001 Eingaben gegen die
# Referenz, alle -O-Stufen, arm64/riscv unter qemu, CLI-Profilwechsel ohne alte
# Ergebnisse, .lyu mit num wird abgewiesen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
CSV="$ROOT/tests/data/num/degrees.csv"
bau() { (cd "$TMP" && timeout 120 "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}") > "$TMP/log" 2>&1; }
fehlt() { grep -i error "$TMP/log" | head -3; }

# einheit <name> <funktion> <profilzeile>: Text bis auf Name/Profil identisch.
einheit() {
  { [ -n "$3" ] && echo "$3"
    printf '%s\n' "unit $1;" "pub type R$1 = int64 range -1000..1000;" \
      '@accuracy(abs: 0.000001, rel: 0.0)' "pub fn $2(raw: R$1): f64 {" \
      '  var x: num := raw as num;' '  var divisor: num := 10;' '  return (x / divisor) as f64;' '}'
  } > "$TMP/$1.lyx"; }
einheit ua dA '@numeric(mode: precision, bits: 53);'
einheit ub dB '@numeric(mode: fixed, width: 32, frac: 19);'
einheit uc dC '@numeric(mode: adaptive, bits: 24, max_bits: 53);'
einheit ud dD ''

# main: CSV lesen, jede Funktion auf jeder Zeile gegen ihre Spalte.
{ sed -n '/^var buf/,/^fn main/{/^fn main/!p}' "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/kopf"
  printf '%s\n' 'import ua;' 'import ub;' 'import uc;' 'import ud;' 'import std.io;' 'import std.fs;' \
    'type R2 = int64 range -1000..1000;'
  cat "$TMP/kopf"
  printf '%s\n' '@accuracy(abs: 0.000001)' 'fn dM(raw: R2): f64 { var x: num := raw as num; return (x / 10) as f64; }' \
    'fn main(argc: int64, argv: pchar): int64 {' \
    '  buf := alloc(400000);' '  var len: int64 := ReadFile(peek64(argv + 8) as pchar, buf as pchar, 399999);' \
    '  if (len <= 0) { PrintStrLn("FAIL CSV"c); return 1; }' '  poke8(buf + len, 0);' \
    '  while (pos < len && peek8(buf + pos) != 10) { pos := pos + 1; }' '  pos := pos + 1;' \
    '  var zeilen: int64 := 0; var fa: int64 := 0; var fb: int64 := 0; var fc: int64 := 0; var fd: int64 := 0; var fm: int64 := 0; var gd: int64 := 0; var gm: int64 := 0;' \
    '  while (pos < len) {' '    var f: int64[19]; var i: int64 := 0;' '    while (i < 17) { f[i] := zahl(); i := i + 1; }' \
    '    while (pos < len && peek8(buf + pos) != 10) { pos := pos + 1; }' '    pos := pos + 1;' \
    '    var s53: f64 := (f[6] as f64) / ((1 << f[7]) as f64);' \
    '    var sfx: f64 := (f[13] as f64) / 524288.0;' \
    '    var sad: f64 := (f[3] as f64) / ((1 << f[4]) as f64);' '    if (f[5] == 0) { sad := (f[6] as f64) / ((1 << f[7]) as f64); }' \
    '    if (dA(f[0]) != s53) { fa := fa + 1; }' '    if (dB(f[0]) != sfx) { fb := fb + 1; }' \
    '    if (dC(f[0]) != sad) { fc := fc + 1; }' '    if (dD(f[0]) != s53) { fd := fd + 1; }' \
    '    if (dM(f[0]) != s53) { fm := fm + 1; }' '    if (dD(f[0]) != sfx) { gd := gd + 1; }' '    if (dM(f[0]) != sfx) { gm := gm + 1; }' \
    '    zeilen := zeilen + 1;' '  }' \
    '  PrintStr("zeilen "c); PrintInt(zeilen); PrintStr(" falsch "c); PrintInt(fa); PrintStr(" "c); PrintInt(fb); PrintStr(" "c);' \
    '  PrintInt(fc); PrintStr(" d "c); PrintInt(fd); PrintStr(" m "c); PrintInt(fm);' \
    '  PrintStr(" fx "c); PrintInt(gd); PrintStr(" "c); PrintInt(gm); PrintStrLn(""c);' \
    '  return 0;' '}'
} > "$TMP/main.lyx"

P53=(--numeric-mode=precision --numeric-precision=53)
PFX=(--numeric-mode=fixed --numeric-fixed-width=32 --numeric-fraction-bits=19)

# #3660: CLI-Profil gilt fuer ud und dM, die Unit-Profile gewinnen.
soll53="zeilen 2001 falsch 0 0 0 d 0 m 0"
for o in --no-opt -O1 -O2 -O3; do
  if bau main.lyx b "${P53[@]}" $o; then out="$("$TMP/b" "$CSV" 2>&1)"; [[ $out == "$soll53 fx "* ]] && ok "x86 $o" || no "x86 $o" "$out"
  else no "x86 Bau $o" "$(fehlt)"; fi
done
# Profilwechsel im selben Verzeichnis: fixed -> ud/dM weichen ab, zurueck wieder gleich.
if bau main.lyx b "${PFX[@]}"; then out="$("$TMP/b" "$CSV")"
  case "$out" in "$soll53 fx "*) no "Profilwechsel fixed" "altes Ergebnis";;
    "zeilen 2001 falsch 0 0 0 d "*" fx 0 0") ok "CLI fixed wirkt in ud und Wurzel, Werte wie fixed<32,19>";; *) no "Profilwechsel" "$out";; esac
else no "Bau fixed" "$(fehlt)"; fi
bau main.lyx b "${P53[@]}"; out="$("$TMP/b" "$CSV")"; [[ $out == "$soll53 fx "* ]] && ok "zurueck auf 53: keine alten Ergebnisse" || no "zurueck" "$out"
# CLI adaptiv: ud und dM bekommen es, die Unit ud traegt dann selbst die Laufzeit.
if bau main.lyx b --numeric-mode=adaptive --numeric-precision=24 --numeric-max-precision=53; then out="$("$TMP/b" "$CSV")"
  set -- $out; [ "${4:-} ${5:-} ${6:-} ${7:-}" = "0 0 0 d" ] && [ "$8" = "${10}" ] && ok "CLI adaptive in ud und Wurzel (d=$8 m=${10} abweichend von 53)" || no "CLI adaptive" "$out"
else no "Bau CLI adaptive" "$(fehlt)"; fi
bau main.lyx b.lbf "${P53[@]}" --target=lyxos && ok "lyxos baut mit num-Units" || no "lyxos" "$(fehlt)"
# ohne CLI-Profil haben ud und dM keines: das Profil von ua gilt nicht fuer ud.
bau main.lyx b; grep -q NUM001 "$TMP/log" && ok "Unit-Direktive gilt nur in ihrer Unit (NUM001)" || no "Geltung" "$(fehlt)"

if [ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ]; then
  for z in "arm64 $QEMU_ARM64" "riscv $QEMU_RISCV64"; do
    set -- $z
    for o in --no-opt -O1 -O2 -O3; do
      if bau main.lyx b "${P53[@]}" --target=$1 $o; then out="$($2 "$TMP/b" "$CSV" 2>&1)"; [[ $out == "$soll53 fx "* ]] && ok "$1 $o" || no "$1 $o" "$out"
      else no "$1 Bau $o" "$(fehlt)"; fi
    done
  done
else echo "SKIP qemu"; fi

# Bericht nennt die Unit-Funktionen.
bau main.lyx b "${P53[@]}" --numeric-report
[ "$(grep -c '^== numeric-report' "$TMP/log")" = 5 ] && ok "Bericht fuer alle 5 Funktionen" || no "Bericht" "$(grep -c numeric-report "$TMP/log")"

# Vertragsbruch in einer Unit: NUM003 mit Unitname.
einheit ue dE '@numeric(mode: precision, bits: 24);'
printf '%s\n' 'import ue;' 'fn main(): int64 { return 0; }' > "$TMP/e.lyx"
bau e.lyx b; grep -q NUM003 "$TMP/log" && grep -q 'Unit ue' "$TMP/log" && ok "NUM003 nennt die Unit" || no "NUM003 Unit" "$(fehlt)"

# .lyu: keine vorkompilierte Unit mit num (ihr Profil waere eingefroren).
rm -f "$TMP"/*.lyu
bau ua.lyx ua.lyu --compile-unit; grep -q NUM005 "$TMP/log" && [ ! -e "$TMP/ua.lyu" ] && ok ".lyu einer num-Unit abgewiesen" || no ".lyu" "$(fehlt)"
printf '%s\n' 'unit uf;' 'import ua;' 'pub fn g(): f64 { return dA(5); }' > "$TMP/uf.lyx"
bau uf.lyx uf.lyu --compile-unit; grep -q NUM005 "$TMP/log" && [ ! -e "$TMP/uf.lyu" ] && ok ".lyu mit importierter num-Unit abgewiesen" || no ".lyu Verbraucher" "$(fehlt)"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
