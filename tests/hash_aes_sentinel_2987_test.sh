#!/usr/bin/env bash
# tests/hash_aes_sentinel_2987_test.sh -- #2987, #2988, #2989, #3005:
# Passwort-Hashes und CBC-Entschluesselung.
#
# #2987  AES128/256CBCDecrypt prueften die PKCS#7-Fuellung und zogen sie nur bei
#        gueltigem Ergebnis ab -- bei ungueltiger Fuellung kam die VOLLE
#        Blocklaenge zurueck, ohne Meldung. Ein veraenderter Geheimtext sah aus
#        wie ein 16 Byte laengerer Klartext. CBC ohne Authentisierung erkennt
#        eine Veraenderung nur an der Fuellung; dieser eine Hinweis wurde
#        verworfen. Der Defekt stand ZWEIMAL in der Unit, in beiden CBC-Formen.
# #2988  HashPBKDF2Hex und HashArgon2Hex benutzten ein String-LITERAL als
#        Schreibpuffer: jeder Aufruf gab denselben Zeiger zurueck und
#        ueberschrieb das vorherige Ergebnis. Wer zwei Hashes verglich -- der
#        Normalfall bei einer Passwortpruefung -- verglich zweimal denselben
#        Wert und bekam immer "gleich". HashArgon2Formatted war ein Stub
#        (`return "";`), Argon2Verify gab IMMER false zurueck.
# #2989  HashPBKDF2 gab 8 von 32 gerechneten Byte zurueck; HashArgon2* faltete
#        auf int64. 64 Bit sind gegen eine Vorberechnung nicht geschuetzt,
#        gleichgueltig wie viele Runden davor laufen.
# #3005  HashSHA256Bytes war in std.hash UND std.crypto.sha256 deklariert -- wer
#        beide Ketten importierte, kam nicht durch die sema, auch ohne die
#        Funktion je aufzurufen.
#
# Sollwerte: PBKDF2 gegen Pythons hashlib.pbkdf2_hmac bitgenau; Argon2id gegen
# libsodium selbst (dieselbe Bibliothek prueft, was sie abgeleitet hat).
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

uebersetze() {
  if ! "$LYXC" --std-path=. "$1" -o "$2" > "$2.log" 2>&1; then
    nok "uebersetzt nicht: $(basename "$1") -- $(grep -m1 -iE 'error' "$2.log")"
    return 1
  fi
  return 0
}

# ───────────────────────────── #3005: beide SHA-256-Ketten zusammen
cat > "$TMP/dup.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.crypto.sha256;
import std.alloc;
fn main(): int64 {
  // "abc" -> ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
  var m: pchar := "abc"c;
  var a: int64 := alloc(32);
  var b: int64 := alloc(32);
  HashSHA256Bytes(m as int64, 3, a);
  SHA256(m as int64, 3, b);
  var gleich: int64 := 1;
  var i: int64 := 0;
  while (i < 32) {
    if (peek8(a + i) != peek8(b + i)) { gleich := 0; }
    i += 1;
  }
  PrintStr("gleich "c); PrintInt(gleich); PrintStr("\n"c);
  PrintStr("erstes "c); PrintInt(peek8(a) & 255); PrintStr("\n"c);
  return 0;
}
EOF

if uebersetze "$TMP/dup.lyx" "$TMP/dup"; then
  ok "#3005: std.hash und std.crypto.sha256 lassen sich gemeinsam importieren"
  AUS="$("$TMP/dup" 2>&1)"
  # 0xba = 186: der Wert belegt, dass die weitergereichte Fassung wirklich
  # SHA-256 rechnet und nicht nur uebersetzt.
  if printf '%s\n' "$AUS" | grep -q '^gleich 1$' && printf '%s\n' "$AUS" | grep -q '^erstes 186$'; then
    ok "#3005: HashSHA256Bytes rechnet dasselbe wie SHA256 und trifft den Testvektor"
  else
    nok "#3005: $(printf '%s\n' "$AUS" | tr '\n' ' ')"
  fi
fi

