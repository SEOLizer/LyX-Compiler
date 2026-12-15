#!/bin/bash
# #2886, Teil 3: tabellenfreier AES-S-Box-Nachschlag mit XPERM8 (Zbkx).
# Gemessen wird der WERT: alle 256 S-Box-Bytes und eine Wortform gegen eine
# unabhaengig gerechnete S-Box (GF(2^8)-Inverse + affine Abbildung, Python), dazu
# beidseitig am Erzeugnis (#1823) und die Weiche Zusage+Faehigkeit.
# NICHT mechanisch bewiesen: "kein datenabhaengiger Speicherzugriff". Der einzige
# Ladebefehl der Schleife traegt den Schleifenzaehler als Index; das steht im
# Quelltext von std/crypto/aes_xperm8.lyx und wird hier nicht aus dem
# Disassemblat gelesen. Ebenso nicht in AESEncryptBlock eingehaengt (Folge-Issue).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
run() { ( ulimit -c 0; ulimit -v 2000000; timeout 60 "$QEMU_RISCV64" -cpu "$2" "$1" 2>/dev/null ); }
bau() { "$LYXC" --std-path="$REPO" --target=riscv64 $3 "$T/$1.lyx" -o "$T/$1.$2" > "$T/l.log" 2>&1 || { echo "FAIL $1 ($2) uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }; }
vergleich() { if [ "$2" = "$3" ]; then pr ok "$1"; else pr no "$1: abweichend"; fi; }
zaehle() { od -An -v -tx4 -w4 "$1" | tr -d ' ' | awk -v m="$2" -v v="$3" 'BEGIN{m=strtonum(m);v=strtonum(v)} {w=strtonum("0x"$1); if (and(w,m)==v) n++} END{print n+0}'; }
cat > "$T/xp.lyx" <<'LYX'
import std.io;
import std.crypto.aes_xperm8;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 256) { Print(AesSboxByteXperm8(i)); PrintStr(" "); i := i + 1; }
  PrintLn("");
  // acht Bytes auf einmal
  var w: int64 := 0x00ff7f8053010203;
  PrintLn(AesSboxXperm8(w));
  return 0;
}
LYX
XPE=$(cat <<'ERW'
99 124 119 123 242 107 111 197 48 1 103 43 254 215 171 118 202 130 201 125 250 89 71 240 173 212 162 175 156 164 114 192 183 253 147 38 54 63 247 204 52 165 229 241 113 216 49 21 4 199 35 195 24 150 5 154 7 18 128 226 235 39 178 117 9 131 44 26 27 110 90 160 82 59 214 179 41 227 47 132 83 209 0 237 32 252 177 91 106 203 190 57 74 76 88 207 208 239 170 251 67 77 51 133 69 249 2 127 80 60 159 168 81 163 64 143 146 157 56 245 188 182 218 33 16 255 243 210 205 12 19 236 95 151 68 23 196 167 126 61 100 93 25 115 96 129 79 220 34 42 144 136 70 238 184 20 222 94 11 219 224 50 58 10 73 6 36 92 194 211 172 98 145 149 228 121 231 200 55 109 141 213 78 169 108 86 244 234 101 122 174 8 186 120 37 46 28 166 180 198 232 221 116 31 75 189 139 138 112 62 181 102 72 3 246 14 97 53 87 185 134 193 29 158 225 248 152 17 105 217 142 148 155 30 135 233 206 85 40 223 140 161 137 13 191 230 66 104 65 153 45 15 176 84 187 22 
7140126041136985979
ERW
)
bau xp zb "--target-cpu=+zbkx"; bau xp base ""
vergleich "alle 256 S-Box-Bytes und die Wortform == unabhaengige S-Box" "$(run "$T/xp.zb" rv64,zbkx=true)" "$XPE"
n=$(zaehle "$T/xp.zb" 0xFE00707F 0x28004033); z=$(zaehle "$T/xp.base" 0xFE00707F 0x28004033)
[ "$n" -ge 1 ] && [ "$z" -eq 0 ] && pr ok "XPERM8 steht nur mit Zusage im Erzeugnis ($n gegen $z)" || pr no "XPERM8-Zaehlung: mit $n, ohne $z"
( ulimit -c 0; "$QEMU_RISCV64" -cpu rv64,zbkx=true "$T/xp.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "ohne Zusage endet der Aufruf laut (rc 1)" || pr no "ohne Zusage rc $rc (erwartet 1)"
cat > "$T/xp2.lyx" <<'LYX'
import std.io;
import std.crypto.aes_xperm8;
fn main(): int64 { PrintLn(AesSboxXperm8Vorhanden()); return 0; }
LYX
bau xp2 zb "--target-cpu=+zbkx"; bau xp2 base ""
vergleich "Weiche: Zusage UND CPU kann Zbkx -> 1" "$(run "$T/xp2.zb" rv64,zbkx=true)" 1
vergleich "Weiche: Zusage, aber CPU ohne Zbkx -> 0" "$(run "$T/xp2.zb" rv64,zbkx=false)" 0
vergleich "Weiche: CPU kann Zbkx, aber keine Zusage -> 0" "$(run "$T/xp2.base" rv64,zbkx=true)" 0
"$LYXC" --std-path="$REPO" --target=x86_64 "$T/xp.lyx" -o "$T/xp.x86" > "$T/l.log" 2>&1
( ulimit -c 0; "$T/xp.x86" >/dev/null 2>&1 ); [ "$?" = 1 ] && pr ok "x86-64: uebersetzt, Aufruf endet laut (rc 1)" || pr no "x86-64: xperm8 endete nicht laut"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: XPERM8-S-Box auf RISC-V (#2886 Teil 3)"
