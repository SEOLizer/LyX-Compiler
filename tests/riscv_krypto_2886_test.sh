#!/bin/bash
# #2886: skalare Krypto auf RISC-V -- AES (Zkne/Zknd, IDs 560..563) und SHA-256
# (Zknh, die vier Sigma-Funktionen EINZELN, IDs 600..603).
#
# Vorher senkten alle diese Builtins auf riscv zu IRO_PANIC, also lief AES dort
# ueber die T-Table aus aescore.lyx -- die Zugriffsfolge haengt am Datum und ist
# ueber den Cache beobachtbar. Der Nachweis misst den WERT (#1829): FIPS 197
# C.1/C.3, FIPS 180-4 (zwei Standardnachrichten + Mehrblock), Sigma-Funktionen
# gegen unabhaengig gerechnetes Python, beidseitig am Erzeugnis (#1823) und auf
# CPUs mit UND ohne die Erweiterung.
# NICHT gemessen (und hier benannt, nicht als gruen gemeldet): AES-192 (die
# Unit hat keine AES192KeyExpand), SHA-512, XPERM8, echte Hardware.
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
vergleich() { if [ "$2" = "$3" ]; then pr ok "$1"; else pr no "$1: abweichend"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | head -4; fi; }
# Worte mit maske/wert zaehlen (od, kein objdump noetig)
zaehle() { od -An -v -tx4 -w4 "$1" | tr -d ' ' | awk -v m="$2" -v v="$3" 'BEGIN{m=strtonum(m);v=strtonum(v)} {w=strtonum("0x"$1); if (and(w,m)==v) n++} END{print n+0}'; }

# ── AES: FIPS 197 C.1 (AES-128) und C.3 (AES-256) ───────────────────────────
cat > "$T/aes.lyx" <<'LYX'
import std.crypto.aes;
import std.io;

fn hex(p: int64, n: int64) {
  var zif: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(p + i);
    PrintChar(peek8((zif as int64) + ((b >> 4) & 15)));
    PrintChar(peek8((zif as int64) + (b & 15)));
    i := i + 1;
  }
  PrintStr("\n");
}

