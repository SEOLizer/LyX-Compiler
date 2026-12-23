#!/usr/bin/env bash
# tests/cpu_attr_ir_3844_test.sh -- #3844: `@cpu(...);` auf Dateiebene wirkte auf riscv64/arm64
# nicht (TARGET_HAS_ZBB blieb 0, das Erzeugnis war mit und ohne gleich). Auf dem IR-Weg gibt
# es nur EINE Maske je Erzeugnis; die Angabe wird jetzt wie --target-cpu in sie aufgenommen.
# Beide Seiten: ohne @cpu bleibt das Merkmal 0, ein Name der FALSCHEN Architektur scheitert laut.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/z.lyx" <<'LYX'
@cpu(+zbb);
fn main(): int64 { PrintLn(TARGET_HAS_ZBB); return 0; }
LYX
cat > "$TMP/n.lyx" <<'LYX'
fn main(): int64 { PrintLn(TARGET_HAS_ZBB); return 0; }
LYX
cat > "$TMP/s.lyx" <<'LYX'
@cpu(+sve);
fn main(): int64 { PrintLn(TARGET_HAS_SVE); return 0; }
LYX
"$LYXC" "$TMP/z.lyx" --target=riscv64 -o "$TMP/z.rv" > /dev/null 2>&1; [ "$("$QEMU_RISCV64" "$TMP/z.rv")" = 1 ] && pass "riscv64: @cpu(+zbb) -> TARGET_HAS_ZBB 1" || fail "riscv64: @cpu(+zbb) wirkt nicht"
"$LYXC" "$TMP/n.lyx" --target=riscv64 -o "$TMP/n.rv" > /dev/null 2>&1; [ "$("$QEMU_RISCV64" "$TMP/n.rv")" = 0 ] && pass "riscv64: ohne @cpu 0" || fail "riscv64: ohne @cpu nicht 0"
"$LYXC" "$TMP/s.lyx" --target=arm64 -o "$TMP/s.a" > /dev/null 2>&1; [ "$("$QEMU_ARM64" "$TMP/s.a")" = 1 ] && pass "arm64: @cpu(+sve) -> TARGET_HAS_SVE 1" || fail "arm64: @cpu(+sve) wirkt nicht"
# Name der falschen Architektur
"$LYXC" "$TMP/z.lyx" --target=arm64 -o "$TMP/z.a" > "$TMP/l" 2>&1; rc=$?
[ $rc != 0 ] && grep -q "falschen Architektur" "$TMP/l" && pass "arm64: @cpu(+zbb) scheitert laut" || fail "arm64: @cpu(+zbb) rc $rc"
"$LYXC" "$TMP/s.lyx" --target=riscv64 -o "$TMP/s.rv" > "$TMP/l" 2>&1; rc=$?
[ $rc != 0 ] && grep -q "falschen Architektur" "$TMP/l" && pass "riscv64: @cpu(+sve) scheitert laut" || fail "riscv64: @cpu(+sve) rc $rc"
# x86-64 unberuehrt: das Attribut bleibt dort ein Bereichsstand
"$LYXC" "$TMP/n.lyx" -o "$TMP/n.x" > /dev/null 2>&1; [ "$("$TMP/n.x")" = 0 ] && pass "x86-64 unveraendert" || fail "x86-64"
# #3894: Wirkung auf die BEFEHLE (crc32b braucht +crc). Die Angabe zaehlt nur
# im uebersetzten Hauptmodul; eine importierte Unit mit eigenem @cpu gibt das
# Merkmal weder dem Programm noch sich selbst (laut, nicht still).
mkdir -p "$TMP/u"
printf 'unit u.h;\n@cpu(+crc);\npub fn h(x: int64): int64 { return crc32b(0, x) & 255; }\n' > "$TMP/u/h.lyx"
printf '@cpu(+crc);\nfn main(): int64 { return crc32b(0, 65) & 255; }\n' > "$TMP/c.lyx"
printf 'import u.h;\nfn main(): int64 { return h(65); }\n' > "$TMP/i.lyx"
printf 'fn main(): int64 { return 3; }\n' > "$TMP/p.lyx"
printf '@cpu(+crc);\nfn main(): int64 { return 3; }\n' > "$TMP/q.lyx"
if "$LYXC" "$TMP/c.lyx" --target=arm64 -o "$TMP/c.a" > "$TMP/l" 2>&1; then
  "$QEMU_ARM64" "$TMP/c.a"; [ $? = 6 ] && pass "arm64: @cpu(+crc) gibt crc32b frei" || fail "arm64: crc32b falscher Wert"
else fail "arm64: @cpu(+crc) gibt crc32b nicht frei"; fi
"$LYXC" "$TMP/i.lyx" --target=arm64 -I "$TMP" -o "$TMP/i.a" > "$TMP/l" 2>&1; rc=$?
[ $rc != 0 ] && grep -q "braucht +crc" "$TMP/l" && pass "arm64: @cpu einer importierten Unit zaehlt nicht (laut)" || fail "arm64: importierte Unit rc $rc"
"$LYXC" "$TMP/p.lyx" --target=arm64 -o "$TMP/p.a" > /dev/null 2>&1; "$LYXC" "$TMP/q.lyx" --target=arm64 -o "$TMP/q.a" > /dev/null 2>&1
cmp -s "$TMP/p.a" "$TMP/q.a" && pass "arm64: ohne betroffene Stelle aendert @cpu kein Byte" || fail "arm64: @cpu aendert unbeteiligten Code"
printf 'unit u.z;\n@cpu(+zbb);\npub fn z(): int64 { return TARGET_HAS_ZBB; }\n' > "$TMP/u/z.lyx"
printf 'import u.z;\nfn main(): int64 { PrintLn(z()); return 0; }\n' > "$TMP/iz.lyx"
"$LYXC" "$TMP/iz.lyx" --target=riscv64 -I "$TMP" -o "$TMP/iz.rv" > /dev/null 2>&1; [ "$("$QEMU_RISCV64" "$TMP/iz.rv")" = 0 ] && pass "riscv64: @cpu einer importierten Unit zaehlt nicht (0)" || fail "riscv64: importiertes @cpu"
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
