#!/usr/bin/env bash
# tests/hash_argon2_3363_test.sh -- #3363: Argon2d/Argon2i/Argon2id nach RFC 9106
# mit frei waehlbaren Parametern (HashArgon2Raw/HashArgon2Str), BLAKE2b darunter.
#
# Referenz:
#  * RFC 9106 Abschnitt 5: t=3, m=32 KiB, p=4, Tag 32 Byte, Passwort 32 x 0x01,
#    Salz 16 x 0x02, Geheimnis 8 x 0x03, zugeordnete Daten 12 x 0x04 -- je ein
#    Vektor fuer Argon2d, Argon2i, Argon2id (der Weg mit Geheimnis/AD).
#  * libargon2 (PHC-Referenz, ueber python ctypes) fuer 21 Parameterfaelle:
#    alle drei Varianten, t 1..3, m 8..2048 KiB (m nicht durch 4p teilbar), p 1..4,
#    Tag 4..1100 Byte (H' ueber 64 Byte und ueber 1024), Salz bis 200 Byte
#    (H0 ueber mehrere BLAKE2b-Bloecke), Passwort leer. Passwort Byte i =
#    (5i+1) & 255, Salz Byte i = (3i+7) & 255.
#  * libsodium crypto_pwhash (Argon2id, t=2, m=64 MiB): derselbe Tag wie
#    HashArgon2idBytes -- ein unabhaengiger Zweiter fuer die grosse Groesse.
# Beide Seiten: ungueltige Parameter werden abgewiesen, der Ausgabepuffer
# bleibt unberuehrt; andere Eingaben ergeben andere Tags.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/a2.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;

fn b2i(x: bool): int64 { if (x) { return 1; } return 0; }
fn hexOut(buf: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(buf + i) & 255;
    var h: int64 := b >> 4; var l: int64 := b & 15;
    if (h < 10) { PrintChar(48 + h); } else { PrintChar(87 + h); }
    if (l < 10) { PrintChar(48 + l); } else { PrintChar(87 + l); }
    i += 1;
  }
}
fn zeile(name: pchar, wert: int64): void {
  PrintStr(name); PrintStr("="c); PrintInt(wert); PrintStr("\n"c);
}
fn fuell(p: int64, n: int64, v: int64): void {
  var i: int64 := 0; while (i < n) { poke8(p + i, v); i += 1; }
}
fn muster(p: int64, n: int64, a: int64, c: int64): void {
  var i: int64 := 0; while (i < n) { poke8(p + i, (a * i + c) & 255); i += 1; }
}

fn fall(v: int64, t: int64, m: int64, p: int64, ol: int64, pl: int64, sl: int64): void {
  var pw: int64 := alloc(pl + 1); muster(pw, pl, 5, 1);
  var sa: int64 := alloc(sl + 1); muster(sa, sl, 3, 7);
  var o: int64 := alloc(ol + 1);
  var ok: bool := HashArgon2Raw(v, pw, pl, sa, sl, 0, 0, 0, 0, t, m, p, o, ol);
  PrintInt(v); PrintStr(" "c); PrintInt(t); PrintStr(" "c); PrintInt(m); PrintStr(" "c);
  PrintInt(p); PrintStr(" "c); PrintInt(ol); PrintStr(" "c); PrintInt(pl); PrintStr(" "c);
  PrintInt(sl); PrintStr(" "c);
  if (ok) { hexOut(o, ol); } else { PrintStr("false"c); }
  PrintStr("\n"c);
}

