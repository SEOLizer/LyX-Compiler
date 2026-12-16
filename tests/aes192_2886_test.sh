#!/bin/bash
# #2886 (b): AES-192 -- AES192KeyExpand, AES192CBCEncrypt/Decrypt in std/crypto/aes.lyx.
#
# Gemessen wird der WERT, nicht das Vorhandensein (#1829):
#  - FIPS 197 C.2 (AES-192, Schluessel 00..17, Klartext 00112233..ff) fuer Block
#    Verschluesselung UND Entschluesselung -- eine Hand-Vorlage ist hier nicht
#    gegeben, der Wert kommt aus dem Standard.
#  - CBC-192 gegen `openssl enc -aes-192-cbc` (unabhaengige Erwartung, PKCS#7),
#    Entschluesselung gegen den Klartext.
#  - Pfade: Software (AESForceSoftware(1)) auf jedem Ziel; auf x86-64 zusaetzlich
#    der AES-NI-Weg; auf riscv64 die Software-Referenz ohne Zusage und mit
#    Zkne/Zknd (AES-Befehle, IDs 560..563).
# NICHT gemessen (benannt): AES-192-CTR und der CTR_DRBG-Pfad -- es gibt sie
# fuer AES-128/256 nicht als AES-192-Gegenstueck im Bestand; Nachzug steht im
# Issue #2886.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if ! command -v openssl >/dev/null 2>&1; then echo "SKIP: kein openssl (unabhaengige Erwartung fehlt)"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
vergleich() { if [ "$2" = "$3" ]; then pr ok "$1"; else pr no "$1: abweichend"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | head -4; fi; }

# Erwartung aus openssl: Schluessel 00..17, IV 10..1f, Klartext (i*7)&255 fuer i < 37
KEYHEX=$(python3 -c 'print(bytes(range(24)).hex())')
IVHEX=$(python3 -c 'print(bytes(range(16,32)).hex())')
PTHEX=$(python3 -c 'print(bytes((i*7)&255 for i in range(37)).hex())')
CBCEXP=$(python3 -c 'import sys; sys.stdout.buffer.write(bytes((i*7)&255 for i in range(37)))' \
  | openssl enc -aes-192-cbc -K "$KEYHEX" -iv "$IVHEX" -nosalt 2>/dev/null | od -An -v -tx1 | tr -d ' \n')
[ -n "$CBCEXP" ] || { echo "FAIL openssl liefert keine Erwartung"; exit 1; }
FIPSCT=dda97ca4864cdfe06eaf70a0ec0d7191     # FIPS 197 C.2

cat > "$T/a192.lyx" <<'LYX'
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
  var key: pchar := alloc(32) as pchar;
  var iv: pchar := alloc(16) as pchar;
  var pt: pchar := alloc(64) as pchar;
  var ct: pchar := alloc(128) as pchar;
  var back: pchar := alloc(128) as pchar;
  var ek: pchar := alloc(256) as pchar;
  var blk: pchar := alloc(16) as pchar;
  var i: int64 := 0;
  while (i < 24) { poke8((key as int64) + i, i); i := i + 1; }
  i := 0; while (i < 16) { poke8((iv as int64) + i, 16 + i); i := i + 1; }
  i := 0; while (i < 37) { poke8((pt as int64) + i, (i * 7) & 255); i := i + 1; }

  // ── Block: FIPS 197 C.2 ───────────────────────────────────────────────────
  AES192KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, i * 17); i := i + 1; }
  AESEncryptBlockWithKey(blk, ek, 12);
  PrintStr("B192 "); hex(blk as int64, 16);
  AESDecryptBlockWithKey(blk, ek, 12);
  PrintStr("R192 "); hex(blk as int64, 16);

  // ── CBC-192, Software-Referenz ────────────────────────────────────────────
  AESForceSoftware(1);
  var n: int64 := AES192CBCEncrypt(key, iv, pt, 37, ct);
  PrintStr("CS192 "); hex(ct as int64, n);
  var m: int64 := AES192CBCDecrypt(key, iv, ct, n, back);
  PrintStr("DS192 "); PrintInt(m); PrintStr(" "); hex(back as int64, 37);
  AESForceSoftware(0);

  // ── CBC-192 auf dem Standardweg (AES-NI auf x86, Zkne/Zknd auf riscv mit Zusage) ─
  n := AES192CBCEncrypt(key, iv, pt, 37, ct);
  PrintStr("C192 "); hex(ct as int64, n);
  m := AES192CBCDecrypt(key, iv, ct, n, back);
  PrintStr("D192 "); PrintInt(m); PrintStr(" "); hex(back as int64, 37);
  return 0;
}
LYX

HOSTKEY="$KEYHEX"
bau_host() { "$LYXC" --std-path="$REPO" "$T/a192.lyx" -o "$T/a192.host" > "$T/l.log" 2>&1 || { echo "FAIL uebersetzt nicht (host): $(grep -m1 -i error "$T/l.log")"; exit 1; }; }
bau_rv() { "$LYXC" --std-path="$REPO" --target=riscv64 $1 "$T/a192.lyx" -o "$T/a192.$2" > "$T/l.log" 2>&1 || { echo "FAIL uebersetzt nicht ($2): $(grep -m1 -i error "$T/l.log")"; exit 1; }; }

# Erwartete Zeilen: FIPS C.2 (Enc/Dec), CBC aus openssl, Rueckweg = Klartext
PTX=$PTHEX
erwarte() {
  printf 'B192 %s\nR192 00112233445566778899aabbccddeeff\nCS192 %s\nDS192 37 %s\nC192 %s\nD192 37 %s\n' \
    "$FIPSCT" "$CBCEXP" "$PTX" "$CBCEXP" "$PTX"
}
EXP=$(erwarte)

ulimit -v 4000000
bau_host
GOT=$( ( ulimit -c 0; timeout 60 "$T/a192.host" 2>/dev/null ) )
vergleich "x86-64: AES-192 Block (FIPS C.2) und CBC-192 gegen openssl, Software- und Standardweg" "$GOT" "$EXP"
# Beidseitig: Gegenprobe, dass der Pruefling wirklich den Erwartungswert trifft, nicht eine leere Ausgabe.
[ -n "$GOT" ] && pr ok "x86-64: Ausgabe nicht leer" || pr no "x86-64: leere Ausgabe"

if [ -z "$QEMU_RISCV64" ]; then
  echo "HINWEIS: kein qemu-riscv64 -- riscv-Teil nicht gemessen (kein Gruen)"
else
  bau_rv "" base
  GOT=$( ( ulimit -c 0; timeout 60 "$QEMU_RISCV64" -cpu rv64 "$T/a192.base" 2>/dev/null ) )
  vergleich "riscv64 ohne Zusage (Software-Referenz): AES-192 Block und CBC-192" "$GOT" "$EXP"
  bau_rv "--target-cpu=+zkne,+zknd" zk
  GOT=$( ( ulimit -c 0; timeout 60 "$QEMU_RISCV64" -cpu rv64,zkne=true,zknd=true "$T/a192.zk" 2>/dev/null ) )
  vergleich "riscv64 mit Zkne/Zknd: AES-192 Block und CBC-192" "$GOT" "$EXP"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-192 (#2886 b)"
