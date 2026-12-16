#!/usr/bin/env bash
# tests/hash_verfahren_3326_3327_test.sh -- #3326, #3327, #3345 (SHAKE-Teil):
# std.hash darf keine Verfahren unter echten Namen tragen, die etwas anderes
# rechnen, keine Vergleiche, die leere oder kurze Erwartungswerte annehmen, und
# keine Parameter still ignorieren.
#
# #3327  HashMD5String/StringHex waren Eigenbau (Bytes * 31/37/41); echtes MD5
#        steht bei MD5Init/Update/Final. MD5Verify und VerifyHash verglichen
#        nur das Praefix des Erwartungswerts: "" war gleich. VerifyHash 2 und 3
#        riefen beide BLAKE3. HashScrypt und HashArgon2d/i/id waren Eigenbau.
# #3326  BCryptVerify war `return false`, HashBCryptHex/Formatted `return ""`,
#        HashBCryptWithSalt ignorierte das Salz, GenerateSalt fiel bei
#        RNG-Ausfall auf ein festes Salz zurueck.
# #3345  HashSHAKE128/256 ignorierten output_bits und gaben immer 8 Byte.
#
# Referenzwerte: RFC 1321 (MD5), FIPS 180-4 (SHA-256), NIST-SHAKE (ueber python
# hashlib gegengeprueft), der OpenWall-bcrypt-Testvektor "U*U" (libcrypt),
# Argon2id gegen libargon2 (PHC-Referenz) mit den festen libsodium-Parametern.
# Das bcrypt-Salz-Beispiel rechnet python (libcrypt) mit einer eigenen,
# unabhaengigen bcrypt-Base64-Kodierung nach.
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

# Erwartung: die Zeile "name=wert" steht in der Ausgabe.
erwartet() {
  if printf '%s\n' "$AUS" | grep -qxF "$1=$2"; then
    ok "$1 = $2"
  else
    nok "$1: erwartet $2, Ausgabe: $(printf '%s\n' "$AUS" | grep -m1 -F "$1=")"
  fi
}

# ───────────────────────────── Vektoren und Gegenproben
cat > "$TMP/vek.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;

fn b2i(x: bool): int64 { if (x) { return 1; } return 0; }
fn hexd(x: int64): int64 { if (x < 10) { return 48 + x; } return 87 + x; }
fn hexOf(buf: int64, n: int64): pchar {
  var h: int64 := alloc(2 * n + 1);
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(buf + i) & 255;
    poke8(h + 2 * i, hexd((b >> 4) & 15));
    poke8(h + 2 * i + 1, hexd(b & 15));
    i += 1;
  }
  poke8(h + 2 * n, 0);
  return h as pchar;
}
fn zeile(name: pchar, wert: int64): void {
  PrintStr(name); PrintStr("="c); PrintInt(wert); PrintStr("\n"c);
}

