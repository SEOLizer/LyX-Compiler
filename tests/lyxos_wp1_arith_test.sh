#!/usr/bin/env bash
# tests/lyxos_wp1_arith_test.sh — LYXOS-WP-1: Arithmetik + Vergleiche im nativen lyxos-Emit.
# Kompiliert lyxos-Programme zu nativem LYX!, disassembliert die Text-Section (Block 1,
# Datei-Offset 4160) und prüft, dass die erwarteten x86-64-Binop-Instruktionen vorkommen.
# (lyxos-Code nutzt lyxos-Syscalls → nicht auf POSIX ausführbar; daher Disasm-Verifikation.)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
_p(){ echo "PASS $1"; PASS=$((PASS+1)); }
_f(){ echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

chk() { # name, source, instr-regex
  printf "%s" "$2" > "$TMP/t.lyx"
  LYX_STD_PATH="$ROOT/std" "$LYXC" --target=lyxos "$TMP/t.lyx" -o "$TMP/t.lyxnative" >/dev/null 2>&1
  if [ ! -f "$TMP/t.lyxnative" ]; then _f "$1" "kompiliert nicht"; return; fi
  dd if="$TMP/t.lyxnative" bs=1 skip=4160 count=600 2>/dev/null > "$TMP/tt.bin"
  if objdump -D -b binary -m i386:x86-64 -M intel "$TMP/tt.bin" 2>/dev/null | grep -qiE "$3"; then
    _p "$1"
  else
    _f "$1" "Instruktion fehlt: $3"
  fi
}

# Operanden als PARAMETER: mit Konstanten in Variablen faltet SCCP (#3153) die
# Rechnung weg, und es gaebe keine Instruktion mehr zu messen.
chk "ADD"     'fn r(a: int64, b: int64): int64 { return a + b; } fn main(): int64 { return r(5, 7); }'  'add +rax,rcx'
chk "SUB"     'fn r(a: int64, b: int64): int64 { return a - b; } fn main(): int64 { return r(9, 2); }'  'sub +rax,rcx'
chk "IMUL"    'fn r(a: int64, b: int64): int64 { return a * b; } fn main(): int64 { return r(6, 7); }'  'imul +rax,rcx'
chk "IDIV"    'fn r(a: int64, b: int64): int64 { return a / b; } fn main(): int64 { return r(20, 4); }' 'idiv +rcx'
chk "CMP_LT"  'fn r(a: int64, b: int64): int64 { if a < b { return 1; } return 0; } fn main(): int64 { return r(6, 7); }' 'setl +al'
chk "BITAND"  'fn r(a: int64, b: int64): int64 { return a & b; } fn main(): int64 { return r(6, 3); }'  'and +rax,rcx'

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
