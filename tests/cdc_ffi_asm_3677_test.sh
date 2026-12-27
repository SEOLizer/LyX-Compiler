#!/usr/bin/env bash
# tests/cdc_ffi_asm_3677_test.sh -- #3677: fremder Code (extern fn, Assembler) verhindert die Freigabe in strict
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
S=--capability-profile=strict
A=--capability-profile=audit
M='fn main(): int64 { return 0; }'
R='fn main(): int64 { var b: int64 := alloc(64); if (ReadFile("/etc/hostname"c, b as pchar, 63) > 0) { return 0; } return 1; }'
bau() { local n="$1"; printf '%b\n' "$2" > "$TMP/$n.lyx"; shift 2; rm -f "$TMP/$n"
  (cd "$TMP" && timeout 120 "$LYXC" "$n.lyx" -I . --std-path="$ROOT" "$@" -o "$n" > "$n.o" 2>&1); }
gut() { local n="$1"; if ! bau "$@"; then nok "$n: $(grep -a error "$TMP/$n.o" | head -3)"; return 1; fi
  if (cd "$TMP" && "./$n" >/dev/null 2>&1); then ok "$n"; else nok "$n: Lauf rc $?"; fi; }
schlecht() { local n="$1" text="$2"; shift 2
  if bau "$n" "$@"; then nok "$n: uebersetzt"; return; fi
  if grep -aqF -- "$text" "$TMP/$n.o" && [ ! -e "$TMP/$n" ]; then ok "$n"; else nok "$n: $(grep -a 'error\|CDC' "$TMP/$n.o" | head -3)"; fi; }
hat() { if grep -aqF -- "$2" "$TMP/$1.o"; then ok "$1 meldet: $2"; else nok "$1: fehlt '$2'"; fi; }

E='@cap(system.ffi) extern fn getpid(): int64 link "libc.so.6";'
gut a_legacy 'fn main(): int64 {\n  asm { "nop" }\n  return 0;\n}'
schlecht a_strict "UNPROVEN Inline-Assembler: main" 'fn main(): int64 {\n  asm { "nop" }\n  return 0;\n}' $S
gut a_tot 'fn u() {\n  asm { "nop" }\n}\n'"$M" $S
schlecht x_strict "UNPROVEN extern-Aufruf (FFI) 'getpid'" "$E\nfn f(): int64 { return getpid(); }\nfn main(): int64 { f(); return 0; }" $S
hat x_strict "-> f (x_strict.lyx:2)"
gut x_tot "$E\nfn u(): int64 { return getpid(); }\n$M" $S
if command -v readelf >/dev/null 2>&1; then
  if readelf -d "$TMP/x_tot" 2>/dev/null | grep -q NEEDED; then nok "x_tot: Bibliothek trotzdem gebunden"; else ok "x_tot: keine Bibliothek gebunden"; fi
fi
# @capabilities an der Deklaration ist kein Beweis
schlecht x_annot "CDC004" '@capabilities([system.time]) extern fn getpid(): int64 link "libc.so.6";\nfn main(): int64 { getpid(); return 0; }' $S
# extern fn aus dem vertrauten Baum: angenommen und genannt
gut v_std '@capabilities([fs.read])\nimport std.hash;\nfn main(): int64 { crypt("a"c as int64, "ab"c as int64); return 0; }' $S
hat v_std "ASSUMED extern 'crypt'"; hat v_std "CDC-Ergebnis: PASS (ASSUMED)"
# Vertrauen nach Herkunft, nicht nach Unitnamen
mkdir -p "$TMP/std"
printf 'unit std.xyz;\n@cap(system.ffi) extern fn getpid(): int64 link "libc.so.6";\npub fn P(): int64 { return getpid(); }\n' > "$TMP/std/xyz.lyx"
schlecht v_lokal "UNPROVEN extern-Aufruf (FFI) 'getpid'" 'import std.xyz;\nfn main(): int64 { P(); return 0; }' $S
cp "$ROOT/std/alloc.lyx" "$TMP/std/alloc.lyx"
schlecht v_alloc "error: CDC001" '@forbid([memory.mmap])\nimport std.alloc;\nfn main(): int64 { alloc(64); return 0; }'
# Exporte sind Wurzeln, auch ohne lokalen Aufruf und in jedem Ausgabemodus
for m in --compile-unit --emit=obj --shared; do
  schlecht "ex${m//[^a-z]/}" "error: CDC001" '@forbid([fs.write])\nimport std.fs;\npub fn F() { var b: int64 := alloc(64); WriteFile("cdc.tmp"c, b as pchar, 1); }\n'"$M" $m
done
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
