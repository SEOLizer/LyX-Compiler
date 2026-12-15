#!/bin/bash
# #2884: CLMUL (Zbc/Zbkc) auf RISC-V -- zwei Luecken mit einem Befehlspaar:
#   1. GHASH/AES-GCM lief nur ueber die bitweise GF(2^128)-Multiplikation
#      (128 Runden je Block);
#   2. CRC32: RISC-V hat KEINEN CRC-Befehl, der Ersatz ist CLMUL mit
#      Barrett-Reduktion.
#
# Der WERT wird gemessen (Invariantentests sind hier blind, #1829), gegen
# unabhaengig gerechnete Erwartung (Python: zlib.crc32, bitweises GCM-Produkt,
# bitweises Carry-less-Produkt), beide Richtungen, beidseitig am Erzeugnis:
#   * clmul/clmulh: Raender 0, 1, beide Operanden mit oberstem Bit, -1;
#   * GHASH Zbc gegen bitweisen Weg UND gegen Python, Laengen 0/16/17/100;
#   * NIST-GCM-Testfall 2 (Seal) mit dem CLMUL-Weg;
#   * CRC beide Pruefwerte NEBENEINANDER ("123456789" -> 0xCBF43926 und
#     0xE3069283), Laengen 0..19 und 300, damit die Variantenverwechslung
#     (PR #799) und die Restbehandlung nicht zurueckkommen;
#   * der Befehl steht NUR mit Zusage im Erzeugnis, ohne Zusage bricht ein
#     clmul-Aufruf laut ab (rc 1) statt mit SIGILL zu sterben, und auf einer
#     CPU ohne Zbc rechnet das Zbc-Erzeugnis ueber den Softwareweg richtig.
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
bau() {   # Quelle Ziel [Optionen] -> Programm
  "$LYXC" --std-path="$REPO" --target=riscv64 $3 "$T/$1.lyx" -o "$T/$1.$2" > "$T/l.log" 2>&1 || { echo "FAIL $1 ($2) uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
}
vergleich() {  # Name Ist Soll
  if [ "$2" = "$3" ]; then pr ok "$1"; else pr no "$1: abweichend"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | head -4; fi
}

# ── 1) clmul / clmulh ───────────────────────────────────────────────────────
cat > "$T/cl.lyx" <<'LYX'
import std.io;
fn z(a: int64, b: int64) {
  var lo: int64 := clmul(a, b);
  var hi: int64 := clmulh(a, b);
  Print(lo); Print(" "); PrintLn(hi);
}
fn main(): int64 {
  z(0, 0x1234567890ABCDEF); z(1, 0x1234567890ABCDEF); z(0x1234567890ABCDEF, 1);
  z(0x8000000000000000, 0x8000000000000000); z(0 - 1, 0 - 1); z(0xE100000000000000, 0x0123456789ABCDEF);
  z(3, 3); z(0x8000000000000001, 0x8000000000000001);
  return 0;
}
LYX
cat > "$T/cl.erw" <<'ERW'
0 0
1311768467294899695 0
1311768467294899695 0
0 4611686018427387904
6148914691236517205 6148914691236517205
5692549928996306944 70993282620180476
5 0
1 4611686018427387904
ERW
bau cl zbc "--target-cpu=+zbc"; bau cl base ""
vergleich "clmul/clmulh == Handrechnung (Raender, 0, 1, -1, oberstes Bit)" "$(run "$T/cl.zbc" rv64,zbc=true)" "$(cat "$T/cl.erw")"
( ulimit -c 0; "$QEMU_RISCV64" -cpu rv64,zbc=true "$T/cl.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "ohne Zusage bricht clmul laut ab (rc 1), kein SIGILL" || pr no "ohne Zusage: rc $rc (erwartet 1)"
cnt=0; while read -r w; do [ $(( 0x$w & 0xFE00707F )) -eq $(( 0x0A001033 )) ] && cnt=$((cnt+1)); done < <(od -An -v -tx4 -w4 "$T/cl.zbc" | tr -d ' ')
cnt0=0; while read -r w; do [ $(( 0x$w & 0xFE00707F )) -eq $(( 0x0A001033 )) ] && cnt0=$((cnt0+1)); done < <(od -An -v -tx4 -w4 "$T/cl.base" | tr -d ' ')
[ "$cnt" -ge 1 ] && [ "$cnt0" -eq 0 ] && pr ok "CLMUL steht nur mit Zusage im Erzeugnis ($cnt gegen $cnt0)" || pr no "CLMUL-Zaehlung: mit $cnt, ohne $cnt0"
"$LYXC" --std-path="$REPO" --target=x86_64 "$T/cl.lyx" -o "$T/cl.x86" > "$T/l.log" 2>&1
( ulimit -c 0; "$T/cl.x86" >/dev/null 2>&1 ); [ "$?" = 1 ] && pr ok "x86-64: clmul uebersetzt, der Aufruf endet laut (rc 1)" || pr no "x86-64: clmul endete nicht laut"

# ── 2) GHASH ────────────────────────────────────────────────────────────────
cat > "$T/gh.lyx" <<'LYX'
import std.io;
import std.crypto.aesgcm;
fn hex(p: int64) {
  var i: int64 := 0;
  while (i < 16) { var b: int64 := peek8(p + i); Print(b); Print(" "); i := i + 1; }
  PrintLn("");
}
fn main(): int64 {
  var h: int64 := alloc(16); var d: int64 := alloc(100); var o: int64 := alloc(16);
  var s: int64 := 0x12345678;
  var i: int64 := 0;
  while (i < 16) { s := (s * 1103515245 + 12345) & 0x7FFFFFFF; poke8(h + i, (s >> 8) & 255); i := i + 1; }
  i := 0;
  while (i < 100) { s := (s * 1103515245 + 12345) & 0x7FFFFFFF; poke8(d + i, (s >> 8) & 255); i := i + 1; }
  AesGcmGhash(h, d, 100, o); hex(o);
  AesGcmGhash(h, d, 16, o); hex(o);
  AesGcmGhash(h, d, 17, o); hex(o);
  AesGcmGhash(h, d, 0, o); hex(o);
  AesGcmNurSoftware(1);
  AesGcmGhash(h, d, 100, o); hex(o);
  AesGcmGhash(h, d, 16, o); hex(o);
  AesGcmGhash(h, d, 17, o); hex(o);
  AesGcmGhash(h, d, 0, o); hex(o);
  return 0;
}
LYX
cat > "$T/gh.erw" <<'ERW'
226 151 20 248 214 224 2 210 107 173 37 44 229 79 24 234 
114 100 200 221 212 182 203 170 237 184 120 106 12 19 0 210 
163 136 109 128 0 164 31 131 177 196 120 181 187 73 227 57 
0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 
ERW
bau gh zbc "--target-cpu=+zbc"
out=$(run "$T/gh.zbc" rv64,zbc=true)
vergleich "GHASH mit CLMUL == unabhaengiges Python (Laengen 100/16/17/0)" "$(printf '%s\n' "$out" | head -4)" "$(cat "$T/gh.erw")"
vergleich "GHASH: Zbc-Weg == bitweiser Weg im selben Erzeugnis" "$(printf '%s\n' "$out" | head -4)" "$(printf '%s\n' "$out" | tail -4)"
# Kann die CPU kein Zbc, rechnet dasselbe Erzeugnis ueber den Softwareweg richtig.
out2=$(run "$T/gh.zbc" rv64,zbc=false,zbkc=false)
vergleich "Zbc-Erzeugnis auf CPU ohne Zbc: richtig ueber den Softwareweg" "$(printf '%s\n' "$out2" | head -4)" "$(cat "$T/gh.erw")"

# ── 3) AES-GCM, NIST-Testfall 2 ─────────────────────────────────────────────
cat > "$T/gcm.lyx" <<'LYX'
import std.io;
import std.crypto.aesgcm;
fn main(): int64 {
  var k: int64 := alloc(16); var n: int64 := alloc(12); var p: int64 := alloc(16); var c: int64 := alloc(16); var t: int64 := alloc(16);
  var i: int64 := 0;
  while (i < 16) { poke8(k + i, 0); poke8(p + i, 0); i := i + 1; }
  i := 0; while (i < 12) { poke8(n + i, 0); i := i + 1; }
  var ok: bool := AesGcmSeal(k, 16, n, 12, 0, 0, p, 16, c, t, 16);
  i := 0; while (i < 16) { var b: int64 := peek8(c + i); Print(b); Print(" "); i := i + 1; }
  PrintLn("");
  i := 0; while (i < 16) { var b: int64 := peek8(t + i); Print(b); Print(" "); i := i + 1; }
  PrintLn("");
  return 0;
}
LYX
cat > "$T/gcm.erw" <<'ERW'
3 136 218 206 96 182 163 146 243 40 194 185 113 178 254 120 
171 110 71 212 44 236 19 189 245 58 103 178 18 87 189 223 
ERW
bau gcm zbc "--target-cpu=+zbc"
vergleich "AES-GCM Seal (NIST-Testfall 2: C=0388dace.., T=ab6e47d4..) mit CLMUL" "$(run "$T/gcm.zbc" rv64,zbc=true)" "$(cat "$T/gcm.erw")"

# ── 4) CRC32, beide Varianten ───────────────────────────────────────────────
cat > "$T/crc.lyx" <<'LYX'
import std.io;
import std.cpu.crc32_riscv;
fn main(): int64 {
  var d: int64 := alloc(300);
  var i: int64 := 0; var s: int64 := 7;
  while (i < 300) { s := (s * 1103515245 + 12345) & 0x7FFFFFFF; poke8(d + i, (s >> 8) & 255); i := i + 1; }
  var t: int64 := alloc(16);
  poke8(t,49);poke8(t+1,50);poke8(t+2,51);poke8(t+3,52);poke8(t+4,53);poke8(t+5,54);poke8(t+6,55);poke8(t+7,56);poke8(t+8,57);
  var a: int64 := Crc32RiscvClmul(t, 9); var b: int64 := Crc32cRiscvClmul(t, 9);
  Print(a); Print(" "); PrintLn(b);
  var lens: int64 := 0;
  while (lens < 20) {
    var x: int64 := Crc32RiscvClmul(d, lens); var y: int64 := Crc32cRiscvClmul(d, lens);
    Print(x); Print(" "); PrintLn(y);
    lens := lens + 1;
  }
  var x2: int64 := Crc32RiscvClmul(d, 300); var y2: int64 := Crc32cRiscvClmul(d, 300);
  Print(x2); Print(" "); PrintLn(y2);
  return 0;
}
LYX
cat > "$T/crc.erw" <<'ERW'
3421780262 3808858755
0 0
3372436214 917085598
1618405359 1945344100
2310813559 2776071783
2626670830 1082997677
1696808038 3723942664
2623754213 2635419938
3673403887 3153352000
1287424415 2052344429
1177184384 3122067501
1095580280 1920650103
3106468675 1564069741
3384435205 3123811752
3178963470 3134627314
148843647 346365232
3943269219 3177286714
3040128194 1886807278
1859213371 2139985393
2178919909 3896037306
484627647 4176592271
621068170 665286593
ERW
bau crc zbc "--target-cpu=+zbc"
out=$(run "$T/crc.zbc" rv64,zbc=true)
vergleich "CRC32 IEEE und Castagnoli: Laengen 0..19 und 300 == zlib/bitweise" "$out" "$(cat "$T/crc.erw")"
first=$(printf '%s\n' "$out" | head -1)
[ "$first" = "3421780262 3808858755" ] && pr ok "Pruefwerte nebeneinander: 0xCBF43926 und 0xE3069283" || pr no "Pruefwerte: '$first'"
bau crc zbkc "--target-cpu=+zbkc"
vergleich "CRC32 auch mit der kleineren Zusage +zbkc" "$(run "$T/crc.zbkc" rv64,zbc=false,zbkc=true)" "$(cat "$T/crc.erw")"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: CLMUL, GHASH, AES-GCM und CRC32 auf RISC-V (#2884)"
