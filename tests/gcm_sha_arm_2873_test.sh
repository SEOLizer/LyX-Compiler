#!/usr/bin/env bash
# tests/gcm_sha_arm_2873_test.sh — #2873 auf AArch64: GHASH (PMULL/PMULL2, Builtin
# 564), SHA-256 (SHA256H/H2/SU0/SU1, Builtin 568) und ueber sie AES-GCM und SHA-256
# der stdlib.
#
# Gemessen wird:
#   1. WERT unter qemu-aarch64 -cpu max gegen feste Vektoren: AES-GCM mit AAD und
#      Klartext ueber mehrere Bloecke (Referenz: cryptography AESGCM), SHA-256 ueber
#      200 Byte (Referenz: hashlib). Die Vektoren stehen unten fest, damit der Test
#      keine Python-Bibliothek zur Laufzeit braucht.
#   2. Dieselben Werte mit Zusage (+aes,+pmull,+sha2), OHNE Zusage (Rueckfall in
#      Software, kein Abbruch) und auf x86-64 (Referenz-Weg).
#   3. BEIDSEITIG am Erzeugnis (#1823): PMULL und SHA256H stehen nur mit Zusage im
#      Erzeugnis, der Rueckfall hat keinen dieser Befehle.
#
# Kodierungen gegen aarch64-linux-gnu-as -march=armv8-a+crypto gegengerechnet.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
. "$(dirname "$0")/lib/qemu.sh"   # #2048
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi

K=a74f730f92c1ecedbcf471b7cf4f2180
N=1d10b6a406ad21e4361b028c
A=3fc8ac15be8d46686ad802b2951c34f541f48f0594804109ecf67e73c05ff0084b75c0b2c2c02fff6f945a2198d9773c
P=cd7a2537ec3b12fe74fc871b37217e667effc2a79679d290d01a763d62de3dedf70f89927a3e17850c2ba641dcc811a63b6eedff28219882090d1c14d5dfbeff29201a6c693ebd5a914bc9799fc0c217
M=ce62a95241e1f86681da1b37fc2a8fd6f8bc071903c388391fbd952916c08b0357648f3f6bba74214a8499d17d8436f880e7a4212d8e2ef7a948ac419d6d2c6c0af71f4fad38ad3c494069ec84b9bd0d1039e1ce371cff6eb3cb6b01cc8f21a5fc835c91f0220b8f98ed0dd1a4b79d3dac18c0784a62627de52a046c89aa272a49b559e5277a4156a13abeb5b30b9e0784093ea54830a9231db9072f36c6597038b6a15b35b996a3fdf5ded3a4289edee594576ad546bfa5f5d2b1b52c9036945fba8779acf34f6d
# Erwartet: 80 Byte Chiffrat, 16 Byte Tag, 32 Byte SHA-256 -- je Byte eine Zeile (dezimal).
EXP_HEX=a69619defda798e8a976cfb557c4181fb025422f282d634a351897c30299fc491df88ce8addfc1fe86e9ff63fa253b9690dd6430e5d560ffd73d76b22ada5594261bc7cded3c566b50e065b212d2f496931d34c60b05211e15ac70c900b6489eaebffa3d06fd2db226d9cb297f9b2c2718e20b9ab809aebe1b785bda4e1a2f1d
python3 -I - "$TMP" "$K" "$N" "$A" "$P" "$M" "$EXP_HEX" <<'PY'
import sys, os
T, K, N, A, P, M, E = sys.argv[1:8]
def byt(name, hx):
    b = bytes.fromhex(hx)
    s = f"  var {name}: int64 := alloc({max(len(b),1)});\n"
    s += "".join(f"  poke8({name} + {i}, {x});\n" for i, x in enumerate(b))
    return s
