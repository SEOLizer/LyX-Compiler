#!/usr/bin/env bash
# tests/dec_filter_test.sh — #3703: Intervallfilter mit exaktem Abschluss
# (Grad 2). Jede Stelle wird ueber den ganzen Bereich gegen die ganzzahlig
# gerechnete Wahrheit gehalten, x86-64 (-O0/-O2), arm64 und riscv64.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# Abnahme: degrees mit 1e-6.
if "$LYXC" "$ROOT/tests/dec_filter_plan.lyx" --std-path="$ROOT" -o "$TMP/plan" > "$TMP/bau.log" 2>&1; then
  out="$("$TMP/plan")"
  if grep -qx "durch 4002000 exakt 2001 falsch 0" <<<"$out"; then ok "degrees 1e-6: durch 4002000 exakt 2001 falsch 0"; else no "degrees" "$out"; fi
  if grep -qx "gegen 1000" <<<"$out"; then ok "Gegenpruefung weist verfaelschtes P und enge Schwellen ab"; else no "Gegenpruefung" "$out"; fi
else no "Planer-Test uebersetzt nicht" "$(grep -i error "$TMP/bau.log" | head -3)"; fi

# erzeuge <datei> <profil> <rumpf> <zaehler in v> <nenner>: je Operator und
# Schwelle eine Funktion, Ausgabe "<falsch> <wahr>".
erzeuge() {
  python3 -I - "$@" <<'PY'
import sys
pfad, prof, body, num, d = sys.argv[1:6]
ops = ['>=', '>', '<=', '<', '==', '!=']
lits = ['4.9', '0.0', '-1.5', '100000.0', '20.3']
out = ['import std.io;', 'type Raw = int64 range -1000..1000;', '@accuracy(abs: 0.000001, rel: 0.000001)',
       f'@numeric({prof})', 'fn f(raw: Raw): f64 {', '  var x: num := raw as num;', f'  return ({body}) as f64;', '}']
namen = []
for o in ops:
    for l in lits:
        ip, _, fp = l.lstrip('-').partition('.')
        q = 10 ** len(fp); p = int(ip + fp) * (-1 if l.startswith('-') else 1)
        rhs = f'{p * int(d)}'
        n = f't{len(namen)}'; namen.append(n)
        out += [f'fn {n}() {{', '  var v: int64 := -1000; var bad: int64 := 0; var wahr: int64 := 0;',
                '  while (v <= 1000) {', '    var r: Raw := v;', '    var m: bool := false;',
                f'    @decision(exact) if (f(r) {o} {l}) {{ m := true; }}',
                f'    var soll: bool := ({num}) * {q} {o} {rhs};',
                '    if (m != soll) { bad := bad + 1; }', '    if (soll) { wahr := wahr + 1; }', '    v := v + 1;', '  }',
                '  PrintInt(bad); PrintStr(" "c); PrintInt(wahr); PrintStr("\\n"c);', '}']
out += ['fn main(): int64 {'] + [f'  {n}();' for n in namen] + ['  return 0;', '}']
open(pfad, 'w').write('\n'.join(out) + '\n')
PY
}
# lauf <name> <qemu> <schalter...>
lauf() {
  local name="$1" q="$2"; shift 2; rm -f "$TMP/a"
  "$LYXC" "$TMP/a.lyx" --std-path="$ROOT" "$@" -o "$TMP/a" > "$TMP/bau.log" 2>&1
  [ -x "$TMP/a" ] || { no "$name" "$(grep -E 'DEC|error|NUM' "$TMP/bau.log" | head -3)"; return; }
  local r; r="$($q "$TMP/a" | awk '{f+=$1; w+=$2; n++} END {print n" "f" "w}')"
  if [ "$r" = "30 0 30015" ]; then ok "$name"; else no "$name" "stellen/falsch/wahr = $r"; fi
}
for fall in 'quadrat|x * x / 10|v * v|10' 'voll|(x * x - 3 * x + 2) / -4|0 - (v * v - 3 * v + 2)|4'; do
  IFS='|' read -r fn body num d <<<"$fall"
  for prof in 'mode: precision, bits: 53' 'mode: adaptive, bits: 24, max_bits: 53'; do
    erzeuge "$TMP/a.lyx" "$prof" "$body" "$num" "$d"
    lauf "$fn $prof x86 -O0" "" -O0
    lauf "$fn $prof x86 -O2" "" -O2
    [ -n "$QEMU_ARM64" ] && lauf "$fn $prof arm64" "$QEMU_ARM64" --target=linux-arm64
    [ -n "$QEMU_RISCV64" ] && lauf "$fn $prof riscv64" "$QEMU_RISCV64" --target=linux-riscv64
  done
done
erzeuge "$TMP/a.lyx" 'mode: fixed, width: 32, frac: 10' '(x * x - 3 * x + 2) / -4' '0 - (v * v - 3 * v + 2)' 4
lauf "voll fixed 32/10 x86" ""

