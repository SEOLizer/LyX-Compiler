#!/usr/bin/env bash
# tests/arm64_start_main_3425_test.sh — #3425: der _start-Rumpf ruft `main`, nicht die ERSTE Funktion.
#   * arm64 dynamisch (libc-_start, extern fn): `ADR x0, #56` war fest -- stand ein Helfer vor main,
#     lief der Helfer als Programm (rc 5 statt 45). Gemessen: Lauf unter qemu-aarch64 -L (rc 45).
#   * macos-arm64: `BL main` war fest +16 (0x94000004). Gemessen am Erzeugnis: der imm26 des BL
#     entspricht dem des statischen ELF-Rumpfs (BL bei 8: (12+mainOff)/4; macos BL bei 0:
#     (16+mainOff)/4 = jener + 1) -- beide Rumpfe fuer dasselbe Programm mit Helfer vor main.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cat > "$TMP/dyn.lyx" <<'LYX'
@cap(system.ffi)
extern fn getpid(): int32 link "libc.so.6";
fn helper(): int64 { return 5; }
fn main(): int64 { var p: int64 := getpid(); if p > 0 { return 40 + helper(); } return 1; }
LYX
cat > "$TMP/stat.lyx" <<'LYX'
fn helper(): int64 { return 5; }
fn main(): int64 { return 40 + helper(); }
LYX
LD=/usr/aarch64-linux-gnu
if [ -n "$QEMU_ARM64" ] && [ -e $LD/lib/ld-linux-aarch64.so.1 ]; then
  if "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/dyn.lyx" -o "$TMP/dyn" >"$TMP/dyn.log" 2>&1; then
    ( ulimit -c 0; cd "$TMP"; timeout 60 "$QEMU_ARM64" -L $LD "$TMP/dyn" ) >/dev/null 2>&1; rc=$?
    [ "$rc" = 45 ] && ok "arm64 dynamisch: main laeuft (rc 45), nicht der Helfer davor" || no "arm64 dynamisch" "rc $rc statt 45"
  else no "arm64 dynamisch uebersetzt nicht" "$(grep -i error "$TMP/dyn.log" | head -1)"; fi
else echo "SKIP arm64 dynamisch: QEMU_ARM64 oder $LD fehlt"; fi
"$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/stat.lyx" -o "$TMP/stat" >/dev/null 2>&1
"$LYXC" --target=macos-arm64 --std-path="$ROOT" "$TMP/stat.lyx" -o "$TMP/mac" >/dev/null 2>&1
python3 -I - "$TMP/stat" "$TMP/mac" <<'PY'
import sys, struct
def words(f): d = open(f, 'rb').read(); return d, [struct.unpack_from('<I', d, i)[0] for i in range(0, len(d) - 3, 4)]
d, w = words(sys.argv[1])
ent = struct.unpack_from('<Q', d, 24)[0]
# ELF: Einstieg bei 0x1000 + (ent - base); simpler: erstes BL (0x94......) im ersten Dutzend Woerter ab dem Rumpf
i0 = next(i for i in range(len(w)) if w[i] == 0xF94003E0)       # LDR x0,[sp]
bl_elf = w[i0 + 2]
assert bl_elf >> 24 == 0x94, hex(bl_elf)
imm_elf = bl_elf & 0xFFFFFF
d2, w2 = words(sys.argv[2])
j = next(i for i in range(len(w2)) if w2[i] == 0xD2800030 and (w2[i - 1] >> 24) == 0x94)
imm_mac = w2[j - 1] & 0xFFFFFF
print("elf imm26 =", imm_elf, "macos imm26 =", imm_mac)
sys.exit(0 if imm_elf > 3 and imm_mac == imm_elf + 1 else 1)
PY
[ $? = 0 ] && ok "macos-arm64: BL main trifft main (imm26 = ELF + 1, nicht fest 4)" || no "macos-arm64 BL main" "imm26 passt nicht"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