# ───────────────────────────── #2988 + #2989: Passwort-Hashes
cat > "$TMP/h.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;
import std.string;
fn main(): int64 {
  var h1: pchar := HashPBKDF2Hex("geheim"c, "salz1234"c, 1000);
  var h2: pchar := HashPBKDF2Hex("anders"c, "salz1234"c, 1000);
  PrintStr("h1 "c); PrintStr(h1); PrintStr("\n"c);
  PrintStr("h2 "c); PrintStr(h2); PrintStr("\n"c);
  PrintStr("h1danach "c); PrintStr(h1); PrintStr("\n"c);
  PrintStr("len "c); PrintInt(StrLen(h1)); PrintStr("\n"c);
  PrintStr("zeigergleich "c); PrintInt((h1 as int64) == (h2 as int64)); PrintStr("\n"c);
  HashHexFree(h1); HashHexFree(h2);

  // Into-Form: derselbe Wert ohne Besitzuebergabe
  var buf: int64 := alloc(HASH_HEX64_BUF);
  HashPBKDF2HexInto("geheim"c, "salz1234"c, 1000, buf as pchar);
  PrintStr("into "c); PrintStr(buf as pchar); PrintStr("\n"c);

  // Volle Rohausgabe
  var roh: int64 := alloc(32);
  HashPBKDF2Bytes("geheim"c, "salz1234"c, 1000, roh);
  PrintStr("rohbyte0 "c); PrintInt(peek8(roh) & 255); PrintStr("\n"c);
  PrintStr("rohbyte31 "c); PrintInt(peek8(roh + 31) & 255); PrintStr("\n"c);

  var a1: pchar := HashArgon2Hex("geheim"c, "salz1234"c);
  var a2: pchar := HashArgon2Hex("anders"c, "salz1234"c);
  PrintStr("alen "c); PrintInt(StrLen(a1)); PrintStr("\n"c);
  PrintStr("aunterschiedlich "c);
  PrintInt(StrCmp(a1, a2) != 0); PrintStr("\n"c);
  PrintStr("awiederholbar "c);
  var a3: pchar := HashArgon2Hex("geheim"c, "salz1234"c);
  PrintInt(StrCmp(a1, a3) == 0); PrintStr("\n"c);
  HashHexFree(a1); HashHexFree(a2); HashHexFree(a3);

  var f: pchar := HashArgon2Formatted("geheim"c, "x"c);
  PrintStr("fnull "c); PrintInt((f as int64) == 0); PrintStr("\n"c);
  // Praefix von Hand vergleichen: eine StrStartsWith-Funktion gibt es in
  // std.string nicht, und ein falsches Praefix waere sonst nicht gesehen.
  var soll: pchar := "$argon2id$v=19$"c;
  var p: int64 := 1;
  var j: int64 := 0;
  while (j < 15) {
    if (peek8(f as int64 + j) != peek8(soll as int64 + j)) { p := 0; }
    j += 1;
  }
  PrintStr("fpraefix "c); PrintInt(p); PrintStr("\n"c);
  PrintStr("verifyok "c); PrintInt(Argon2VerifyFormatted(f, "geheim"c)); PrintStr("\n"c);
  PrintStr("verifyfalsch "c); PrintInt(Argon2VerifyFormatted(f, "andres"c)); PrintStr("\n"c);
  PrintStr("verifynull "c); PrintInt(Argon2VerifyFormatted(0 as pchar, "geheim"c)); PrintStr("\n"c);
  return 0;
}
EOF