fn main(): int64 {
  fall(0, 1, 8, 1, 4, 0, 8);
  fall(0, 2, 16, 2, 32, 5, 16);
  fall(0, 3, 64, 4, 65, 32, 24);
  fall(0, 2, 100, 3, 100, 200, 200);
  fall(0, 1, 2048, 1, 32, 17, 16);
  fall(0, 2, 1000, 2, 33, 300, 16);
  fall(0, 1, 64, 2, 1100, 3, 8);
  fall(1, 1, 8, 1, 4, 0, 8);
  fall(1, 2, 16, 2, 32, 5, 16);
  fall(1, 3, 64, 4, 65, 32, 24);
  fall(1, 2, 100, 3, 100, 200, 200);
  fall(1, 1, 2048, 1, 32, 17, 16);
  fall(1, 2, 1000, 2, 33, 300, 16);
  fall(1, 1, 64, 2, 1100, 3, 8);
  fall(2, 1, 8, 1, 4, 0, 8);
  fall(2, 2, 16, 2, 32, 5, 16);
  fall(2, 3, 64, 4, 65, 32, 24);
  fall(2, 2, 100, 3, 100, 200, 200);
  fall(2, 1, 2048, 1, 32, 17, 16);
  fall(2, 2, 1000, 2, 33, 300, 16);
  fall(2, 1, 64, 2, 1100, 3, 8);
  // RFC 9106 Abschnitt 5
  var pw: int64 := alloc(32); fuell(pw, 32, 1);
  var sa: int64 := alloc(16); fuell(sa, 16, 2);
  var se: int64 := alloc(8);  fuell(se, 8, 3);
  var ad: int64 := alloc(12); fuell(ad, 12, 4);
  var o: int64 := alloc(32);
  var v: int64 := 0;
  while (v < 3) {
    HashArgon2Raw(v, pw, 32, sa, 16, se, 8, ad, 12, 3, 32, 4, o, 32);
    PrintStr("rfc"c); PrintInt(v); PrintStr("="c); hexOut(o, 32); PrintStr("\n"c);
    v += 1;
  }
  // Geheimnis und AD gehen ein: ohne sie, mit anderem Geheimnis, mit anderen AD.
  var o2: int64 := alloc(32);
  HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, ad, 12, 3, 32, 4, o2, 32);
  zeile("ohne_geheimnis_anders"c, b2i(!ConstantTimeCompareBytes(o2, o, 32)));
  HashArgon2Raw(2, pw, 32, sa, 16, se, 8, 0, 0, 3, 32, 4, o2, 32);
  zeile("ohne_ad_anders"c, b2i(!ConstantTimeCompareBytes(o2, o, 32)));
  poke8(se, 4);
  HashArgon2Raw(2, pw, 32, sa, 16, se, 8, ad, 12, 3, 32, 4, o2, 32);
  zeile("geheimnis_anders"c, b2i(!ConstantTimeCompareBytes(o2, o, 32)));
  // Dasselbe nochmal: gleiche Eingabe, gleicher Tag.
  poke8(se, 3);
  HashArgon2Raw(2, pw, 32, sa, 16, se, 8, ad, 12, 3, 32, 4, o2, 32);
  zeile("wiederholt_gleich"c, b2i(ConstantTimeCompareBytes(o2, o, 32)));

  // Abweisung: false, Puffer unberuehrt.
  fuell(o, 32, 170);
  zeile("variante3"c, b2i(HashArgon2Raw(3, pw, 32, sa, 16, 0, 0, 0, 0, 3, 32, 4, o, 32)));
  zeile("variante_minus"c, b2i(HashArgon2Raw(0 - 1, pw, 32, sa, 16, 0, 0, 0, 0, 3, 32, 4, o, 32)));
  zeile("salz7"c, b2i(HashArgon2Raw(2, pw, 32, sa, 7, 0, 0, 0, 0, 3, 32, 4, o, 32)));
  zeile("t0"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 0, 32, 4, o, 32)));
  zeile("p0"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 3, 32, 0, o, 32)));
  zeile("m_unter_8p"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 3, 31, 4, o, 32)));
  zeile("tag3"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 3, 32, 4, o, 3)));
  zeile("pw_negativ"c, b2i(HashArgon2Raw(2, pw, 0 - 1, sa, 16, 0, 0, 0, 0, 3, 32, 4, o, 32)));
  zeile("speicher_ueber_1gib"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 1, 2097152, 1, o, 32)));
  zeile("m_riesig"c, b2i(HashArgon2Raw(2, pw, 32, sa, 16, 0, 0, 0, 0, 1, 4611686018427387904, 1, o, 32)));
  var unberuehrt: int64 := 1;
  var k: int64 := 0;
  while (k < 32) { if ((peek8(o + k) & 255) != 170) { unberuehrt := 0; } k += 1; }
  zeile("puffer_unberuehrt"c, unberuehrt);

  // libsodium-Gegenprobe (Argon2id, t=2, m=64 MiB, p=1, Salz 16 Byte)
  var a: int64 := alloc(32); var b: int64 := alloc(32);
  zeile("sodium_ok"c, b2i(HashArgon2idBytes("password"c, "saltsaltsaltsalt"c, a, 32)));
  zeile("raw_ok"c, b2i(HashArgon2Str(2, "password"c, "saltsaltsaltsalt"c, 2, 65536, 1, b, 32)));
  zeile("raw_gleich_sodium"c, b2i(ConstantTimeCompareBytes(a, b, 32)));
  zeile("argon2i_laeuft"c, b2i(HashArgon2Str(1, "password"c, "saltsaltsaltsalt"c, 2, 64, 1, b, 32)));
  return 0;
}
EOF

