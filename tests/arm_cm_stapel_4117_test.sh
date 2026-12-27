#!/usr/bin/env bash
# tests/arm_cm_stapel_4117_test.sh -- #4117: arm-cm-Stapel. Ein Ueberlauf endet laut statt
# Modulvariablen oder --mcdc-laufzeit-Zaehler zu ueberschreiben; die Zaehler liegen ueber der
# Stapelspitze. Gemessen unter qemu-system-arm (Ausgabe per Semihosting).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
command -v qemu-system-arm >/dev/null 2>&1 || { echo "HINWEIS: qemu-system-arm fehlt -- die Wirkung wurde NICHT gemessen"; exit 0; }
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() {  # NAME ERWARTETE_AUSGABE [SCHALTER...]
  local n="$1" soll="$2"; shift 2
  if ! "$LYXC" --std-path="$ROOT" --target=arm-cm4 "$@" "$TMP/$n.lyx" -o "$TMP/$n.elf" >"$TMP/cc" 2>&1; then
    no "$n" "$(grep -i error "$TMP/cc" | head -2)"; return; fi
  got="$(cd "$TMP" && timeout 6 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/$n.elf" 2>&1 | grep -v '^qemu' | tr -d '\r' | paste -sd,)"
  [ "$got" = "$soll" ] && ok "$n" || no "$n" "got='$got' soll='$soll'"
}
COND="k != 1"; i=2; while [ $i -le 40 ]; do COND="$COND && k != $i"; i=$((i+1)); done
cat > "$TMP/mcdc.lyx" <<LYX
var g: int64 := 77;
var w: int64 := 0;
fn f(k: int64) { if ($COND) { w := w + 1; } }
fn h(k: int64) { f(k); }
fn main(): int64 { h(0); h(100); PrintInt(McdcAuswertungen(0)); PrintLn(""); PrintInt(McdcWahr(0)); PrintLn("");
  PrintInt(w); PrintLn(""); PrintInt(g); PrintLn(""); return 0; }
LYX
lauf mcdc "2,2,2,77" --mcdc-laufzeit
R='fn r(n: int64): int64 { if (n == 0) { return 0; } return r(n - 1) + 1; }'
printf '%s\nfn main(): int64 { PrintInt(r(10)); PrintLn(""); PrintInt(r(100000)); PrintLn(""); return 0; }\n' "$R" > "$TMP/tief.lyx"
lauf tief "10,error: arm-cm: Stapelueberlauf"
printf '%s\nfn main(): int64 { PrintInt(r(3)); PrintLn(""); PrintInt(r(100000)); PrintLn(""); return 0; }\n' "$R" > "$TMP/tiefm.lyx"
lauf tiefm "3,error: arm-cm: Stapelueberlauf" --mcdc-laufzeit
# #4125: Ausnahmevektoren. Vorher endete jeder Fehler im Lockup (qemu bricht ab, keine Meldung).
F="error: arm-cm: HardFault"
printf 'fn main(): int64 { PrintLn("vor"c); var p: int64 := 0x60000000; poke32(p, 1); PrintLn("nach"c); return 0; }\n' > "$TMP/busfehler.lyx"
lauf busfehler "vor,$F"
printf 'fn main(): int64 { panic("x"c); return 0; }\n' > "$TMP/panik.lyx"
lauf panik "$F"
printf 'fn main(): int64 { PrintLn("ok"c); exit(0); return 0; }\n' > "$TMP/still.lyx"
lauf still "ok"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