fn main(): int64 {
  // FIPS 197, Anhang C.1: Schluessel 00..0f, Klartext 00112233445566778899aabbccddeeff
  var key: pchar  := alloc(32) as pchar;
  var pt: pchar   := alloc(16) as pchar;
  var i: int64 := 0;
  while (i < 32) { poke8((key as int64) + i, i); i := i + 1; }
  i := 0;
  while (i < 16) { poke8((pt as int64) + i, i * 17); i := i + 1; }

  var ek: pchar  := alloc(16 * 15) as pchar;
  var blk: pchar := alloc(16) as pchar;

  // ── AES-128 ───────────────────────────────────────────────────────────────
  AES128KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, peek8((pt as int64) + i)); i := i + 1; }
  aes_enc_block(blk as int64, blk as int64, ek as int64, 10);
  PrintStr("K128 "); hex(blk as int64, 16);
  var dk: pchar := alloc(16 * 15) as pchar;
  AESNIDecKeySchedule(ek, 10, dk);
  aes_dec_block(blk as int64, blk as int64, dk as int64, 10);
  PrintStr("R128 "); hex(blk as int64, 16);

  // ── AES-256 ───────────────────────────────────────────────────────────────
  // FIPS 197, Anhang C.3: Schluessel 00..1f, derselbe Klartext.
  // AES-192 fehlt in dieser Unit (keine AES192KeyExpand) -- nicht Gegenstand
  // dieses Tests, und das steht hier, damit es nicht als geprueft gilt.
  AES256KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, peek8((pt as int64) + i)); i := i + 1; }
  aes_enc_block(blk as int64, blk as int64, ek as int64, 14);
  PrintStr("K256 "); hex(blk as int64, 16);
  AESNIDecKeySchedule(ek, 14, dk);
  aes_dec_block(blk as int64, blk as int64, dk as int64, 14);
  PrintStr("R256 "); hex(blk as int64, 16);

  // ── Bitgleichheit Hardware gegen die Softwarefassung ──────────────────────
  // Nicht nur ueber die Vektoren: 64 unterschiedliche Bloecke, Schluessel und
  // Klartext aus einem einfachen Generator. Geprueft wird der WERT, byteweise.
  AES128KeyExpand(key, ek);
  var hw: pchar := alloc(16) as pchar;
  var sw: pchar := alloc(16) as pchar;
  var ungleich: int64 := 0;
  var runde: int64 := 0;
  while (runde < 64) {
    i := 0;
    while (i < 16) {
      var v: int64 := (runde * 31 + i * 17 + 7) & 255;
      poke8((hw as int64) + i, v);
      poke8((sw as int64) + i, v);
      i := i + 1;
    }
    aes_enc_block(hw as int64, hw as int64, ek as int64, 10);
    var r: pchar := AESEncryptBlockWithKey(sw, ek, 10);
    i := 0;
    while (i < 16) {
      if (peek8((hw as int64) + i) != peek8((r as int64) + i)) { ungleich := ungleich + 1; }
      i := i + 1;
    }
    runde := runde + 1;
  }
  PrintStr("DIFF "); Print(ungleich); PrintStr("\n");
  PrintStr("HWBLOCK "); Print(AESHwBlock()); PrintStr("\n");
  return 0;
}
LYX
bau aes zk "--target-cpu=+zkne,+zknd"; bau aes base ""
out=$(run "$T/aes.zk" rv64,zkne=true,zknd=true)
w() { printf '%s\n' "$out" | awk -v k="$1" '$1==k{print $2}'; }
vergleich "AES-128 trifft FIPS 197 C.1" "$(w K128)" 69c4e0d86a7b0430d8cdb78070b4c55a
vergleich "AES-256 trifft FIPS 197 C.3" "$(w K256)" 8ea2b7ca516745bfeafc49904b496089
vergleich "AES-128 Entschluesselung gibt den Klartext" "$(w R128)" 00112233445566778899aabbccddeeff
vergleich "AES-256 Entschluesselung gibt den Klartext" "$(w R256)" 00112233445566778899aabbccddeeff
vergleich "64 Bloecke: Hardware bitgleich zur Softwarefassung" "$(w DIFF)" 0
vergleich "AESHwBlock() meldet mit Zusage und Faehigkeit 1" "$(w HWBLOCK)" 1
n=$(zaehle "$T/aes.zk" 0xFE00707F 0x36000033); n2=$(zaehle "$T/aes.zk" 0xFE00707F 0x3E000033); n3=$(zaehle "$T/aes.zk" 0xFFF0707F 0x30001013)
[ "$n" -ge 1 ] && [ "$n2" -ge 1 ] && [ "$n3" -ge 1 ] && pr ok "aes64esm/aes64dsm/aes64im stehen mit Zusage im Erzeugnis ($n/$n2/$n3)" || pr no "AES-Befehle fehlen mit Zusage ($n/$n2/$n3)"
z=$(( $(zaehle "$T/aes.base" 0xFE00707F 0x36000033) + $(zaehle "$T/aes.base" 0xFE00707F 0x3E000033) + $(zaehle "$T/aes.base" 0xFE00707F 0x32000033) + $(zaehle "$T/aes.base" 0xFE00707F 0x3A000033) + $(zaehle "$T/aes.base" 0xFFF0707F 0x30001013) ))
[ "$z" -eq 0 ] && pr ok "ohne Zusage steht KEIN AES64-Befehl im Erzeugnis" || pr no "ohne Zusage $z AES64-Worte"
( ulimit -c 0; "$QEMU_RISCV64" -cpu rv64,zkne=true,zknd=true "$T/aes.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "ohne Zusage endet der Aufruf laut (rc 1), nicht mit SIGILL oder falschem Geheimtext" || pr no "ohne Zusage rc $rc (erwartet 1)"
# CPU ohne Zkne/Zknd, Erzeugnis MIT Zusage: die Weiche waehlt Software, AES-GCM stimmt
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
GCME=$(python3 -I -c "
print(' '.join(str(b) for b in bytes.fromhex('0388dace60b6a392f328c2b971b2fe78'))+' ');print(' '.join(str(b) for b in bytes.fromhex('ab6e47d42cec13bdf53a67b21257bddf'))+' ')")
bau gcm zk "--target-cpu=+zkne,+zknd,+zbc"
vergleich "AES-GCM (NIST-Testfall 2) mit Zkne/Zknd" "$(run "$T/gcm.zk" rv64,zkne=true,zknd=true,zbc=true)" "$GCME"
vergleich "dasselbe Erzeugnis auf CPU OHNE Zkne/Zknd: Weiche waehlt Software, Ergebnis gleich" "$(run "$T/gcm.zk" rv64,zkne=false,zknd=false,zbc=false)" "$GCME"

# ── SHA-256: FIPS 180-4 und Mehrblock, Zknh ─────────────────────────────────
cat > "$T/sh.lyx" <<'LYX'
import std.io;
import std.crypto.sha256;
fn hex(p: int64, n: int64) {
  var zif: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) { var b: int64 := peek8(p + i); PrintChar(peek8((zif as int64) + ((b >> 4) & 15))); PrintChar(peek8((zif as int64) + (b & 15))); i := i + 1; }
  PrintStr("\n");
}
fn main(): int64 {
  var out: int64 := alloc(32);
  var m1: pchar := "abc"c;
  SHA256(m1 as int64, 3, out); hex(out, 32);
  var m2: pchar := "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"c;
  SHA256(m2 as int64, 56, out); hex(out, 32);
  SHA256(m2 as int64, 0, out); hex(out, 32);
  var big: int64 := alloc(1000);
  var i: int64 := 0; while (i < 1000) { poke8(big + i, (i * 7 + 3) & 255); i := i + 1; }
  SHA256(big, 1000, out); hex(out, 32);
  SHA256(big, 129, out); hex(out, 32);
  return 0;
}
LYX
SHE=$(cat <<'ERW'
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
1e9bc38cbf860b9ec31918b065f9b52476c549a782e0e7990bed8ce3868d2371
307f8fc2c1622b92762e818d39a185d4d667ad49a4b07ceae1f4afa008a93ec4
ERW
)
bau sh zk "--target-cpu=+zknh"; bau sh base ""
vergleich "SHA-256 mit Zknh: 'abc', 448-Bit-Nachricht, leer, 1000 und 129 Byte" "$(run "$T/sh.zk" rv64,zknh=true)" "$SHE"
vergleich "dasselbe Erzeugnis auf CPU ohne Zknh: Software, gleiches Ergebnis" "$(run "$T/sh.zk" rv64,zknh=false)" "$SHE"
vergleich "ohne Zusage (Software) gleiches Ergebnis" "$(run "$T/sh.base" rv64,zknh=true)" "$SHE"
n=$(zaehle "$T/sh.zk" 0xFFF0707F 0x10201013); [ "$n" -ge 1 ] && pr ok "sha256sig0 steht mit Zusage im Erzeugnis" || pr no "sha256sig0 fehlt mit Zusage"
z=$(( $(zaehle "$T/sh.base" 0xFFF0707F 0x10001013) + $(zaehle "$T/sh.base" 0xFFF0707F 0x10101013) + $(zaehle "$T/sh.base" 0xFFF0707F 0x10201013) + $(zaehle "$T/sh.base" 0xFFF0707F 0x10301013) ))
[ "$z" -eq 0 ] && pr ok "ohne Zusage steht KEIN Sigma-Befehl im Erzeugnis" || pr no "ohne Zusage $z Sigma-Worte"

# ── die vier Sigma-Funktionen einzeln, Raender ──────────────────────────────
cat > "$T/sg.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var xs: int64[8];
  xs[0] := 0; xs[1] := 1; xs[2] := 0x80000000; xs[3] := 0xFFFFFFFF; xs[4] := 0x6a09e667; xs[5] := 0xdeadbeef; xs[6] := 0x12345678; xs[7] := 0xFFFFFFFF80000001;
  var i: int64 := 0;
  while (i < 8) {
    var x: int64 := xs[i];
    var a: int64 := sha256_sig0(x); var b: int64 := sha256_sig1(x); var c: int64 := sha256_sum0(x); var d: int64 := sha256_sum1(x);
    Print(a); Print(" "); Print(b); Print(" "); Print(c); Print(" "); PrintLn(d);
    i := i + 1;
  }
  return 0;
}
LYX
SGE=$(cat <<'ERW'
0 0 0 0
33570816 40960 1074267136 69206144
285220864 2117632 537133568 34603072
536870911 4194303 4294967295 4294967295
3121411458 3487947324 3458249854 1438012688
2882738955 1755168748 3056477612 878580899
3892111086 2717353545 1712612468 895593434
318791680 2158592 1611400704 103809216
ERW
)
bau sg zk "--target-cpu=+zknh"; bau sg base ""
vergleich "sha256_sig0/sig1/sum0/sum1 == Python (0, 1, MSB, alle Einsen, Obergrenze nicht nullerweitert)" "$(run "$T/sg.zk" rv64,zknh=true)" "$SGE"
( ulimit -c 0; "$QEMU_RISCV64" -cpu rv64,zknh=true "$T/sg.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "ohne Zusage bricht sha256_sig0 laut ab (rc 1)" || pr no "ohne Zusage rc $rc (erwartet 1)"
"$LYXC" --std-path="$REPO" --target=x86_64 "$T/sg.lyx" -o "$T/sg.x86" > "$T/l.log" 2>&1
( ulimit -c 0; "$T/sg.x86" >/dev/null 2>&1 ); [ "$?" = 1 ] && pr ok "x86-64: uebersetzt, Aufruf endet laut (rc 1)" || pr no "x86-64: sha256_sig0 endete nicht laut"
# arm-cm4/xtensa: der Zweig ist derselbe IRO_PANIC wie hier fuer arm64; das
# Beispielprogramm nutzt alloc/Felder, die es auf freistehenden Zielen nicht gibt,
# darum dort NICHT gemessen (benannt, nicht gruen gemeldet).
if "$LYXC" --std-path="$REPO" --target=arm64 "$T/sg.lyx" -o "$T/sg.arm64" > "$T/l.log" 2>&1; then pr ok "arm64: uebersetzt (Panikzweig bleibt)"; else pr no "arm64: $(grep -m1 -i error "$T/l.log")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: skalare Krypto auf RISC-V (#2886 Teil 1+2)"
