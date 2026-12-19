#!/usr/bin/env bash
# tests/erschoepfend_test.sh — kleine Wertebereiche erschoepfend: Laufzeit gegen
# Konstante auf x86-64, arm64 und riscv, je -O0/-O2 (#3506). Beide Wege haben
# dieselbe Erwartung. Erzeuger: tests/lib/erschoepfend.py.
#
#   erschoepfend_test.sh                      kurze Auswahl mit Gegenprobe
#   ERSCHOEPF_LANG=1 erschoepfend_test.sh     alle 8-Bit-Paare, 16-Bit-Stichprobe
#                                             (make erschoepfend-lang)
#   ERSCHOEPF_FILTER=int8_add ...             Langlauf auf passende Namen begrenzen

. "$(dirname "$0")/lib/qemu.sh"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/differenz_menge.sh"
export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
gen() { python3 -I "$ROOT/tests/lib/erschoepfend.py" "$@" || { echo "FAIL Erzeuger"; exit 1; }; }
# Casts nach bool: ohne festgelegten Wert, also Ziele untereinander.
ziele() {
  local f u
  for f in "$@"; do
    u="$(bash "$ROOT/tests/differenz_bestand_test.sh" --eins "$f" | cut -f2)"
    if [ "$u" = gleich ]; then ok "$(basename "$f"): alle Ziele gleich"; else no "$(basename "$f"): $u"; fi
  done
}
# #3566/#3567: `con r: int64 := (k as bool) as int64;` rechnet auf allen Zielen
# (x != 0). Vorher rechnete x86-64 mit 2 und arm64/riscv wiesen es ab. Die
# Laufzeit-Gegenprobe (qemu) laeuft, wo qemu da ist.
bool_con() {
  local t ist="" wert
  printf 'con k: int64 := 2;\ncon r: int64 := (k as bool) as int64;\nfn main(): int64 { PrintInt(r); return 0; }\n' > "$TMP/bc.lyx"
  for t in x86_64 arm64 riscv; do
    if "$LYXC" --std-path="$ROOT" --target=$t "$TMP/bc.lyx" -o "$TMP/bc.$t" >/dev/null 2>&1; then ist+=" $t=ja"; else ist+=" $t=nein"; fi
  done
  wert="$("$TMP/bc.x86_64")"
  if [ "$ist" = " x86_64=ja arm64=ja riscv=ja" ] && [ "$wert" = 1 ]; then
    if [ -n "$QEMU_ARM64" ] && [ "$("$QEMU_ARM64" "$TMP/bc.arm64")" != 1 ]; then no "con mit as bool: arm64 unter qemu"; return; fi
    if [ -n "$QEMU_RISCV64" ] && [ "$("$QEMU_RISCV64" "$TMP/bc.riscv")" != 1 ]; then no "con mit as bool: riscv unter qemu"; return; fi
    ok "con mit as bool: (x != 0) auf allen Zielen (#3566, #3567)"
  else no "con mit as bool:$ist, x86 ergab '$wert' (erwartet 1 je Ziel)"; fi
}
bool_con

if [ "${ERSCHOEPF_LANG:-0}" = 1 ]; then
  aus="$ROOT/build/erschoepfend"; mkdir -p "$aus"
  gen "$aus" voll
  dateien=("$aus"/soll/*${ERSCHOEPF_FILTER:-}*.lyx)
  menge "$aus/rot.log" "${dateien[@]}"
  [ -n "${ERSCHOEPF_FILTER:-}" ] || ziele "$aus"/vergleich/*.lyx
else
  g="$TMP/g"; gen "$g" klein
  s="$g/soll"
  menge "$TMP/rot.log" "$s/lz_int8_add_00.lyx" "$s/ko_int8_add_00.lyx" "$s/lz_uint8_shr_00.lyx" \
    "$s/ko_uint8_shr_00.lyx" "$s/ko_cast_int8_uint8.lyx" "$s/gl_cast_int8_bool.lyx"
  ziele "$g/vergleich/cast_int8_bool.lyx"

  # Gegenprobe: eine Abweichung NUR im Konstantenweg wird mit Operator, Typ und
  # Operanden gemeldet; der Laufzeitweg bleibt gruen.
  ERSCHOEPF_FALSCH="add int8 7 2" gen "$TMP/f" klein
  aus="$(bash "$ROOT/tests/differenz_test.sh" "$TMP/f/soll/ko_int8_add_00.lyx" 2>&1)"
  if grep -q '< add int8 7 2 9' <<<"$aus" && grep -q '> add int8 7 2 10' <<<"$aus" &&
     cmp -s "$s/lz_int8_add_00.lyx" "$TMP/f/soll/lz_int8_add_00.lyx"; then
    ok "Gegenprobe: Abweichung im Konstantenweg nennt Operator und Operanden"
  else no "Gegenprobe: $aus"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
