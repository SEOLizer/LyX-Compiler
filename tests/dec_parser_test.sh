#!/usr/bin/env bash
# tests/dec_parser_test.sh — #3690: Parser und Bindung von @decision(exact).
# Jede Fehlerform, jedes Ziel (DEC007, kein Erzeugnis), Altcode unveraendert.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
bau() { "$LYXC" "$1" --std-path="$ROOT" -o "$TMP/aus" "${@:2}" 2>&1; }

if "$LYXC" "$ROOT/tests/dec_parser_test.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/p.log" 2>&1 && out="$("$TMP/p")"; then
  ok "Stelle behaelt Operator und Originalziffern"
else no "Parsertest" "${out:-$(tail -5 "$TMP/p.log")}"; fi

fehlerform() { # <name> <code> <anweisung>
  printf 'fn g(x: int64): f64 { return 1.0; }\nfn f(r: int64) {\n%s\n}\nfn main(): int64 { return 0; }\n' "$3" > "$TMP/e.lyx"
  rm -f "$TMP/aus"
  if out="$(bau "$TMP/e.lyx")"; then no "$1" "uebersetzt"; return; fi
  if grep -q "$2" <<<"$out" && [ ! -e "$TMP/aus" ]; then ok "$1 -> $2"; else no "$1" "$(tail -3 <<<"$out")"; fi
}
fehlerform "unbekannter Modus"   DEC001 '@decision(fast) if (g(r) >= 1) { }'
fehlerform "zwei Argumente"      DEC001 '@decision(exact, x) if (g(r) >= 1) { }'
fehlerform "benannter Modus"     DEC001 '@decision(mode: exact) if (g(r) >= 1) { }'
fehlerform "fast vor while"      DEC001 '@decision(fast) while (g(r) >= 1) { }'
fehlerform "Aufrufform"          DEC001 '@decision(r);'
fehlerform "leerer Modus"        DEC001 '@decision() if (g(r) >= 1) { }'
fehlerform "ohne Klammer"        DEC001 '@decision if (g(r) >= 1) { }'
fehlerform "doppelt"             DEC001 '@decision(exact) @decision(exact) if (g(r) >= 1) { }'
fehlerform "vor while"           DEC001 '@decision(exact) while (g(r) >= 1) { }'
fehlerform "vor Zuweisung"       DEC001 '@decision(exact) r := 1;'
fehlerform "nach else"           DEC001 'if (r > 0) { } else @decision(exact) if (g(r) >= 1) { }'
fehlerform "gespeicherter Wert"  DEC002 'var d: f64 := g(r); @decision(exact) if (d >= 20.3) { }'
fehlerform "Verknuepfung"        DEC003 '@decision(exact) if (g(r) >= 1 && r > 0) { }'
fehlerform "Ausdruck als Arg"    DEC003 '@decision(exact) if (g(r + 1) >= 1) { }'
fehlerform "zwei Aufrufe"        DEC003 '@decision(exact) if (g(r) >= g(r)) { }'
fehlerform "Exponent"            DEC003 '@decision(exact) if (g(r) >= 2e1) { }'
fehlerform "hex"                 DEC003 '@decision(exact) if (g(r) >= 0x10) { }'
fehlerform "Trennzeichen"        DEC003 '@decision(exact) if (g(r) >= 2_0) { }'
fehlerform "else if"             DEC003 '@decision(exact) if (g(r) >= 1) { } else if (r > 0) { }'
printf '@decision(exact) fn f() { }\nfn main(): int64 { return 0; }\n' > "$TMP/e.lyx"
if out="$(bau "$TMP/e.lyx")"; then no "oberste Ebene" "uebersetzt"
elif grep -q DEC001 <<<"$out"; then ok "oberste Ebene -> DEC001"; else no "oberste Ebene" "$out"; fi

# Jedes Ziel und jede Ausgabeform, die (noch) nicht freigegeben ist.
printf 'fn g(x: int64): f64 { return 1.0; }\nfn main(): int64 {\n  var r: int64 := 1;\n  @decision(exact) if (g(r) >= 20.3) { return 1; }\n  return 0;\n}\n' > "$TMP/z.lyx"
gesperrt() { # <name> <schalter...>
  rm -f "$TMP/aus"
  local out; out="$(bau "$TMP/z.lyx" "${@:2}")"; local rc=$?
  if [ $rc -ne 0 ] && grep -q DEC007 <<<"$out" && [ ! -e "$TMP/aus" ]; then ok "DEC007 $1"; else no "DEC007 $1" "rc=$rc $(tail -3 <<<"$out")"; fi
}
for z in arm64 linux-arm64 riscv64 linux-riscv64 riscv arm_cm arm-cm4 arm-cm33 macos-x86_64 macosx64 macos-arm64 \
         windows-x86_64 win64 windows-arm64 i386 linux-i386 arm32 armhf linux-arm32 esp32 esp32s3 wasm32 wasm \
         stablehlo mlir android android-arm64 android-x86_64 lyxos lyxos-kernel; do
  gesperrt "--target=$z" --target="$z"
done
gesperrt "--emit=obj" --emit=obj
gesperrt "--emit=lbf" --target=lyxos --emit=lbf
gesperrt "--compile-unit" --compile-unit
gesperrt "--shared" --shared
gesperrt "--mcdc" --mcdc
gesperrt "--mcdc-laufzeit" --mcdc-laufzeit
gesperrt "--dump-ir" --dump-ir
gesperrt "--provenance" --provenance
gesperrt "--emit-asm" --emit-asm
gesperrt "--lint-only" --lint-only

# Altcode mit den Namen `decision`/`exact` bleibt.
cat > "$TMP/alt.lyx" <<'LYX'
import std.io;
fn decision(exact: int64): int64 { return exact + 1; }
fn main(): int64 {
  var exact: int64 := 40;
  var p: int64 := 0;
  if (decision(exact) == 41) { PrintInt(decision(exact)); }
  return 0;
}
LYX
if out="$(bau "$TMP/alt.lyx")" && [ "$("$TMP/aus")" = 41 ]; then ok "Altcode decision/exact"; else no "Altcode" "$(tail -3 <<<"$out")"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
