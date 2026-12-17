#!/usr/bin/env bash
# tests/hash_city_farm32_3378_test.sh -- #3378: HashCity32 und HashFarm32 sind die
# echten Verfahren (CityHash v1.1, farmhashmk::Hash32), Wertvergleich gegen die
# Referenztabelle tests/data/hash32_3378_kat.txt.
#
# Referenz: libabsl_city (CityHash32) und libfarmhash (farmhashmk::Hash32); das
# C++-Programm steht daneben (hash32_3378_ref.cc.txt). Zeilen "len city farm":
# Byte i = ((i*7+3) mod 250)+1 fuer Laenge 0..300 (alle Zweige: 0..4, 5..12,
# 13..24, >24 mit 1..15 Schleifendurchlaeufen), dazu "H<len>" mit Bytes >= 128
# (die Vorlage liest Laenge 0..4 als signed char) fuer Laenge 1..40.
# Warum mk und nicht farmhash::Hash32: dieses waehlt je CPU eine Variante (nt/su/sa);
# mk ist die plattformunabhaengige (= Fingerprint32).
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/h32.lyx" <<'LYX'
unit main;
import std.io;
import std.hash;
import std.alloc;

fn hx8(v: int64): void {
  var i: int64 := 28;
  while (i >= 0) {
    var n: int64 := (v >> i) & 15;
    if (n < 10) { PrintChar(48 + n); } else { PrintChar(87 + n); }
    i -= 4;
  }
}

fn zeile(buf: int64, len: int64): void {
  poke8(buf + len, 0);
  hx8(HashCity32(buf as pchar)); PrintStr(" "c);
  hx8(HashFarm32(buf as pchar)); PrintStr("\n"c);
}

fn main(): int64 {
  var buf: int64 := alloc(400);
  var len: int64 := 0;
  while (len <= 300) {
    var i: int64 := 0;
    while (i < len) { poke8(buf + i, ((i * 7 + 3) % 250) + 1); i += 1; }
    PrintInt(len); PrintStr(" "c);
    zeile(buf, len);
    len += 1;
  }
  len := 1;
  while (len <= 40) {
    var i: int64 := 0;
    while (i < len) { poke8(buf + i, 255 - ((i * 5) % 120)); i += 1; }
    PrintStr("H"c); PrintInt(len); PrintStr(" "c);
    zeile(buf, len);
    len += 1;
  }
  return 0;
}
LYX

if ! "$LYXC" --std-path=. "$TMP/h32.lyx" -o "$TMP/h32" > "$TMP/h32.log" 2>&1; then
  nok "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/h32.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; "$TMP/h32" > "$TMP/h32.out" 2> "$TMP/h32.err" ); rc=$?
[ "$rc" -eq 0 ] || nok "Lauf rc=$rc: $(head -c 200 "$TMP/h32.err")"

KAT=tests/data/hash32_3378_kat.txt
[ "$(wc -l < "$TMP/h32.out")" -eq "$(wc -l < $KAT)" ] && ok "341 Zeilen" || nok "Zeilenzahl weicht ab"
# Je Zeile ein Wertvergleich (City und Farm getrennt), nicht nur ein Gesamtvergleich.
bad_c=$(paste -d' ' "$KAT" "$TMP/h32.out" | awk '$2 != $5 {n++; if (n==1) f=$1} END {print n+0, f}')
bad_f=$(paste -d' ' "$KAT" "$TMP/h32.out" | awk '$3 != $6 {n++; if (n==1) f=$1} END {print n+0, f}')
[ "${bad_c%% *}" = 0 ] && ok "HashCity32 = libabsl_city CityHash32 (alle Zeilen)" || nok "HashCity32 weicht ab (Zeilen, erste Laenge): $bad_c"
[ "${bad_f%% *}" = 0 ] && ok "HashFarm32 = farmhashmk::Hash32 (alle Zeilen)" || nok "HashFarm32 weicht ab (Zeilen, erste Laenge): $bad_f"
# Gegenprobe: die beiden Verfahren sind nicht dieselbe Rechnung (ab Laenge 13 verschieden).
[ "$(awk '$1>=13 && $1<=300 && $2==$3 {n++} END {print n+0}' $KAT)" -eq 0 ] && ok "Referenz: City32 und Farm32 ab Laenge 13 verschieden" || nok "Referenz entartet"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