fn main(): int64 {
  // ---- MD5 (RFC 1321) -------------------------------------------------
  PrintStr("md5_abc="c); PrintStr(HashMD5StringHex("abc"c)); PrintStr("\n"c);
  PrintStr("md5_leer="c); PrintStr(HashMD5StringHex(""c)); PrintStr("\n"c);
  PrintStr("md5_fox="c); PrintStr(HashMD5StringHex("The quick brown fox jumps over the lazy dog"c)); PrintStr("\n"c);
  zeile("md5_int64_abc"c, HashMD5String("abc"c));
  zeile("md5_verify_richtig"c, b2i(MD5Verify("abc"c, "900150983cd24fb0d6963f7d28e17f72"c)));
  zeile("md5_verify_gross"c, b2i(MD5Verify("abc"c, "900150983CD24FB0D6963F7D28E17F72"c)));
  zeile("md5_verify_falsch"c, b2i(MD5Verify("abd"c, "900150983cd24fb0d6963f7d28e17f72"c)));
  zeile("md5_verify_leer"c, b2i(MD5Verify("abc"c, ""c)));
  zeile("md5_verify_praefix"c, b2i(MD5Verify("abc"c, "9001"c)));
  zeile("md5_verify_laenger"c, b2i(MD5Verify("abc"c, "900150983cd24fb0d6963f7d28e17f720"c)));
  zeile("md5_bytes_3"c, b2i(HashMD5Bytes("abcdef"c, 3) == HashMD5String("abc"c)));
  zeile("md5_bytes_2_anders"c, b2i(HashMD5Bytes("abcdef"c, 2) != HashMD5String("abc"c)));

  // ---- VerifyHash: drei verschiedene Algorithmen ----------------------
  zeile("vh1_richtig"c, b2i(VerifyHash("abc"c, 1, "900150983cd24fb0d6963f7d28e17f72"c)));
  zeile("vh1_leer"c, b2i(VerifyHash("abc"c, 1, ""c)));
  zeile("vh3_sha256_richtig"c, b2i(VerifyHash("abc"c, 3, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"c)));
  zeile("vh3_mit_blake3_hex"c, b2i(VerifyHash("abc"c, 3, HashBLAKE3Hex("abc"c))));
  zeile("vh2_blake3_richtig"c, b2i(VerifyHash("abc"c, 2, HashBLAKE3Hex("abc"c))));
  zeile("vh3_leer"c, b2i(VerifyHash("abc"c, 3, ""c)));
  zeile("vh3_kurz"c, b2i(VerifyHash("abc"c, 3, "ba7816bf"c)));
  zeile("vh_unbekannt"c, b2i(VerifyHash("abc"c, 9, "x"c)));
  // Fremde Daten gegen den Hash von "abc": muss abgelehnt werden. Der Erwartungs-
  // wert ist ein Zeiger auf das gemeinsame Literal, das die Hex-Funktion neu
  // beschreibt -- nur die Kopie vor der Rechnung macht den Vergleich ehrlich.
  zeile("vh2_fremde_daten"c, b2i(VerifyHash("abd"c, 2, HashBLAKE3Hex("abc"c))));
  zeile("vh4_fremde_daten"c, b2i(VerifyHash("abd"c, 4, HashCity64Hex("abc"c))));
  zeile("vh5_fremde_daten"c, b2i(VerifyHash("abd"c, 5, HashFarm64Hex("abc"c))));
  // Feste Werte statt Selbstvergleich. BLAKE3("abc") steht in der BLAKE3-Literatur.
  zeile("vh2_fest_richtig"c, b2i(VerifyHash("abc"c, 2, "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"c)));
  zeile("vh2_fest_falsch"c, b2i(VerifyHash("abc"c, 2, "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d84"c)));
  // 4 und 5 (City64/Farm64) waren abgewiesen, solange beide Verfahren fuer
  // verschiedene Eingaben dieselbe Zahl lieferten (#3362 behoben); ihre
  // Referenzvektoren stehen in tests/hash_city_farm_3362_test.sh.
  zeile("vh4_richtig"c, b2i(VerifyHash("abc"c, 4, "24a5b3a074e7f369"c)));
  zeile("vh5_richtig"c, b2i(VerifyHash("abc"c, 5, "24a5b3a074e7f369"c)));

  // ---- SHAKE (NIST): Ausgabelaenge und Ausgabebits --------------------
  var b: int64 := alloc(200);
  PrintStr("shake128_leer_32="c); HashSHAKE128Bytes(""c, b, 32); PrintStr(hexOf(b, 32)); PrintStr("\n"c);
  PrintStr("shake128_abc_32="c); HashSHAKE128Bytes("abc"c, b, 32); PrintStr(hexOf(b, 32)); PrintStr("\n"c);
  PrintStr("shake256_leer_32="c); HashSHAKE256Bytes(""c, b, 32); PrintStr(hexOf(b, 32)); PrintStr("\n"c);
  PrintStr("shake128_leer_200="c); HashSHAKE128Bytes(""c, b, 200); PrintStr(hexOf(b, 200)); PrintStr("\n"c);
  var langer: int64 := alloc(301);
  var li: int64 := 0;
  while (li < 300) { poke8(langer + li, 97); li += 1; }
  poke8(langer + 300, 0);
  PrintStr("shake128_a300_32="c); HashSHAKE128Bytes(langer as pchar, b, 32); PrintStr(hexOf(b, 32)); PrintStr("\n"c);
  zeile("shake_bytes_0"c, b2i(HashSHAKE128Bytes(""c, b, 0)));
  zeile("shake128_bits_8"c, HashSHAKE128(""c, 8));
  zeile("shake128_bits_16"c, HashSHAKE128(""c, 16));
  zeile("shake128_bits_64_abc"c, HashSHAKE128("abc"c, 64));
  zeile("shake128_bits_256"c, HashSHAKE128(""c, 256));
  zeile("shake128_bits_12"c, HashSHAKE128(""c, 12));
  zeile("shake256_bits_8"c, HashSHAKE256(""c, 8));

  // ---- bcrypt: crypt()-Varianten --------------------------------------
  var vek: pchar := "$2a$05$CCCCCCCCCCCCCCCCCCCCC.E5YPO9kmyuRGyh0XouQYb4YMJKvyOeW"c;
  zeile("bc_vektor_richtig"c, b2i(BCryptVerifyStr("U*U"c, vek)));
  zeile("bc_vektor_falsch"c, b2i(BCryptVerifyStr("U*V"c, vek)));
  zeile("bc_vektor_leer"c, b2i(BCryptVerifyStr("U*U"c, ""c)));
  zeile("bc_vektor_null"c, b2i(BCryptVerifyStr("U*U"c, 0 as pchar)));
  var f: pchar := HashBCryptFormatted("pw"c, 5);
  zeile("bc_fmt_laenge60"c, b2i(StrLen(f) == 60));
  zeile("bc_fmt_praefix"c, b2i(f[0] == 36 && f[1] == 50 && f[2] == 98 && f[3] == 36 && f[4] == 48 && f[5] == 53 && f[6] == 36));
  zeile("bc_fmt_verify_richtig"c, b2i(BCryptVerify("pw"c, f)));
  zeile("bc_fmt_verify_falsch"c, b2i(BCryptVerify("px"c, f)));
  zeile("bc_fmt_verify_leer"c, b2i(BCryptVerify("pw"c, ""c)));
  zeile("bc_fmt_cost3_null"c, b2i((HashBCryptFormatted("pw"c, 3) as int64) == 0));
  zeile("bc_fmt_cost32_null"c, b2i((HashBCryptFormatted("pw"c, 32) as int64) == 0));
  zeile("bc_salt_ref"c, HashBCryptWithSalt("pw"c, "0123456789abcdef"c, 5));
  zeile("bc_salt_gleich"c, b2i(HashBCryptWithSalt("pw"c, "0123456789abcdef"c, 5) == HashBCryptWithSalt("pw"c, "0123456789abcdef"c, 5)));
  zeile("bc_salt_anders"c, b2i(HashBCryptWithSalt("pw"c, "0123456789abcdef"c, 5) != HashBCryptWithSalt("pw"c, "ZYXWVUTSRQPONMLK"c, 5)));
  zeile("bc_salt_kurz_0"c, HashBCryptWithSalt("pw"c, "0123456789"c, 5));

  // ---- Argon2id (libsodium): Hin- und Rueckweg ------------------------
  var af: pchar := HashArgon2Formatted("geheim"c, "x"c);
  // Referenz: libargon2 (PHC-Referenzimplementierung), Argon2id t=2, m=64 MiB,
  // p=1, v=0x13 -- dieselben festen Parameter, die libsodium fuer die
  // interaktive Stufe setzt. Ausgabe in Grossbuchstaben (gespeicherte Form).
  PrintStr("argon_hex_geheim="c); PrintStr(HashArgon2Hex("geheim"c, "salz1234abcdefgh"c)); PrintStr("\n"c);
  PrintStr("argon_hex_pw="c); PrintStr(HashArgon2Hex("pw"c, "salz1234abcdefgh"c)); PrintStr("\n"c);
  zeile("argon_int_geheim"c, HashArgon2("geheim"c, "salz1234abcdefgh"c));
  zeile("argon_fmt_richtig"c, b2i(Argon2VerifyFormatted(af, "geheim"c)));
  zeile("argon_fmt_falsch"c, b2i(Argon2VerifyFormatted(af, "anders"c)));
  zeile("argon_int_nicht0"c, b2i(HashArgon2("pw"c, "salz1234"c) != 0));
  zeile("argon_int_gleich"c, b2i(HashArgon2("pw"c, "salz1234"c) == HashArgon2("pw"c, "salz1234"c)));
  zeile("argon_int_pw_anders"c, b2i(HashArgon2("pw"c, "salz1234"c) != HashArgon2("pw2"c, "salz1234"c)));

  // ---- GenerateSalt ---------------------------------------------------
  var s1: int64 := GenerateSalt(8);
  var s2: int64 := GenerateSalt(8);
  zeile("salz8_nicht0"c, b2i(s1 != 0));
  zeile("salz8_verschieden"c, b2i(s1 != s2));
  zeile("salz0_null"c, b2i(GenerateSalt(0) == 0));
  zeile("salz9_null"c, b2i(GenerateSalt(9) == 0));
  zeile("salz4_obere_null"c, b2i((GenerateSalt(4) >> 32) == 0));
  return 0;
}
EOF

# RNG-Ausfall: ein Deskriptor (/dev/null) wird vorab belegt; mit `ulimit -n 4`
# (Lader braucht fd 3 nur kurz beim Laden) scheitert dann das Oeffnen von
# /dev/urandom mit EMFILE. Ohne Grenze derselbe Aufruf: Gegenprobe.
cat > "$TMP/rng.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;
fn b2i(x: bool): int64 { if (x) { return 1; } return 0; }
fn main(): int64 {
  var keep: int64 := open("/dev/null"c, 0, 0);
  PrintStr("rng_fd="c); PrintInt(keep); PrintStr("\n"c);
  PrintStr("rng_salz8="c); PrintInt(GenerateSalt(8)); PrintStr("\n"c);
  PrintStr("rng_bcrypt_null="c); PrintInt(b2i((HashBCryptFormatted("pw"c, 5) as int64) == 0)); PrintStr("\n"c);
  return 0;
}
EOF

# Entfernte Namen: der Aufruf muss beim Uebersetzen laut scheitern.
printf 'unit main;\nimport std.hash;\nfn main(): int64 {\n  var x: int64 := HashScrypt("p"c, "s"c, 16384, 8, 1);\n  return 0;\n}\n' > "$TMP/weg_HashScrypt.lyx"
printf 'unit main;\nimport std.hash;\nfn main(): int64 {\n  var x: int64 := HashArgon2d("p"c, "s"c, 1024, 1, 1, 32);\n  return 0;\n}\n' > "$TMP/weg_HashArgon2d.lyx"
printf 'unit main;\nimport std.hash;\nfn main(): int64 {\n  var x: pchar := HashBCryptHex("p"c, 5);\n  return 0;\n}\n' > "$TMP/weg_HashBCryptHex.lyx"

if uebersetze "$TMP/vek.lyx" "$TMP/vek"; then
  AUS="$(ulimit -v 4000000; "$TMP/vek" 2>&1)"
  ok "Programm laeuft (Vektor- und Gegenproben)"
  erwartet md5_abc 900150983cd24fb0d6963f7d28e17f72
  erwartet md5_leer d41d8cd98f00b204e9800998ecf8427e
  erwartet md5_fox 9e107d9d372bb6826bd81d3542a419d6
  erwartet md5_verify_richtig 1
  erwartet md5_verify_gross 1
  erwartet md5_verify_falsch 0
  erwartet md5_verify_leer 0
  erwartet md5_verify_praefix 0
  erwartet md5_verify_laenger 0
  erwartet md5_bytes_3 1
  erwartet md5_bytes_2_anders 1
  erwartet vh1_richtig 1
  erwartet vh1_leer 0
  erwartet vh3_sha256_richtig 1
  erwartet vh3_mit_blake3_hex 0
  erwartet vh2_blake3_richtig 1
  erwartet vh3_leer 0
  erwartet vh3_kurz 0
  erwartet vh_unbekannt 0
  erwartet vh2_fremde_daten 0
  erwartet vh4_fremde_daten 0
  erwartet vh5_fremde_daten 0
  erwartet vh2_fest_richtig 1
  erwartet vh2_fest_falsch 0
  erwartet vh4_richtig 1
  erwartet vh5_richtig 1
  erwartet md5_int64_abc -5742139842178842224
  erwartet argon_int_geheim 5832230381521800815
  erwartet shake128_leer_32 7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26
  erwartet shake128_abc_32 5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
  erwartet shake256_leer_32 46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762f
  erwartet shake128_leer_200 7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef263cb1eea988004b93103cfb0aeefd2a686e01fa4a58e8a3639ca8a1e3f9ae57e235b8cc873c23dc62b8d260169afa2f75ab916a58d974918835d25e6a435085b2badfd6dfaac359a5efbb7bcc4b59d538df9a04302e10c8bc1cbf1a0b3a5120ea17cda7cfad765f5623474d368ccca8af0007cd9f5e4c849f167a580b14aabdefaee7eef47cb0fca9767be1fda69419dfb927e9df07348b196691abaeb580b32def58538b8d23f877
  erwartet shake128_a300_32 d5fb6e239091e17b8638f2167bc6eea2e7aead9037d705a067bcbc755f66b9d4
  erwartet shake_bytes_0 0
  erwartet shake128_bits_8 127
  erwartet shake128_bits_16 40063
  erwartet shake128_bits_64_abc 6683087688788705624
  erwartet shake128_bits_256 0
  erwartet shake128_bits_12 0
  erwartet shake256_bits_8 70
  erwartet bc_vektor_richtig 1
  erwartet bc_vektor_falsch 0
  erwartet bc_vektor_leer 0
  erwartet bc_vektor_null 0
  erwartet bc_fmt_laenge60 1
  erwartet bc_fmt_praefix 1
  erwartet bc_fmt_verify_richtig 1
  erwartet bc_fmt_verify_falsch 0
  erwartet bc_fmt_verify_leer 0
  erwartet bc_fmt_cost3_null 1
  erwartet bc_fmt_cost32_null 1
  erwartet bc_salt_ref 5414511132891296292
  erwartet bc_salt_gleich 1
  erwartet bc_salt_anders 1
  erwartet bc_salt_kurz_0 0
  erwartet argon_hex_geheim 6F0ED9AAA13EF050CFA7E91F8E171FE050BE18F3D9827518867872ACD883BD02
  erwartet argon_hex_pw D443E22AA9FA969A73A13C9BCC8C2D935A20B2E9ACC26A20BD5A98CFAB82937D
  erwartet argon_fmt_richtig 1
  erwartet argon_fmt_falsch 0
  erwartet argon_int_nicht0 1
  erwartet argon_int_gleich 1
  erwartet argon_int_pw_anders 1
  erwartet salz8_nicht0 1
  erwartet salz8_verschieden 1
  erwartet salz0_null 1
  erwartet salz9_null 1
  erwartet salz4_obere_null 1
fi

if uebersetze "$TMP/rng.lyx" "$TMP/rng"; then
  # Ausgabe in eine Datei: die Pipe einer Befehlssubstitution braucht selbst einen fd.
  (ulimit -v 4000000; ulimit -n 4; "$TMP/rng") > "$TMP/rng.out" 2>&1
  AUS="$(cat "$TMP/rng.out")"
  erwartet rng_fd 3
  erwartet rng_salz8 0
  erwartet rng_bcrypt_null 1
  # Gegenprobe ohne Grenze: derselbe Code liefert ein echtes Salz.
  AUS="$(ulimit -v 4000000; "$TMP/rng" 2>&1)"
  erwartet rng_fd 3
  if printf '%s\n' "$AUS" | grep -qE '^rng_salz8=-?[0-9]+$' && [ "$(printf '%s\n' "$AUS" | sed -n 's/^rng_salz8=//p')" != "0" ]; then
    ok "rng_salz8 ohne Grenze ungleich 0 (Gegenprobe)"
  else
    nok "rng_salz8 ohne Grenze: Ausgabe $(printf '%s\n' "$AUS" | grep -m1 -F rng_salz8=)"
  fi
  erwartet rng_bcrypt_null 0
fi

for n in HashScrypt HashArgon2d HashBCryptHex; do
  if "$LYXC" --std-path=. "$TMP/weg_$n.lyx" -o "$TMP/weg_$n" > "$TMP/weg_$n.log" 2>&1; then
    nok "$n ist entfernt, Aufruf uebersetzt trotzdem"
  elif grep -q "undefined function '$n'" "$TMP/weg_$n.log"; then
    ok "$n ist entfernt: Aufruf scheitert laut beim Uebersetzen"
  else
    nok "$n: Uebersetzung scheitert, aber nicht an der Entfernung -- $(grep -m1 -i error "$TMP/weg_$n.log")"
  fi
done

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
