#!/usr/bin/env bash
# PQC gegen OpenSSL (>= 3.5) als zweite Messsonde neben den ACVP-Vektoren
# (#3024): KEM in beide Richtungen, Signaturen in beide Richtungen, je mit
# gekipptem Byte. Die Rohschluessel stehen bei OpenSSL am Ende der DER-Huelle;
# der SPKI-Kopf ist je Verfahren konstant und wird fuer unseren Schluessel
# uebernommen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
v="$(openssl version 2>/dev/null | awk '{print $2}')"
case "$v" in
  3.[5-9]*|3.[1-9][0-9]*|[4-9].*) ;;
  *) echo "SKIP OpenSSL >= 3.5 fehlt (gefunden: ${v:-keines})"; exit 0 ;;
esac
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
fail=0
if ! timeout 120 "$LYXC" --std-path="$ROOT" "$ROOT/tests/pqc_interop_helfer.lyx" -o "$TMP/h" >"$TMP/build" 2>&1; then
  echo "FAIL Helfer uebersetzt nicht"; tail -5 "$TMP/build"; exit 1
fi
cd "$TMP" || exit 1
ok()  { echo "PASS $1"; }
bad() { echo "FAIL $1"; fail=1; }
helfer() { echo "$1 $2" > cmd; timeout 300 ./h; }
kipp() { # $1 = Datei, kippt das unterste Bit von Byte 100
  local b; b=$(od -An -tu1 -j100 -N1 "$1" | tr -d ' ')
  printf "\\$(printf '%03o' $((b ^ 1)))" | dd of="$1" bs=1 seek=100 conv=notrunc 2>/dev/null
}
# Schluesselpaar von OpenSSL: pk.bin/sk.bin roh, kopf.der = SPKI ohne Schluessel
paar() { # $1 = OpenSSL-Name, $2 = PK-Laenge, $3 = SK-Laenge
  openssl genpkey -algorithm "$1" -out priv.pem 2>/dev/null &&
  openssl pkey -in priv.pem -pubout -out pub.pem &&
  openssl pkey -in priv.pem -pubout -outform DER -out pub.der &&
  openssl pkey -in priv.pem -outform DER -out priv.der || return 1
  tail -c "$2" pub.der > pk.bin
  head -c $(( $(wc -c < pub.der) - $2 )) pub.der > kopf.der
  tail -c "$3" priv.der > sk.bin
}

# Kennung in std.crypto.pqc.pqc : OpenSSL-Name : PK : SK
for satz in 1:ML-KEM-512:800:1632 2:ML-KEM-768:1184:2400 3:ML-KEM-1024:1568:3168; do
  IFS=: read -r alg name pkl skl <<<"$satz"
  paar "$name" "$pkl" "$skl" || { bad "$name genpkey"; continue; }
  if helfer e "$alg" && openssl pkeyutl -decap -inkey priv.pem -in ct.bin -secret ss2.bin &&
     cmp -s ss.bin ss2.bin; then ok "$name wir kapseln ein, OpenSSL aus"; else bad "$name wir kapseln ein"; fi
  if openssl pkeyutl -encap -inkey pub.pem -pubin -out ct.bin -secret ss2.bin &&
     helfer d "$alg" && cmp -s ss.bin ss2.bin; then ok "$name OpenSSL kapselt ein, wir aus"; else bad "$name wir kapseln aus"; fi
  kipp ct.bin
  if helfer d "$alg" && ! cmp -s ss.bin ss2.bin; then ok "$name gekippter Ciphertext gibt anderes Geheimnis"; else bad "$name gekippter Ciphertext"; fi
done

head -c 1000 /dev/urandom > msg.bin
for satz in 4:ML-DSA-44:1312:2560 5:ML-DSA-65:1952:4032 6:ML-DSA-87:2592:4896 \
            7:SLH-DSA-SHA2-128s:32:64 8:SLH-DSA-SHA2-256s:64:128; do
  IFS=: read -r alg name pkl skl <<<"$satz"
  paar "$name" "$pkl" "$skl" || { bad "$name genpkey"; continue; }
  # wir signieren, OpenSSL prueft gegen den Schluessel in unserer Huelle
  cat kopf.der pk.bin > unser.der
  if helfer s "$alg" && openssl pkeyutl -verify -pubin -inkey unser.der -keyform DER \
       -rawin -in msg.bin -sigfile sig.bin >/dev/null 2>&1; then ok "$name wir signieren, OpenSSL prueft"; else bad "$name wir signieren"; fi
  kipp sig.bin
  if openssl pkeyutl -verify -pubin -inkey unser.der -keyform DER -rawin -in msg.bin \
       -sigfile sig.bin >/dev/null 2>&1; then bad "$name OpenSSL nimmt gekippte Signatur"; else ok "$name gekippt: OpenSSL lehnt ab"; fi
  if openssl pkeyutl -sign -inkey priv.pem -rawin -in msg.bin -out sig.bin && helfer v "$alg"; then
    ok "$name OpenSSL signiert, wir pruefen"; else bad "$name wir pruefen"; fi
  kipp sig.bin
  helfer v "$alg"; rc=$?
  if [ "$rc" -eq 1 ]; then ok "$name gekippt: wir lehnen ab"; else bad "$name gekippte Signatur (rc=$rc)"; fi
done
exit $fail
