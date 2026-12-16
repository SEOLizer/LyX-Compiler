#!/usr/bin/env bash
# tests/cloud_3369_test.sh — #3369: sigv4 uriEncode (grosse Hexziffern),
# cfExtractValue (ohne Anfuehrungszeichen), SpacesObjectCopy (srcRegion),
# SigV4SignExtra (Zusatzkopf in SignedHeaders). Gemessen wird der WERT.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; PASS=0; FAIL=0
trap 'rm -rf "$TMP"' EXIT
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/cloud_3369.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1; then
  no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
run() { ( ulimit -v 4000000; timeout 30 "$@" 2>&1 ); }
O1="$(run "$TMP/p" 1)"
case "$O1" in *"X-Amz-Security-Token=a%2Fb%2Bc%3Dd&"*) ok "uriEncode: %2F %2B %3D grossgeschrieben";; *) no "uriEncode" "$O1";; esac
O2="$(run "$TMP/p" 2)"
case "$O2" in *"SignedHeaders=host;x-amz-content-sha256;x-amz-copy-source;x-amz-date,"*) ok "Zusatzkopf steht in SignedHeaders";; *) no "SignedHeaders" "$O2";; esac
S3="$(run strace -f -e trace=socket,connect -o "$TMP/s3.txt" "$TMP/p" 3)"
S4="$(run strace -f -e trace=socket,connect -o "$TMP/s4.txt" "$TMP/p" 4)"
n3=$(grep -c "socket(\|connect(" "$TMP/s3.txt"); n4=$(grep -c "socket(\|connect(" "$TMP/s4.txt")
[ "$n3" = "0" ] && case "$S3" in *"rc=0"*) ok "Copy mit anderer srcRegion: rc 0, keine Anfrage";; *) no "Copy rc" "$S3";; esac || no "Copy anderer Region sendet ($n3 Netzaufrufe)" "$S3"
[ "$n4" -gt 0 ] && ok "Copy mit gleicher Region geht bis ins Netz ($n4 Aufrufe)" || no "Copy gleiche Region" "kein Netzaufruf: $S4"
O5="$(run "$TMP/p" 5)"
[ "$O5" = 'id=[abc123] raw=["abc123"] n=[42] o=[{"x":1}] z=[null] e=[]' ] && ok "cfExtractValue: String ohne Anfuehrungszeichen, Zahl/Objekt/null/leer unveraendert" || no "cfExtractValue" "$O5"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
