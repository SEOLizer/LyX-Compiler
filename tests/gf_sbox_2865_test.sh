#!/usr/bin/env bash
# tests/gf_sbox_2865_test.sh — #2865: tabellenfreie AES-S-Box (SubByte) und
# GF(2^8)-Multiplikation (GF_mul) in std/crypto/aes.lyx, WERTE gegen FIPS-197.
#
# Die GFNI-Hardwarepfad (gf2p8affineqb) fuehrt qemu-x86_64 -cpu max nicht aus
# (SIGILL, gemessen) und ist deshalb hier nicht pruefbar. Gemessen wird der
# Software-Pfad: alle 256 Eingaben der S-Box gegen die Referenz aus FIPS-197
# Abschnitt 5.1.1 (Inverse in GF(2^8) mod 0x11b, dann affine Abbildung mit
# 0x63) und alle 65536 Paare von GF_mul gegen die bitweise Definition.
# Anker aus FIPS-197: S(0x00)=0x63, S(0x53)=0xed, S(0xff)=0x16;
# {57}*{83}={c1}, {57}*{13}={fe} (Abschnitt 4.2.1).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

python3 -I - "$TMP" <<'PY'
import sys, os
T = sys.argv[1]
def gmul(a, b):
    r = 0
    for _ in range(8):
        if b & 1: r ^= a
        hi = a & 0x80
        a = (a << 1) & 0xFF
        if hi: a ^= 0x1B
        b >>= 1
    return r
def ginv(x):
    if x == 0: return 0
    r = 1; b = x; e = 254
    while e:
        if e & 1: r = gmul(r, b)
        b = gmul(b, b); e >>= 1
    return r
def sbox(x):
    v = ginv(x)
    rot = lambda v, n: ((v << n) | (v >> (8 - n))) & 0xFF
    return v ^ rot(v, 1) ^ rot(v, 2) ^ rot(v, 3) ^ rot(v, 4) ^ 0x63
assert sbox(0x00) == 0x63 and sbox(0x53) == 0xED and sbox(0xFF) == 0x16   # Anker FIPS-197
assert gmul(0x57, 0x83) == 0xC1 and gmul(0x57, 0x13) == 0xFE
L = ["import std.crypto.aes;", "fn main(): int64 {", "  var i: int64 := 0;", "  var j: int64 := 0;",
     "  while (i < 256) { PrintLn(SubByte(i)); i += 1; }",
     "  i := 0;",
     "  while (i < 256) { j := 0; while (j < 256) { PrintLn(GF_mul(i, j)); j += 1; } i += 1; }",
     "  return 0;", "}"]
open(os.path.join(T, "sb.lyx"), "w").write("\n".join(L) + "\n")
exp = [sbox(x) for x in range(256)] + [gmul(i, j) for i in range(256) for j in range(256)]
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
PY

if ( cd "$ROOT" && ulimit -v 8000000; timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/sb.lyx" -o "$TMP/sb" ) >"$TMP/build.log" 2>&1; then
  ( ulimit -v 2000000; ulimit -c 0; timeout 120 "$TMP/sb" > "$TMP/out.txt" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/out.txt" "$TMP/exp.txt"; then
    ok "SubByte (alle 256) und GF_mul (alle 65536 Paare) gleich der FIPS-197-Referenz"
  else
    no "Werte weichen ab (rc=$rc)"; diff "$TMP/out.txt" "$TMP/exp.txt" | head -6
  fi
else
  no "Programm uebersetzt nicht"; sed -n 1,3p "$TMP/build.log"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
