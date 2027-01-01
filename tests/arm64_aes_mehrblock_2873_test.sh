#!/usr/bin/env bash
# tests/arm64_aes_mehrblock_2873_test.sh -- #2873, Teil 4: AES-Mehrblock auf arm64.
#   571 aes_enc2_block(dst, src, rk, rounds)   573 aes_enc4_block(dst, src, rk, rounds)
#   572 aes_dec2_block(dst, src, drk, rounds)  574 aes_dec4_block(dst, src, drk, rounds)
# Je Runde wird der Schluessel einmal geladen und auf alle Blocks angewandt
# (AESE/AESMC bzw. AESD/AESIMC). ALLE Blocks werden vor dem ersten Schreiben
# geladen, dst == src ist also erlaubt (std/crypto/aes.lyx ruft es in place).
#
# Der WERT wird gegen eine unabhaengige Erwartung gemessen: die Rundenschluessel
# rechnet dieses Skript in Python (FIPS 197, 5.2), die Blockergebnisse kommen
# aus der Python-Bibliothek `cryptography` (ECB, ohne Auffuellung) und passen zu
# FIPS-197 Anhang C. Der Entschluesselungsplan ist der aequivalente inverse
# Plan (FIPS 197, 5.3.5): drk[0] = rk[n], drk[i] = InvMixColumns(rk[n-i]),
# drk[n] = rk[0]. Ein Invariantentest waere hier blind (#1829).
#
# Erzeugnis beidseitig (#1823): AESE/AESMC bzw. AESD/AESIMC stehen mit Zusage im
# Erzeugnis, in der richtigen Zahl je Block (enc4: 8 AESE, 4 AESMC); ohne Zusage
# bricht der Aufruf laut mit rc 1 ab und enthaelt keinen AESE-Befehl. Auf riscv64
# bleibt 571 beim PANIK-Zweig (keine Mehrblock-API dort).
#
# qemu taugt, weil nur Korrektheit geprueft wird. Keine Zahl ist eine Zeitaussage.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$(dirname "$0")/lib/qemu.sh"   # #2048
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi

python3 -I "$ROOT/tests/lib/aes_mehrblock_gen.py" "$TMP"
if [ $? -ne 0 ]; then echo "FAIL Python-Erwartung"; exit 1; fi
build() { local src=$1 n=$2; shift 2; ( timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/$src.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'aese':0x4E284800,'aesmc':0x4E286800,'aesd':0x4E285800,'aesimc':0x4E287800}
print(sum((x&0xFFFFFC00)==pats[sys.argv[2]] for x in w))" "$1" "$2"; }

if build mb hw --target=arm64 --target-cpu=+aes; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then pr ok "enc2/enc4/dec2/dec4 in place, AES-128/192/256, gegen cryptography und FIPS-197 (Zeilen: $(wc -l < "$TMP/exp.txt"))"; else pr no "Bytes weichen ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
else pr no "arm64 mit +aes uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi

if build ctr ctr --target=arm64 --target-cpu=+aes; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/ctr" > "$TMP/ctr.out" ); rc=$?
  a=$(cnt "$TMP/ctr" aese)
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/ctr.out" "$TMP/ctr_exp.txt" && [ "$a" -ge 8 ]; then pr ok "AES256CTR (77 Byte: Vierer plus Rest) gegen cryptography-CTR, Erzeugnis mit $a AESE"; else pr no "AES256CTR weicht ab (rc=$rc, AESE $a)"; diff "$TMP/ctr.out" "$TMP/ctr_exp.txt" | head -4; fi
else pr no "AES256CTR uebersetzt nicht mit +aes"; sed -n 1,3p "$TMP/ctr.log"; fi

if build enc4 enc4 --target=arm64 --target-cpu=+aes; then
  a=$(cnt "$TMP/enc4" aese); m=$(cnt "$TMP/enc4" aesmc)
  if [ "$a" -eq 8 ] && [ "$m" -eq 4 ]; then pr ok "enc4 im Erzeugnis: 8 AESE (4 Schleife, 4 letzte Runde), 4 AESMC je Block"; else pr no "enc4: AESE $a (erwartet 8), AESMC $m (erwartet 4)"; fi
else pr no "enc4 uebersetzt nicht"; fi

if build dec2 dec2 --target=arm64 --target-cpu=+aes; then
  a=$(cnt "$TMP/dec2" aesd); m=$(cnt "$TMP/dec2" aesimc)
  if [ "$a" -eq 4 ] && [ "$m" -eq 2 ]; then pr ok "dec2 im Erzeugnis: 4 AESD, 2 AESIMC"; else pr no "dec2: AESD $a (erwartet 4), AESIMC $m (erwartet 2)"; fi
else pr no "dec2 uebersetzt nicht"; fi

if build mb nozusage --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/nozusage" >/dev/null 2>&1 ); rc=$?
  a=$(cnt "$TMP/nozusage" aese); d=$(cnt "$TMP/nozusage" aesd)
  if [ "$rc" -eq 1 ] && [ "$a" -eq 0 ] && [ "$d" -eq 0 ]; then pr ok "ohne Zusage: laut rc 1, kein AESE/AESD im Erzeugnis"; else pr no "ohne Zusage: rc=$rc, AESE $a, AESD $d"; fi
else pr no "arm64 ohne Zusage uebersetzt nicht"; fi

if build mb rv --target=riscv64; then
  ( ulimit -c 0; timeout 60 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$TMP/rv" >/dev/null 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ]; then pr ok "riscv64: 571..574 bleiben beim PANIK-Zweig (rc $rc)"; else pr no "riscv64: Aufruf lief durch (rc 0), PANIK fehlt"; fi
else pr no "riscv64 uebersetzt das Testprogramm nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