if uebersetze "$TMP/h.lyx" "$TMP/h"; then
  AUS="$("$TMP/h" 2>&1)"
  w() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }

  # Sollwerte unabhaengig: Pythons hashlib rechnet dasselbe PBKDF2.
  SOLL1="$(python3 -c "import hashlib;print(hashlib.pbkdf2_hmac('sha256',b'geheim',b'salz1234',1000,32).hex().upper())" 2>/dev/null)"
  SOLL2="$(python3 -c "import hashlib;print(hashlib.pbkdf2_hmac('sha256',b'anders',b'salz1234',1000,32).hex().upper())" 2>/dev/null)"

  if [ -n "$SOLL1" ]; then
    if [ "$(w h1)" = "$SOLL1" ] && [ "$(w h2)" = "$SOLL2" ]; then
      ok "#2989: HashPBKDF2Hex trifft hashlib.pbkdf2_hmac bitgenau ueber alle 32 Byte"
    else
      nok "#2989: h1=$(w h1) soll=$SOLL1 / h2=$(w h2) soll=$SOLL2"
    fi
  else
    echo "SKIP #2989: python3/hashlib nicht verfuegbar"
  fi

  if [ "$(w len)" = "64" ]; then
    ok "#2989: 64 Hexzeichen statt 16 -- die vollen 32 Byte, nicht 8 davon"
  else
    nok "#2989: len=$(w len) -- erwartet 64"
  fi

  # Der Kern von #2988: der erste Hash muss den zweiten Aufruf ueberleben.
  if [ "$(w h1danach)" = "$(w h1)" ] && [ "$(w h1)" != "$(w h2)" ]; then
    ok "#2988: der erste Hash ueberlebt den zweiten Aufruf, und beide sind verschieden"
  else
    nok "#2988: h1=$(w h1) h1danach=$(w h1danach) h2=$(w h2)"
  fi
  if [ "$(w zeigergleich)" = "0" ]; then
    ok "#2988: zwei Aufrufe liefern verschiedene Puffer (vorher derselbe Zeiger)"
  else
    nok "#2988: beide Aufrufe geben denselben Zeiger zurueck"
  fi
  if [ "$(w into)" = "$(w h1)" ]; then
    ok "#2988: HashPBKDF2HexInto liefert denselben Wert ohne Besitzuebergabe"
  else
    nok "#2988: into=$(w into) h1=$(w h1)"
  fi
  # Rohform: erstes und letztes Byte gegen hashlib, damit nicht nur die Hexform
  # geprueft ist.
  if [ -n "$SOLL1" ]; then
    B0=$((16#${SOLL1:0:2})); B31=$((16#${SOLL1:62:2}))
    if [ "$(w rohbyte0)" = "$B0" ] && [ "$(w rohbyte31)" = "$B31" ]; then
      ok "#2989: HashPBKDF2Bytes fuellt alle 32 Byte (erstes und letztes geprueft)"
    else
      nok "#2989: rohbyte0=$(w rohbyte0) soll=$B0, rohbyte31=$(w rohbyte31) soll=$B31"
    fi
  fi

  if [ "$(w alen)" = "64" ] && [ "$(w aunterschiedlich)" = "1" ] && [ "$(w awiederholbar)" = "1" ]; then
    ok "#2989: HashArgon2Hex liefert 64 Zeichen, passwortabhaengig und wiederholbar"
  else
    nok "#2989: alen=$(w alen) unterschiedlich=$(w aunterschiedlich) wiederholbar=$(w awiederholbar)"
  fi
  if [ "$(w fnull)" = "0" ] && [ "$(w fpraefix)" = "1" ]; then
    ok "#2988: HashArgon2Formatted liefert echtes \$argon2id\$v=19\$... (vorher ein Stub)"
  else
    nok "#2988: fnull=$(w fnull) fpraefix=$(w fpraefix) -- erwartet 0 und 1"
  fi
  # Beide Seiten: eine Pruefung, die immer zustimmt, waere so wertlos wie die
  # alte, die nie zustimmte.
  if [ "$(w verifyok)" = "1" ] && [ "$(w verifyfalsch)" = "0" ] && [ "$(w verifynull)" = "0" ]; then
    ok "#2988: Argon2VerifyFormatted sagt zum richtigen Passwort ja, zum falschen nein"
  else
    nok "#2988: ok=$(w verifyok) falsch=$(w verifyfalsch) null=$(w verifynull) -- erwartet 1, 0, 0"
  fi
fi

# ───────────────────────────── #2987: PKCS#7-Fuellung, beide CBC-Formen
cat > "$TMP/a.lyx" <<'EOF'
unit main;
import std.io;
import std.alloc;
import std.crypto.aes;
fn fuelle(p: int64, n: int64, start: int64): void {
  var i: int64 := 0;
  while (i < n) { poke8(p + i, start + (i % 26)); i += 1; }
  poke8(p + n, 0);
}
fn probe(bits: int64, klartextLen: int64): void {
  var k: int64 := alloc(33); fuelle(k, 32, 65);
  var iv: int64 := alloc(17); fuelle(iv, 16, 48);
  var plain: int64 := alloc(klartextLen + 1); fuelle(plain, klartextLen, 97);
  var c: int64 := alloc(128);
  var o: int64 := alloc(128);
  var clen: int64 := 0;
  if (bits == 128) { clen := AES128CBCEncrypt(k as pchar, iv as pchar, plain as pchar, klartextLen, c as pchar); }
  else             { clen := AES256CBCEncrypt(k as pchar, iv as pchar, plain as pchar, klartextLen, c as pchar); }
  var gut: int64 := 0;
  if (bits == 128) { gut := AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen, o as pchar); }
  else             { gut := AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen, o as pchar); }
  // Klartext muss beim gueltigen Lauf wirklich stimmen, nicht nur die Laenge
  var inhalt: int64 := 1;
  var i: int64 := 0;
  while (i < klartextLen) {
    if (peek8(o + i) != peek8(plain + i)) { inhalt := 0; }
    i += 1;
  }
  poke8(c + clen - 1, (peek8(c + clen - 1) + 1) & 255);
  var kaputt: int64 := 0;
  if (bits == 128) { kaputt := AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen, o as pchar); }
  else             { kaputt := AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen, o as pchar); }
  var kurz: int64 := 0;
  if (bits == 128) { kurz := AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen - 1, o as pchar); }
  else             { kurz := AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, clen - 1, o as pchar); }
  PrintStr("aes"c); PrintInt(bits); PrintStr("_"c); PrintInt(klartextLen);
  PrintStr(" gut="c); PrintInt(gut);
  PrintStr(" inhalt="c); PrintInt(inhalt);
  PrintStr(" kaputt="c); PrintInt(kaputt);
  PrintStr(" kurz="c); PrintInt(kurz);
  PrintStr("\n"c);
}
fn main(): int64 {
  probe(128, 17);
  probe(256, 17);
  probe(256, 16);   // voller Fuellblock: 16 Byte Fuellung
  probe(256, 1);
  return 0;
}
EOF