# Ein Quadrat, das sich aufhebt: ueber den ganzen Bereich richtig.
erzeuge "$TMP/a.lyx" 'mode: precision, bits: 53' '(x * x - x * x + x) / 10' '10 * v' 100
rm -f "$TMP/a"; "$LYXC" "$TMP/a.lyx" --std-path="$ROOT" -o "$TMP/a" > "$TMP/bau.log" 2>&1
r="$("$TMP/a" 2>/dev/null | awk '{f+=$1; n++} END {print n" "f}')"
if [ "$r" = "30 0" ]; then ok "aufgehobenes Quadrat"; else no "aufgehobenes Quadrat" "$r $(grep -E 'DEC|error' "$TMP/bau.log" | head -2)"; fi

# Filterstelle in einer Unit, Wertfunktion aus Quelle bzw. nur aus der .lyu.
printf '%s\n' '@numeric(mode: precision, bits: 53);' 'unit qm;' 'pub type Raw = int64 range -1000..1000;' \
  '@accuracy(abs: 0.000001, rel: 0.000001)' 'pub fn quad(raw: Raw): f64 { var x: num := raw as num; return (x * x / 10) as f64; }' > "$TMP/qm.lyx"
printf '%s\n' 'unit qs;' 'import qm;' 'type R = int64 range -1000..1000;' 'pub fn an(i: int64): int64 {' '  var r: R := i;' \
  '  @decision(exact) if (quad(r) >= 4.9) { return 1; }' '  return 0;' '}' > "$TMP/qs.lyx"
printf '%s\n' 'import qs;' 'import std.io;' 'fn main(): int64 { PrintInt(an(6)); PrintInt(an(7)); PrintInt(an(-7)); PrintInt(an(-6)); return 0; }' > "$TMP/n.lyx"
unitfall() { # <name> <qemu> <schalter...>
  local name="$1" q="$2"; shift 2; rm -f "$TMP/n"
  local out; out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" "$@" -o n 2>&1)"
  if [ "$($q "$TMP/n" 2>/dev/null)" = 0110 ]; then ok "$name"; else no "$name" "$($q "$TMP/n" 2>&1 | head -1) $(grep -E 'DEC|error' <<<"$out" | head -2)"; fi
}
unitfall "Filter in Unit x86" ""
[ -n "$QEMU_ARM64" ] && unitfall "Filter in Unit arm64" "$QEMU_ARM64" --target=linux-arm64
(cd "$TMP" && "$LYXC" qm.lyx --std-path="$ROOT" --compile-unit --with-objcode -o qm.lyu > bau.log 2>&1); mv "$TMP/qm.lyx" "$TMP/qm.weg"
printf '%s\n' 'import qm;' 'import std.io;' 'type R = int64 range -1000..1000;' \
  'fn an(i: int64): int64 { var r: R := i; @decision(exact) if (quad(r) >= 4.9) { return 1; } return 0; }' \
  'fn main(): int64 { PrintInt(an(6)); PrintInt(an(7)); PrintInt(an(-7)); PrintInt(an(-6)); return 0; }' > "$TMP/n.lyx"
unitfall "Grad-2-Modell nur als .lyu" ""

# Schmaler Argumenttyp: x*x laeuft ueber int8 hinaus.
kopf() { printf '%s\n' 'import std.io;' 'type Raw = int64 range -1000..1000;' "$1" '@numeric(mode: precision, bits: 53)' "fn f(raw: Raw): f64 { var x: num := raw as num; return ($2) as f64; }"; }
A='@accuracy(abs: 0.000001, rel: 0.000001)'
{ kopf "$A" 'x * x'; printf '%s\n' 'fn main(): int64 {' '  var i: int64 := 0; var bad: int64 := 0;' \
  '  while (i < 128) { var r: int8 := i as int8; var m: bool := false; @decision(exact) if (f(r) >= 10000) { m := true; } if (m != (i * i >= 10000)) { bad := bad + 1; } i := i + 1; }' \
  '  PrintInt(bad); return 0;' '}'; } > "$TMP/n.lyx"
if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" > "$TMP/bau.log" 2>&1 && [ "$("$TMP/n")" = 0 ]; then ok "int8-Argument"; else no "int8" "$(grep -E 'DEC|error' "$TMP/bau.log" | head -2)"; fi

# abgewiesen <name> <code> <accuracy> <rumpf> <attribut vor main> <schwelle>
abgewiesen() {
  { kopf "$3" "$4"; printf '%s\n' "$5" "fn main(): int64 { var r: Raw := 3; @decision(exact) if (f(r) >= $6) { return 1; } return 0; }"; } > "$TMP/n.lyx"
  rm -f "$TMP/n"; local out; out="$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" 2>&1)"; local rc=$?
  if [ $rc -ne 0 ] && grep -q "$2" <<<"$out" && [ ! -e "$TMP/n" ]; then ok "$1 -> $2"; else no "$1" "rc=$rc $(grep -E 'DEC|error|NUM' <<<"$out" | head -3)"; fi
}
abgewiesen "Grad 3" DEC003 "$A" 'x * x * x' '' 1
abgewiesen "Produkt zweier Quadrate" DEC003 "$A" '(x * x) * (x * x)' '' 1
abgewiesen "P passt nicht in int64" DEC006 "$A" 'x * x' '' 0.0000000000000001
abgewiesen "@wcet mit Filter" DEC007 "$A" 'x * x' '@wcet(1000)' 1

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