if "$LYXC" --std-path=. "$TMP/a2.lyx" -o "$TMP/a2" > "$TMP/a2.log" 2>&1; then
  ( ulimit -v 4000000; "$TMP/a2" > "$TMP/a2.out" 2> "$TMP/a2.err" ); rc=$?
  [ "$rc" -eq 0 ] && ok "Programm laeuft unter ulimit -v" || nok "Programm rc=$rc: $(head -c 200 "$TMP/a2.err")"
else
  nok "uebersetzt nicht: $(grep -m1 -i error "$TMP/a2.log")"; : > "$TMP/a2.out"
fi

cat > "$TMP/erwartet.txt" <<'EOF'
0 1 8 1 4 0 8 42fc0cdc
0 2 16 2 32 5 16 e08e647af4f4ebfafed51cba7a38b598a978d22a5703e0f64617ecc67a99864b
0 3 64 4 65 32 24 7898c951c025e67117a39abd75984f3f06261bc420d24ff41d67ce895921e5cd4faeccffdcb5e5da4657c09916509c4e6a124d0f2c146d105efb3e202c7099e561
0 2 100 3 100 200 200 5ca7ab8949c9ee38f390ef81f291edc4cf40ca56ee53110f4e992c70397095325120c7f851487472ed64b24827a4c8c237b89b0771dea8f35edd43c4b9ae5b9a1abb8af649b997e3d7a772217a261c8e30b497288830bb369d27b850387194cdf6d752bd
0 1 2048 1 32 17 16 4ba86b80bb252e79e80a8a712965b587dcdf1a2394524696db2f4079fe625357
0 2 1000 2 33 300 16 9aa8222119e82a8ab04b12abf214e698bbae67c21b589e48cb4dbf4ab99ca358da
0 1 64 2 1100 3 8 d0038305ce4533b2dbfa36093abd96e3c2cfd7b12c9dafdf2d16c78e7fd8c877574bf4b3938a4985ad1ad4449defdb2260cca48a7a010e9abeb87fc10d27f681bb12da8e17bb4714199be4f972cb464834bafa7214ba9cde0df7cc11bfdb0efb1d53b41552826a859b285cb32eca19385e76f0a3d1af688f26229892bf27dfc069fd93b9385ab8edb3c181ff19a3f8746c06eaf5e6aff9c9186cfe40270a0058c0d74d5961bfd4d11fc77d1e6466806c5a454c3426efa36f9a936155c992122c7eff93f51bfa48d67b65027f200d1f41d0d4f4f227b365f040a4e4bea271f8bab07ae57c2a1cf70270d4cc6bb5bbb5b0538a0cbb2a7775626292f9dc1dcb032f83801eade760364f2355e9da601c476c9bf9b210662e0f6b42cef2d3a6bee7b3c3e0d3c8dc254376d1fe6c996882fac73bdce5c3e179debf2380a47369159c208fb8b217362fd9282a712957d9c130e9fe09c4e73ea938b7993a6da848bcc3f27a3d035dbe08672c5379cf81f0c2e457f3df5fc8062edb7faa505084a249c72f904bfe34f20c2032967dd0ef7f4be45a10de6da7d71dbe2bfd74ee57dd614336b2e24c10c0aec5e02133d787de3e10056ddfcf82292c9e81a863cb23c01eacc027c0e1bfd8cc0da2f8aad1b4bf856104d3449f72bf8caee06dc5bc01801df52cbd83061f1c0a4203bb2135def94d224d8b7f8a20eed1d2cc6f360c3dda5932112e425868b632b153a57f732471f6181ae4ebafbe02f6ed48ffba9b8b08a640b9a1d78819ee381dcab2a2aff2fef127179d448ea33f144895da0a02cd279093ef317a21800f75aa20314b9ef5be83423cdb6f6840edaeb486efc07319ae92aebee529b9931ef9d7504cc395c6938eabf43617642db5667865fee514d03c080b2173c3cf5cf1740299a59d3ae496c88da6827116410b0d5e5685db4ebef957728911d1c240154ec147256a7c2e3786e7c5ba741336c04cf63c19ab22f84ff9b33fd512d73f37bacc213e5733dcaedfe2cccdf401d193b13877296f1091e933b4681367eccf129048f008d08669a2c8b7d3099f19039312748691482ee9c8290051b0de924aedce3081850e10d5fe0d20ea595670d47089edc5314e5beb2b1cdcf9645fca66faa04232c39b85538245dac43f64cf995340f347f52920f40af2c38e4337d0d2726a4da8fd658139de32a805e699c13f6c4a4b69517c4d710dd155ca0a12adc711a3897d36b6957bbec6cde25421586cf20c9fcd8c15f78e326bea42bd744f1dd69df2e64e49c42966a2d70699a6e3858bf85977088f5ba9ea4b391a3cf6b3b57ffde85dcf25f549139adc983130a28caeef13c6ac71c17b1e19e8ad9e9ed9e5d98d6f93bef4a60ef81ad04fd8e1c01c20d7c9103b0558fad8a2b07f583d660a73f4d255f719887d68498dba213a4c3994e5d1af9e820f57a537e934b64b908f99fa9c0bcc0122bee1496baab7941eb33e7198d9eb1495f494bec6fe4762f6349c39f7aa454dd9caff8e0317c0259f55cc6afb64c9d07888819919217f45d60344125c3c79a7dbda
1 1 8 1 4 0 8 40f8165e
1 2 16 2 32 5 16 43e0298f6bc6054d54d4d8c203cc55d241f9eb64f207852acfe0ac3ce9e7983c
1 3 64 4 65 32 24 aaaff754217721d83660fea8ec22db8117958ec2c2ed645c5938e828a1c99f07557b9451a7ed8c9033b6077ac1d0db78afbb7155061db3bb82867101bfb8ac4120
1 2 100 3 100 200 200 ba908004c3ca30ec93d6c4cc8e9e0236e80d46a5cc85fbfb2ce0b2ed1ec83676f3dcbc9e05e91aae12a2db877700004bd47f8957da174a19a5ae41609b68138dc91846afe71380361d855f48df610d47dc71037ec1911ec3bb8b8943a6e9f2752cd719f2
1 1 2048 1 32 17 16 f7a54a70cb24fcea2c1e8faca3c8f97b623008e6082310df224959d9b0c99e72
1 2 1000 2 33 300 16 f786e96a77e78e6fc2aab9ac65f7978051dd3d7524a570f4580cd5058b05b74c59
1 1 64 2 1100 3 8 73e83a010fd6fe552bd2dee0f9254054f4280197357c7b7adba0b82e17308bfda43b2f108678530c3f1d4fea47a4dead847c961bd2eccd155b366a7391184050258d90224e39364efd61a55ccff89d40b106325e4ed9c8b99cae9dbdd38772ccf8d2714b70642eca792882fec4473515a8c8b9f9e338d3ef797a95fb766a66b0b2702c829fc37b4e3827573fb0e68b126fa564e5071f7928210bf6e68a1e06d06f4305918c44c91487529d68e045e8ec405e6c38f829733a4931aff56e95009e110a4ded2c3f4e222766ed206a84d9d46c08e6e37540c01d1696231bfc0d2fd5c811624fca0007f1fb0cdb021bda47658fdd05303a106bbc309a2905e2eb6883c92a27271b68b5b92b07b53693cf6121104bc6d7a5d85ad4f5a4ece66e37c4dc139994bba1bdcbf93dee3c4692e546ab1824beeecab86d036e75e66c79802bebf87fea068e5bdbd6e0133e99cec3e3e620c49fbbce71051216bafe80039778abac81ac6be7153e9106adcdc37dfee61be50047499b98897f9035fc096a2f9c0e975647135b85ca20251a089e3fac61058e8e4766a75173d486fbdfb070808dc16638146712af03042aadaca025a04184278c647a2b62d235eef7a71f92ee6ea06de8febdde06b0544e50e6cfe42d7892b0ab2181b7a3def3fa1f2590fcd483798d0357863493d654fe8f0925c635b048d4c8c7620f94f0d3b247af50a5b410136f1906190b1d0603e2a3fc7ea203b3a0b5aee0df9cd0b0f2972e48d9734d2f5acb683b75002c4c6396fd07f21e91d6e1f79c2ad3ad2a2a7be8dead598f377fc58cc96d5b00a365168afb3ad4013a9d3acb2090f6ed6b19b445ae269f8daeca4a184c0aaff24698c9732eb14f5282f57e1e3e25a0dc102591add94966f689f9b328711a697eaa5fabaa3a8dd09d92addccee2d340f639e649ebe93b1b85210f1c95d9b9eb2404f83bfe8dd70328807f73058b01feb02181332d5d9d8e98506f08a990b82f61edf863a7f09ef3e7ee4c63fde19eed48899fa424cb7f2c9570648a92bf2bf5e26e9654031d6593be754a331ef24a64c92ea69df998ec81c02cb939d749b6a0213c9c5774f6762fabaa88c4bc259b77b5bff61f5c36492ce217f37a1fa1007d4206bf0c7d14bd6d88a87bd9342a40bac26351c4222a96ee146d3cfe5b100a1953ae7027e63140a756e1e0f4616f29ca0e1838c27a080f1745393937659c032f6f8e4e93a05c84b335d6272bb46042b485e25924cb7c4e68c89d7bf9fba937e5fb86fe789faef1c21501e24f25cee4c88a9be114d39d7279097b563357a138d45ec7cf62d3dd84caa25ad928a35784c526a1e2316b624ffcea0df08e620a95ca3c1effcf06f8b46f7f65b410fab72eb4ed94d287d10b6814a96de0cd6565522b05952565880f426503af8ef8ca69b3ed72b12a45715e0155430c2e198321b46bb522c7f59ab483cb9377f024992951da00adea5599bab7e58fae8910414373207acdf046477c0f50b821f37a5b914d913ebe995a0d32a37cdcb0166261430019fe922dc8c4151446
2 1 8 1 4 0 8 f5b994c6
2 2 16 2 32 5 16 83eba3f74f98b30374ae0f2beb9fb4968030998356e1fba6e23753eaa74807d4
2 3 64 4 65 32 24 847b553b7cfc00be1df7b0f115dba31f0b21c28cef8fd80880dd28ffd75bd1520ee8f48dd91de52e4e3cd7d57db12e4ec7923f1477d1cd0004b24f7bdc47125ae5
2 2 100 3 100 200 200 d11c92db2bef6d0b40bf26ce601c36b16f33762eb20c6ae2078a90b21a5b74c558ccb7d617453e786b73e2c1a3744d5debe3b6dbb94df045203438f573aecc8349670a0e931364871ea36309eeef81f7601d94f92087a83d31ad003b64e01e8638a5e78a
2 1 2048 1 32 17 16 fb6750558dbb043d890c2f7c64d59b9c462796f94d7a142adb2726a23ac937dc
2 2 1000 2 33 300 16 562de6cccd18384e2c67e5e28ebace764158a982b5d56ec8149e73b06166100094
2 1 64 2 1100 3 8 5b21aab01b2ff42fbdecd5836edc7ae41ad09f98fce1c8ea6e16baa38a48d1131e3770bd4a5bf50a4c4228f29129b62be8fdbef422dc0f38c6a3229b525a17a731177622dc91151cee19a5f2c382db6172b0b0345defd9cc50ff2696f8ce137136b3216681d31b34a846d7ab01cf84c1ad99eff49486f5b3969b85123f7cd20078a8ae117fce1710c28b591a8a19447e6747953cbe78b0165cbff4644160b6902dd21d272ea9fb8967bccca6d69abc9a2dbee13f0c34e4e8930a8053b5a0a1aa1238f5578856fe8880a83a15aa3d8c48e24dcfe54831b2bb0119c716f45ba0b813bb710555ff6bf0e1059e62b2b1c8c6d8132b49233f4e38e3fad3eed91d7474fbe9d650a17eb757b23babc756aff7248de4a8cf58eebcfa66c3257db2520f1009935c9d34f11732e70294487367dcddc6d2678163cc5e7fd780c4451ff6e5b02565e7e1d2c30bdb503d144e68e346dd3fb746eacb57bffed982c4cc4eee22d1619e0babba7923ca934758ab6f4858b58afe0c1205dd08fe4e57db3e4e2a59983667f49fff46dbb8202f45316c19bc85477f35b62e120822e6391e66fa3e7f50d28d8fdc00bf4e5ed104d41a47f55020359fcce7a8f21bb90de392ad1391317f3fdf0abab3ce76c027a880e812f47281a571dd5a4fd7540366484d0e090684fd4ef1d42f4106ea3f1d498a992d30fdb449893ff4ac8b2b4e627317c0c0211b4f707bca0637d4b4a3582df86b4444bf2d85ad308e76656c3c8fb652d22b5a578fd1d780bd48d3922c02bc6c9259269b2436f2eed839cd318b4024bf0f0924c0ae4368828fcd085ec042bda322d53952532fdbbc62b6241ac796d5b4efb1052b32b14b34eb28b467af1a486523496e898374af59a2413cce4033fd51b203d7ffd3773a158b0b3d4b372b643a8ccf6ff42a44cead49feb484967de012305661abf01f1c3e44abc7f89ff6bd08204e668ad11d46b31f0e7e0b933015027052eb672eb306adb44659e1fdf88d5658d9cc223ccc2b2c3425b5f2db2d1471d9cc3f9c6b5270fa935251d1b9ee2ee76c8779c180cea50dc94c47f4d8f9486893f3cd102d21c159431d2334712e9faa6976ff666cc16231e9e28cb6b3d47525a38bd44e585adb05df489227dfdaca6f603364aa95b842cda247fe0ba9c264a001b52352ed1278bb3ef3c3eeb06c796fee011609bd63dc71688266a2d68584ade76ceb530438f6be99dac155b991fc97faa0aac0010bbc89c3a23d010cf953661fd03f1d1f7e46a83930477ffce454b31e89d4ae5c954b210c1a217d776d5f99af4a02840e9313af503f8da97b14fd87e6a022ddb3c1708149804f36e224102dfb3e4cd4287047fb4c7116227d6e193ba2115a719704dfb32c7b6658e88bf03d5ed8b8881cb0c70ffa4f9f6469eec8d6373d7fee95a56d9fb63371053ce12b2e932541ed9b269d5ae748392500b625b99b06f4ff0f8cee8283fa0556b57f592a752f358e8ed93715ba60d8e1bdf2339f23386694452e2711fe3853a5367ef89fa5fc6425d205ec782ddd37cd6ef8725bc2
EOF
head -21 "$TMP/a2.out" > "$TMP/ist.txt"
if cmp -s "$TMP/erwartet.txt" "$TMP/ist.txt"; then
  ok "21 Parameterfaelle (d/i/id, t, m, p, Tag 4..1100, Salz bis 200) = libargon2"
else
  nok "Parameterfaelle weichen von libargon2 ab: $(diff "$TMP/erwartet.txt" "$TMP/ist.txt" | head -3 | cut -c1-120)"
fi
erw() {
  if grep -qxF "$1=$2" "$TMP/a2.out"; then ok "$1"; else nok "$1: erwartet $2, Ausgabe: $(grep -m1 "^$1=" "$TMP/a2.out")"; fi
}
erw rfc0 512b391b6f1162975371d30919734294f868e3be3984f3c1a13a4db9fabe4acb
erw rfc1 c814d9d1dc7f37aa13f0d77f2494bda1c8de6b016dd388d29952a4c4672b6ce8
erw rfc2 0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659
for n in ohne_geheimnis_anders ohne_ad_anders geheimnis_anders wiederholt_gleich puffer_unberuehrt sodium_ok raw_ok raw_gleich_sodium argon2i_laeuft; do erw "$n" 1; done
for n in variante3 variante_minus salz7 t0 p0 m_unter_8p tag3 pw_negativ speicher_ueber_1gib m_riesig; do erw "$n" 0; done

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
