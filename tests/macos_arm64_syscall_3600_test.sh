#!/usr/bin/env bash
# tests/macos_arm64_syscall_3600_test.sh — #3600/#3785: macos-arm64-Syscalls
# gehen ueber den BSD-Verteiler (`bl`), nie als Linux-`svc #0`. Am ERZEUGNIS:
# kein svc #0, kein brk #0x3600, der Verteiler (macos_dispatch.lyx) steht darin
# und ruft den Kern mit `svc #0x80`. Gegenprobe: linux arm64 behaelt `svc #0`.
# Eine Nummer ohne BSD-Entsprechung meldet der Bau. Die WIRKUNG misst
# .github/workflows/macos.yml auf echter Hardware (tests/macos_runner/).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/sys.lyx" <<'LYX'
unit main;
fn main(): int64 { var r: int64 := sys_dup3(1, 5, 0); PrintInt(r); return 0; }
LYX
printf 'fn main(): int64 { return sys_futex(0, 0, 0, 0, 0, 0); }\n' > "$TMP/unb.lyx"

zaehl() { python3 -I - "$1" "$ROOT/src/backend/arm64/macos_dispatch.lyx" <<'PY'
import sys, struct, re
d = open(sys.argv[1], 'rb').read()
w = [struct.unpack_from('<I', d, i)[0] for i in range(0, len(d) - 3, 4)]
disp = bytes.fromhex(re.search(r'return "([0-9a-f]+)"c', open(sys.argv[2]).read()).group(1))
print(w.count(0xD4000001), w.count(0xD426C000), w.count(0xD4001001), int(disp in d))
PY
}

"$LYXC" --target=macos-arm64 --std-path="$ROOT" "$TMP/sys.lyx" -o "$TMP/mac" >"$TMP/mac.log" 2>&1; rc=$?
read svc brk bsd disp < <(zaehl "$TMP/mac")
if [ "$rc" = 0 ] && [ "$svc" = 0 ] && [ "$brk" = 0 ] && [ "$bsd" -ge 2 ] && [ "$disp" = 1 ]; then
  ok "macos-arm64: Verteiler im Erzeugnis, kein svc #0, kein brk #0x3600"
else bad "macos-arm64: rc=$rc svc#0=$svc brk=$brk svc#0x80=$bsd verteiler=$disp"; fi
"$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/sys.lyx" -o "$TMP/lin" >"$TMP/lin.log" 2>&1
read svc brk bsd disp < <(zaehl "$TMP/lin")
if [ "$svc" -ge 1 ] && [ "$bsd" = 0 ] && [ "$disp" = 0 ]; then ok "linux arm64 (Gegenprobe): svc #0, kein Verteiler"
else bad "linux arm64: svc#0=$svc svc#0x80=$bsd verteiler=$disp"; fi
"$LYXC" --target=macos-arm64 --std-path="$ROOT" "$TMP/unb.lyx" -o "$TMP/unb" >"$TMP/unb.log" 2>&1
if grep -q "^warning: macos-arm64: Linux-Syscall 98 hat keine BSD-Entsprechung" "$TMP/unb.log" && ! grep -q "Syscall 93 \|Syscall 94 " "$TMP/unb.log"; then
  ok "unbekannte Nummer (futex 98): Warnung beim Bau"
else bad "unbekannte Nummer: $(grep -m3 -i 'warn\|error' "$TMP/unb.log")"; fi

# Die eingecheckten Bytes passen zur Quelle macos_dispatch.s (braucht llvm-mc).
if command -v llvm-mc >/dev/null || command -v llvm-mc-21 >/dev/null; then
  if bash "$ROOT/tools/macos_dispatch_bytes.sh" | cmp -s - "$ROOT/src/backend/arm64/macos_dispatch.lyx"; then
    ok "macos_dispatch.lyx entspricht macos_dispatch.s"
  else bad "macos_dispatch.lyx ist veraltet: tools/macos_dispatch_bytes.sh neu laufen lassen"; fi
else echo "SKIP llvm-mc fehlt: Bytes nicht gegen die Quelle geprueft"; fi

# Jede Nummer in macos_dispatch.s steht auch in _macBekannt (sonst falsche Warnung).
python3 -I - "$ROOT" <<'PY'
import re, sys
r = sys.argv[1]
s = open(r + '/src/backend/arm64/macos_dispatch.s').read()
asm = {int(n) for n in re.findall(r'^  (?:einfach|wenn) (\d+),', s, re.M)}
e = open(r + '/src/backend/arm64/emit_arm64.lyx').read()
body = e[e.index('fn _macBekannt'):]; body = body[:body.index('\n}\n')]
lyx = {int(n) for n in re.findall(r'n == (\d+)', body)}
for a, b in re.findall(r'n >= (\d+) && n <= (\d+)', body):
    lyx |= set(range(int(a), int(b) + 1))
print(sorted(asm ^ lyx)); sys.exit(0 if asm == lyx else 1)
PY
[ $? = 0 ] && ok "_macBekannt == macos_dispatch.s" || bad "_macBekannt weicht vom Verteiler ab"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