body = "import std.crypto.aesgcm;\nimport std.crypto.sha256;\n"
body += "fn dump(p: int64, n: int64): void {\n  var i: int64 := 0;\n  while (i < n) { var w: int64 := peek8(p + i); PrintLn(w); i := i + 1; }\n}\n"
body += "fn main(): int64 {\n"
body += byt("key", K) + byt("non", N) + byt("aad", A) + byt("pt", P) + byt("msg", M)
body += "  var outc: int64 := alloc(80);\n  var tag: int64 := alloc(16);\n  var dig: int64 := alloc(32);\n"
body += "  var ok: bool := AesGcmSeal(key, 16, non, 12, aad, 48, pt, 80, outc, tag, 16);\n"
body += "  dump(outc, 80); dump(tag, 16);\n  SHA256(msg, 200, dig); dump(dig, 32);\n  return 0;\n}\n"
open(os.path.join(T, "e2e.lyx"), "w").write(body)
exp = bytes.fromhex(E)
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(x) for x in exp) + "\n")
PY
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'pmull':lambda x:(x&0xFFE0FC00)==0x0EE0E000,'pmull2':lambda x:(x&0xFFE0FC00)==0x4EE0E000,
      'sha256h':lambda x:(x&0xFFE0F000)==0x5E004000,'sha256su0':lambda x:(x&0xFFFFFC00)==0x5E282800}
print(sum(pats[sys.argv[2]](x) for x in w))" "$1" "$2"; }
build() { # name flags... -> $TMP/<name>
  local n=$1; shift
  ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/e2e.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1
}
if build hw --target=arm64 --target-cpu=+aes,+pmull,+sha2; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "arm64 mit Zusage (+aes,+pmull,+sha2): GCM-Chiffrat, Tag und SHA-256 stimmen"; else no "arm64 mit Zusage weicht ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
else no "arm64 mit Zusage uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi
if build sw --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/sw" > "$TMP/sw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/sw.out" "$TMP/exp.txt"; then ok "arm64 ohne Zusage: Rueckfall in Software liefert dieselben Werte"; else no "arm64 ohne Zusage weicht ab (rc=$rc)"; fi
else no "arm64 ohne Zusage uebersetzt nicht"; fi
if build x86 ; then
  ( ulimit -c 0; "$TMP/x86" > "$TMP/x86.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/x86.out" "$TMP/exp.txt"; then ok "x86-64 (Referenzweg) liefert dieselben Werte"; else no "x86-64 weicht ab (rc=$rc)"; fi
else no "x86-64 uebersetzt nicht"; fi

hw_pmull=$(( $(cnt "$TMP/hw" pmull) + $(cnt "$TMP/hw" pmull2) )); hw_sha=$(cnt "$TMP/hw" sha256h)
sw_pmull=$(( $(cnt "$TMP/sw" pmull) + $(cnt "$TMP/sw" pmull2) )); sw_sha=$(cnt "$TMP/sw" sha256h)
if [ "$hw_pmull" -ge 4 ] && [ "$hw_sha" -ge 16 ]; then ok "Erzeugnis mit Zusage: PMULL $hw_pmull, SHA256H $hw_sha"; else no "Erzeugnis mit Zusage ohne die Befehle (PMULL $hw_pmull, SHA256H $hw_sha)"; fi
if [ "$sw_pmull" -eq 0 ] && [ "$sw_sha" -eq 0 ]; then ok "Erzeugnis ohne Zusage: kein PMULL, kein SHA256H"; else no "Erzeugnis ohne Zusage enthaelt Hardwarebefehle (PMULL $sw_pmull, SHA256H $sw_sha)"; fi

# Ohne +pmull: die Uebersetzung gelingt, der Aufruf endet mit rc 1 (lauter Abbruch
# aus _emitAbbruchEins), nie mit stillem Ergebnis. Genau diese eine Erwartung.
printf 'import std.alloc;\nfn main(): int64 { var z: int64 := alloc(16); var h: int64 := alloc(16); ghash_blocks(z, h, z, 1); return 0; }\n' > "$TMP/gh_nocpu.lyx"
if ( cd "$ROOT" && timeout 300 "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/gh_nocpu.lyx" -o "$TMP/gh_nocpu" ) >"$TMP/gh_nocpu.log" 2>&1; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/gh_nocpu" >/dev/null 2>&1 ); rc=$?
  if [ "$rc" -eq 1 ]; then ok "ghash_blocks ohne +pmull: uebersetzt, Aufruf bricht laut mit rc 1 ab"; else no "ghash_blocks ohne +pmull: rc=$rc statt 1"; fi
else no "ghash_blocks ohne +pmull: Uebersetzung schlaegt fehl"; sed -n 1,3p "$TMP/gh_nocpu.log"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
