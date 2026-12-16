#!/usr/bin/env bash
# tests/hash_city_farm_3362_test.sh -- #3362: HashCity64/HashFarm64 sind die echten
# Verfahren (CityHash v1.1, farmhashna::Hash64), die Hex-Formen schreiben nicht
# in String-Literale, VerifyHash 4 und 5 pruefen gegen Referenzwerte.
#
# Referenz: libabsl_city (CityHash64, CityHash64WithSeed) und libfarmhash
# (farmhashna::Hash64, ::Hash64WithSeed) -- ein C++-Programm rechnete fuer die
# Eingaben "Byte i = ((i*7+3) mod 250)+1", Laenge 0..300, je Zeile
# "len city farm cityseed(12345) farmseed(12345)". Die SHA-256 dieser Tabelle
# steht unten; jede der 301 Zeilen ist damit mitgemessen (alle Zweige: 0..3,
# 4..7, 8..16, 17..32, 33..64, Schleife mit 1..5 Durchlaeufen).
# Ausserdem: BLAKE3("abc") aus der BLAKE3-Literatur.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

TABELLE_SHA256=d65a25463dd9f4d0834c7ff804ea650d653009560d9a51c67bfd50a5dea9b6f1

cat > "$TMP/cf.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;

fn b2i(x: bool): int64 { if (x) { return 1; } return 0; }
fn hx(v: int64): void {
  var i: int64 := 60;
  while (i >= 0) {
    var n: int64 := ((v as uint64) >> i) & 15;
    if (n < 10) { PrintChar(48 + n); } else { PrintChar(87 + n); }
    i -= 4;
  }
}
fn zeile(name: pchar, wert: int64): void {
  PrintStr(name); PrintStr("="c); PrintInt(wert); PrintStr("\n"c);
}
fn text(name: pchar, s: pchar): void {
  PrintStr(name); PrintStr("="c); PrintStr(s); PrintStr("\n"c);
}

fn main(): int64 {
  var buf: int64 := alloc(400);
  var len: int64 := 0;
  while (len <= 300) {
    var i: int64 := 0;
    while (i < len) { poke8(buf + i, ((i * 7 + 3) % 250) + 1); i += 1; }
    poke8(buf + len, 0);
    PrintInt(len); PrintStr(" "c);
    hx(HashCity64(buf as pchar)); PrintStr(" "c);
    hx(HashFarm64(buf as pchar)); PrintStr(" "c);
    hx(HashCity64WithSeed(buf as pchar, 12345)); PrintStr(" "c);
    hx(HashFarm64WithSeed(buf as pchar, 12345)); PrintStr("\n"c);
    len += 1;
  }

  // Verschiedene Eingaben, verschiedene Werte (vorher dreimal dieselbe Zahl).
  PrintStr("T city_abc="c); hx(HashCity64("abc"c)); PrintStr("\n"c);
  PrintStr("T city_abd="c); hx(HashCity64("abd"c)); PrintStr("\n"c);
  PrintStr("T city_xyz="c); hx(HashCity64("xyz"c)); PrintStr("\n"c);
  PrintStr("T farm_abc="c); hx(HashFarm64("abc"c)); PrintStr("\n"c);
  PrintStr("T farm_abd="c); hx(HashFarm64("abd"c)); PrintStr("\n"c);
  PrintStr("T farm_xyz="c); hx(HashFarm64("xyz"c)); PrintStr("\n"c);
  PrintStr("T city_fox="c); hx(HashCity64("The quick brown fox jumps over the lazy dog"c)); PrintStr("\n"c);
  PrintStr("T farm_fox="c); hx(HashFarm64("The quick brown fox jumps over the lazy dog"c)); PrintStr("\n"c);
  PrintStr("T city_leer="c); hx(HashCity64(""c)); PrintStr("\n"c);

  // Hex-Formen: ein Puffer je Aufruf. Der erste Wert muss den zweiten Aufruf
  // ueberleben (bei einem gemeinsamen Literal steht danach der zweite darin).
  var c1: pchar := HashCity64Hex("abc"c);
  var c2: pchar := HashCity64Hex("abd"c);
  var f1: pchar := HashFarm64Hex("abc"c);
  var f2: pchar := HashFarm64Hex("The quick brown fox jumps over the lazy dog"c);
  var b1: pchar := HashBLAKE3Hex("abc"c);
  var b2: pchar := HashBLAKE3Hex("abd"c);
  text("c1"c, c1); text("c2"c, c2); text("f1"c, f1); text("f2"c, f2);
  text("b1"c, b1); text("b2"c, b2);
  zeile("zeiger_city_verschieden"c, b2i((c1 as int64) != (c2 as int64)));
  zeile("zeiger_farm_verschieden"c, b2i((f1 as int64) != (f2 as int64)));
  zeile("zeiger_b3_verschieden"c, b2i((b1 as int64) != (b2 as int64)));
  zeile("laenge_city"c, StrLen(c1));
  zeile("laenge_b3"c, StrLen(b1));
  HashHexFree(c1); HashHexFree(c2); HashHexFree(f1); HashHexFree(f2);
  HashHexFree(b1); HashHexFree(b2);

  // VerifyHash 4 (City64) und 5 (Farm64): beide Seiten.
  zeile("vh4_richtig"c, b2i(VerifyHash("abc"c, 4, "24a5b3a074e7f369"c)));
  zeile("vh4_gross"c, b2i(VerifyHash("abc"c, 4, "24A5B3A074E7F369"c)));
  zeile("vh4_fremde_daten"c, b2i(VerifyHash("abd"c, 4, "24a5b3a074e7f369"c)));
  zeile("vh4_ein_zeichen"c, b2i(VerifyHash("abc"c, 4, "24a5b3a074e7f368"c)));
  zeile("vh4_leer"c, b2i(VerifyHash("abc"c, 4, ""c)));
  zeile("vh4_praefix"c, b2i(VerifyHash("abc"c, 4, "24a5b3a0"c)));
  zeile("vh4_laenger"c, b2i(VerifyHash("abc"c, 4, "24a5b3a074e7f3690"c)));
  zeile("vh5_richtig"c, b2i(VerifyHash("The quick brown fox jumps over the lazy dog"c, 5, "abbe83f33b1b5134"c)));
  zeile("vh5_nicht_city"c, b2i(VerifyHash("The quick brown fox jumps over the lazy dog"c, 5, "c268724928feca7d"c)));
  zeile("vh4_city_fox"c, b2i(VerifyHash("The quick brown fox jumps over the lazy dog"c, 4, "c268724928feca7d"c)));
  zeile("vh5_fremde_daten"c, b2i(VerifyHash("The quick brown fox jumps over the lazy dog!"c, 5, "abbe83f33b1b5134"c)));
  zeile("vh5_leer"c, b2i(VerifyHash("abc"c, 5, ""c)));
  // Erwartungswert aus der Hex-Funktion selbst (frueher Aliasing auf das Literal).
  var e: pchar := HashFarm64Hex("abc"c);
  zeile("vh5_selbst"c, b2i(VerifyHash("abc"c, 5, e)));
  zeile("vh5_selbst_fremd"c, b2i(VerifyHash("abd"c, 5, e)));
  zeile("vh2_blake3_fest"c, b2i(VerifyHash("abc"c, 2, "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"c)));
  return 0;
}
EOF

