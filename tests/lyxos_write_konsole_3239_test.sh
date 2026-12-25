#!/usr/bin/env bash
# tests/lyxos_write_konsole_3239_test.sh -- write(fd, buf, n) auf lyxos: fd 1 und 2
# sind die KONSOLE, jeder andere fd bleibt VFS (#3239).
#
# Vorher ging `write(STDOUT_FILENO, ...)` auf lyxos an sys_write (95), das fd 1
# nicht kennt: still verloren. Betroffen waren PrintStrLn, PrintInt usw. aus
# src/std/io.lyx -- und damit `lyxc --version` auf dem Geraet.
#
# GEPRUEFT WIRD AM ERZEUGNIS (der Kernel laeuft nur in QEMU, siehe
# tools/lyxos_lyxc_version.sh -- dort steht die Wirkung: PASS = Versionszeile im
# Terminal). Der Test misst BEIDE SEITEN, denn ein Test, der nur die Konsole
# belegt, waere auch von einem write erfuellt, das ALLES an die Konsole schickt
# und damit Dateischreiben (fd >= 3) zerstoert:
#   Konsole:  LEA rcx,[rax-1]; CMP rcx,1; JA rel32   (48 8D 48 FF 48 83 F9 01 0F 87)
#             dahinter MOV rax,0x203
#   VFS:      MOV rax,1 (48 B8 01 00 00 00 00 00 00 00) bleibt im Erzeugnis
# Vor dem Fix fehlte die Pruefung, und 0x203 stand nur im PrintStr-Builtin.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Mit write: Pruefung und beide Zweige muessen im Erzeugnis stehen.
cat > "$TMP/mit.lyx" <<'L'
unit main;
fn main(): int64 {
  var s: pchar := "x"c;
  write(1, s, 1);
  write(2, s, 1);
  var fd: int64 := open("/tmp/x"c, 0, 0);
  write(fd, s, 1);
  return 0;
}
L
# Ohne write: Gegenprobe, dass das Muster nicht ohnehin im Erzeugnis steht.
cat > "$TMP/ohne.lyx" <<'L'
unit main;
fn main(): int64 { var s: pchar := "x"c; PrintStr(s); return 0; }
L
for n in mit ohne; do
  if ! ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/$n.lyx" -o "$TMP/$n.lbf" ) >"$TMP/$n.log" 2>&1; then
    echo "FAIL $n uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$n.log" | cut -c1-100)"; exit 1
  fi
done

cnt() { python3 -I - "$1" "$2" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
pat = bytes.fromhex(sys.argv[2])
print(d.count(pat))
PY
}
PRUEF="488d48ff4883f9010f87"
c_mit=$(cnt "$TMP/mit.lbf" $PRUEF); c_ohne=$(cnt "$TMP/ohne.lbf" $PRUEF)
[ "$c_mit" -ge 3 ] && ok "jeder der drei write-Aufrufe traegt die fd-Pruefung ($c_mit)" || no "fd-Pruefung vor dem Syscall fehlt ($c_mit von 3)"
[ "$c_ohne" = "0" ] && ok "Gegenprobe: ohne write steht die Pruefung nicht im Erzeugnis" || no "Gegenprobe: Muster steht auch ohne write ($c_ohne)"

# Konsole: hinter der Pruefung wird 0x203 geladen (mov rax, 0x203).
k=$(python3 -I - "$TMP/mit.lbf" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
pr = bytes.fromhex("488d48ff4883f9010f87")
mov = bytes.fromhex("48b80302000000000000")
n = 0; i = 0
while True:
    i = d.find(pr, i)
    if i < 0: break
    if d.find(mov, i, i + 80) >= 0: n += 1
    i += 1
print(n)
PY
)
[ "$k" -ge 3 ] && ok "hinter jeder Pruefung folgt der Konsolen-Syscall 0x203 ($k)" || no "Konsolen-Syscall 0x203 fehlt hinter der Pruefung ($k von 3)"

# VFS: der Zweig fuer andere fds ruft sys_write 1 -- 95 kommt am SYSCALL-Eingang nicht an (#4028).
v=$(cnt "$TMP/mit.lbf" "48b80100000000000000")
alt=$(cnt "$TMP/mit.lbf" "48b85f00000000000000")
[ "$alt" = 0 ] && ok "keine 95 mehr im Erzeugnis" || no "noch $alt mal mov rax,95"
[ "$v" -ge 3 ] && ok "VFS-Zweig bleibt: mov rax,1 steht $v mal" || no "VFS-Zweig (1) fehlt ($v)"

echo; echo "$PASS PASS, $FAIL FAIL"; [ "$FAIL" = "0" ]