if uebersetze "$TMP/a.lyx" "$TMP/a"; then
  AUS="$("$TMP/a" 2>&1)"
  feld() { printf '%s\n' "$AUS" | awk -v z="$1" -v k="$2" '$1==z {for(i=2;i<=NF;i++){split($i,a,"=");if(a[1]==k)print a[2]}}'; }

  FEHL=""
  for Z in aes128_17 aes256_17 aes256_16 aes256_1; do
    SOLL="${Z##*_}"
    [ "$(feld $Z gut)" = "$SOLL" ] || FEHL="$FEHL $Z:gut=$(feld $Z gut)/soll=$SOLL"
    [ "$(feld $Z inhalt)" = "1" ] || FEHL="$FEHL $Z:inhalt=$(feld $Z inhalt)"
  done
  if [ -z "$FEHL" ]; then
    ok "#2987: gueltige Geheimtexte liefern die richtige Laenge UND den richtigen Klartext"
  else
    nok "#2987: gueltiger Fall gestoert:$FEHL"
  fi

  FEHL=""
  for Z in aes128_17 aes256_17 aes256_16 aes256_1; do
    [ "$(feld $Z kaputt)" = "-2" ] || FEHL="$FEHL $Z=$(feld $Z kaputt)"
  done
  if [ -z "$FEHL" ]; then
    ok "#2987: gekipptes letztes Byte meldet AES_ERR_PADDING (-2) statt voller Blocklaenge"
  else
    nok "#2987: diese Faelle melden die Fuellung nicht:$FEHL -- vorher kam die volle Laenge"
  fi

  FEHL=""
  for Z in aes128_17 aes256_17 aes256_16 aes256_1; do
    [ "$(feld $Z kurz)" = "-1" ] || FEHL="$FEHL $Z=$(feld $Z kurz)"
  done
  if [ -z "$FEHL" ]; then
    ok "#2987: Laengenfehler bleibt von der Fuellung unterscheidbar (-1 gegen -2)"
  else
    nok "#2987: Laengenfehler:$FEHL -- erwartet je -1"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