if ! "$LYXC" --std-path=. "$TMP/cf.lyx" -o "$TMP/cf" > "$TMP/cf.log" 2>&1; then
  nok "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/cf.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
# Erster Lauf des neuen Codes unter Adressraumdeckel (CLAUDE.md).
( ulimit -v 4000000; "$TMP/cf" > "$TMP/cf.out" 2> "$TMP/cf.err" ); rc=$?
if [ "$rc" -ne 0 ]; then nok "Lauf rc=$rc: $(head -c 200 "$TMP/cf.err")"; fi

head -301 "$TMP/cf.out" > "$TMP/tab.txt"
[ "$(wc -l < "$TMP/tab.txt")" -eq 301 ] && ok "301 Tabellenzeilen" || nok "Tabelle hat nicht 301 Zeilen"
if [ "$(sha256sum < "$TMP/tab.txt" | cut -d' ' -f1)" = "$TABELLE_SHA256" ]; then
  ok "City64/Farm64 (mit und ohne Seed), Laengen 0..300 = libabsl_city/libfarmhash"
else
  nok "Tabelle weicht von der Referenz ab; erste Abweichung gegen Stichproben:"
  grep -E '^(0|1|3|4|8|16|17|32|33|64|65|300) ' "$TMP/tab.txt" | head -12
fi

erwartet() {
  if grep -qxF "$1=$2" "$TMP/cf.out"; then ok "$1 = $2"; else nok "$1: erwartet $2, Ausgabe: $(grep -m1 -F "$1=" "$TMP/cf.out")"; fi
}
erwartet "T city_abc" 24a5b3a074e7f369
erwartet "T city_abd" afb154ed8b59a777
erwartet "T city_xyz" 503c5cdc323530ac
erwartet "T farm_abc" 24a5b3a074e7f369
erwartet "T farm_abd" afb154ed8b59a777
erwartet "T farm_xyz" 503c5cdc323530ac
erwartet "T city_fox" c268724928feca7d
erwartet "T farm_fox" abbe83f33b1b5134
erwartet "T city_leer" 9ae16a3b2f90404f
erwartet c1 24a5b3a074e7f369
erwartet c2 afb154ed8b59a777
erwartet f1 24a5b3a074e7f369
erwartet f2 abbe83f33b1b5134
erwartet b1 6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85
erwartet zeiger_city_verschieden 1
erwartet zeiger_farm_verschieden 1
erwartet zeiger_b3_verschieden 1
erwartet laenge_city 16
erwartet laenge_b3 64
erwartet vh4_richtig 1
erwartet vh4_gross 1
erwartet vh4_fremde_daten 0
erwartet vh4_ein_zeichen 0
erwartet vh4_leer 0
erwartet vh4_praefix 0
erwartet vh4_laenger 0
erwartet vh5_richtig 1
erwartet vh5_nicht_city 0
erwartet vh4_city_fox 1
erwartet vh5_fremde_daten 0
erwartet vh5_leer 0
erwartet vh5_selbst 1
erwartet vh5_selbst_fremd 0
erwartet vh2_blake3_fest 1
# b2 ist BLAKE3("abd"): verschieden von b1 (kein gemeinsamer Puffer).
if [ "$(grep -m1 '^b2=' "$TMP/cf.out")" != "b1=$(grep -m1 '^b1=' "$TMP/cf.out" | cut -d= -f2)" ] \
   && [ -n "$(grep -m1 '^b2=' "$TMP/cf.out" | cut -d= -f2)" ]; then
  ok "b2 verschieden von b1"; else nok "b2 gleich b1 oder leer"; fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
