#!/usr/bin/env bash
# tests/hash_scrypt_3363_test.sh -- #3363: echtes scrypt (RFC 7914) und die
# Laufzeit des Hex-Vergleichs hinter VerifyHash.
#
# scrypt: RFC 7914 Abschnitt 12, Vektoren 1 bis 3 (Vektor 4 braucht N = 2^20,
# r = 8: 1 GiB und rund 20 s -- ausserhalb der Testlaufzeit, einmal von Hand
# gemessen), dazu Parameter, die hashlib.scrypt (OpenSSL) gegenrechnete.
# Beide Seiten: ungueltige Parameter werden abgewiesen und lassen den
# Ausgabepuffer unberuehrt.
#
# Laufzeit: der Vergleich in VerifyHash (Algorithmen 1 bis 5) und
# ConstantTimeCompareBytes duerfen nicht davon abhaengen, WO der Erwartungswert
# abweicht. Gemessen werden ausgefuehrte Befehle im Benutzermodus (perf stat,
# instructions:u) fuer 2000 Runden, einmal ohne Abweichung, einmal mit der
# Abweichung im ersten, einmal im letzten Zeichen. Das ist die Wirkung, nicht
# das Lesen des Quelltexts: ein Vergleich mit fruehem Abbruch zaehlt hier
# deutlich weniger Befehle. Die Gegenprobe im selben Programm ist genau so ein
# Vergleich -- sie belegt, dass die Messung den Unterschied sieht.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ───────────────────────────── scrypt
cat > "$TMP/sc.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;

fn b2i(x: bool): int64 { if (x) { return 1; } return 0; }
fn hexOut(name: pchar, buf: int64, n: int64): void {
  PrintStr(name); PrintStr("="c);
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(buf + i) & 255;
    var h: int64 := b >> 4; var l: int64 := b & 15;
    if (h < 10) { PrintChar(48 + h); } else { PrintChar(87 + h); }
    if (l < 10) { PrintChar(48 + l); } else { PrintChar(87 + l); }
    i += 1;
  }
  PrintStr("\n"c);
}
fn zeile(name: pchar, wert: int64): void {
  PrintStr(name); PrintStr("="c); PrintInt(wert); PrintStr("\n"c);
}

fn main(): int64 {
  var o: int64 := alloc(200);
  var ok1: bool := HashScryptStr(""c, ""c, 16, 1, 1, o, 64);
  zeile("rfc1_ok"c, b2i(ok1)); hexOut("rfc1"c, o, 64);
  var ok2: bool := HashScryptStr("password"c, "NaCl"c, 1024, 8, 16, o, 64);
  zeile("rfc2_ok"c, b2i(ok2)); hexOut("rfc2"c, o, 64);
  var ok3: bool := HashScryptStr("pleaseletmein"c, "SodiumChloride"c, 16384, 8, 1, o, 64);
  zeile("rfc3_ok"c, b2i(ok3)); hexOut("rfc3"c, o, 64);
  // Ausgabelaengen quer zum 32-Byte-Block, p > 1, r > 1.
  HashScryptStr("pw"c, "s"c, 2, 1, 1, o, 1);        hexOut("l1"c, o, 1);
  HashScryptStr("pw"c, "s"c, 4, 2, 3, o, 100);      hexOut("l100"c, o, 100);
  HashScryptStr("pw"c, "s"c, 2, 1, 1, o, 32);       hexOut("l32"c, o, 32);
  HashScryptStr("acb"c, "salt"c, 32, 1, 2, o, 48); hexOut("l48"c, o, 48);
  // Parameter, die das Verfahren nicht zulaesst: false, Puffer unberuehrt.
  var k: int64 := 0;
  while (k < 64) { poke8(o + k, 170); k += 1; }
  zeile("n3"c, b2i(HashScryptStr("a"c, "b"c, 3, 1, 1, o, 64)));
  zeile("n1"c, b2i(HashScryptStr("a"c, "b"c, 1, 1, 1, o, 64)));
  zeile("n0"c, b2i(HashScryptStr("a"c, "b"c, 0, 1, 1, o, 64)));
  zeile("r0"c, b2i(HashScryptStr("a"c, "b"c, 16, 0, 1, o, 64)));
  zeile("p0"c, b2i(HashScryptStr("a"c, "b"c, 16, 1, 0, o, 64)));
  zeile("out0"c, b2i(HashScryptStr("a"c, "b"c, 16, 1, 1, o, 0)));
  zeile("n_ueber_2_16_bei_r1"c, b2i(HashScryptStr("a"c, "b"c, 65536, 1, 1, o, 64)));
  zeile("speicher_ueber_1gib"c, b2i(HashScryptStr("a"c, "b"c, 2097152, 8, 1, o, 64)));
  zeile("n_riesig"c, b2i(HashScryptStr("a"c, "b"c, 4611686018427387904, 1, 1, o, 64)));
  var unberuehrt: int64 := 1;
  k := 0;
  while (k < 64) { if ((peek8(o + k) & 255) != 170) { unberuehrt := 0; } k += 1; }
  zeile("puffer_unberuehrt"c, unberuehrt);
  // Anderes Passwort und anderes Salz geben andere Ausgabe (beide Seiten).
  var a: int64 := alloc(32); var b: int64 := alloc(32); var c: int64 := alloc(32);
  HashScryptStr("pw"c, "s"c, 16, 1, 1, a, 32);
  HashScryptStr("pw"c, "s"c, 16, 1, 1, b, 32);
  HashScryptStr("px"c, "s"c, 16, 1, 1, c, 32);
  zeile("gleich_gleich"c, b2i(ConstantTimeCompareBytes(a, b, 32)));
  zeile("pw_anders"c, b2i(ConstantTimeCompareBytes(a, c, 32)));
  HashScryptStr("pw"c, "t"c, 16, 1, 1, c, 32);
  zeile("salz_anders"c, b2i(ConstantTimeCompareBytes(a, c, 32)));
  return 0;
}
EOF
if "$LYXC" --std-path=. "$TMP/sc.lyx" -o "$TMP/sc" > "$TMP/sc.log" 2>&1; then
  ( ulimit -v 4000000; "$TMP/sc" > "$TMP/sc.out" 2> "$TMP/sc.err" ); rc=$?
  [ "$rc" -eq 0 ] && ok "scrypt-Programm laeuft unter ulimit -v" || nok "scrypt-Programm rc=$rc: $(head -c 200 "$TMP/sc.err")"
else
  nok "scrypt-Programm uebersetzt nicht: $(grep -m1 -i error "$TMP/sc.log")"
  : > "$TMP/sc.out"
fi
erw() {
  if grep -qxF "$1=$2" "$TMP/sc.out"; then ok "$1"; else nok "$1: erwartet $2, Ausgabe: $(grep -m1 "^$1=" "$TMP/sc.out")"; fi
}
erw rfc1_ok 1
erw rfc1 77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906
erw rfc2_ok 1
erw rfc2 fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b3731622eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640
erw rfc3_ok 1
erw rfc3 7023bdcb3afd7348461c06cd81fd38ebfda8fbba904f8e3ea9b543f6545da1f2d5432955613f0fcf62d49705242a9af9e61e85dc0d651e40dfcf017b45575887
erw l1 43
erw l100 7a207e4e7f758bb4a29f82428cbbdf70e6bb6c14e048c28902aefe9e04c0c54bdf9f56daeff5a9bed6fcfa8e15767588fd8dba5a51ca9b2e6ef1a3605f73dbefc5cda97df2d178e4ca2da12037854b9b69b14f9db2d5d5f088549544df5e902c5738850b
erw l32 43d009c11f899bde71d9239fcfff06f379f8069601dde18c542a25b4a89ac73e
erw l48 1ea76bc7c8ece3d956c6e1a5ef8199f4c14ce4937f3e0ad3cea695a3dff5ae8850966d7f79f5762ee094fe6bed0a2725
for n in n3 n1 n0 r0 p0 out0 n_ueber_2_16_bei_r1 speicher_ueber_1gib n_riesig; do erw "$n" 0; done
erw puffer_unberuehrt 1
erw gleich_gleich 1
erw pw_anders 0
erw salz_anders 0

# ───────────────────────────── Laufzeit des Vergleichs
cat > "$TMP/ct.lyx" <<'EOF'
unit main;
import std.io;
import std.hash;
import std.alloc;

con REPS: int64 := 2000;

// Gegenprobe: Vergleich mit fruehem Abbruch.
fn fruehAbbruch(a: int64, b: int64, n: int64): bool {
  var i: int64 := 0;
  while (i < n) {
    if (peek8(a + i) != peek8(b + i)) { return false; }
    i += 1;
  }
  return true;
}

// Kopie des Erwartungswerts mit sel: 0 gleich, 1 erstes, 2 letztes Zeichen anders.
fn erwartung(s: pchar, sel: int64): pchar {
  var n: int64 := StrLen(s);
  var e: int64 := alloc(n + 1);
  var i: int64 := 0;
  while (i <= n) { poke8(e + i, peek8(s as int64 + i)); i += 1; }
  if (sel == 1) { poke8(e, peek8(e) ^ 1); }
  if (sel == 2) { poke8(e + n - 1, peek8(e + n - 1) ^ 1); }
  return e as pchar;
}

fn main(): int64 {
  var sw: int64 := alloc(8);
  sys_read(0, sw, 2);
  var sel: int64 := peek8(sw) - 48;
  var modus: int64 := peek8(sw + 1) - 48;      // 0 Erzeugnis, 1 Gegenprobe
  var e1: pchar := erwartung("900150983cd24fb0d6963f7d28e17f72"c, sel);
  var e2: pchar := erwartung("6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"c, sel);
  var e3: pchar := erwartung("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"c, sel);
  var e4: pchar := erwartung("24a5b3a074e7f369"c, sel);
  var a: pchar := erwartung("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"c, 0);
  var n: int64 := 0;
  var sum: int64 := 0;
  while (n < REPS) {
    if (modus == 0) {
      if (VerifyHash("abc"c, 1, e1)) { sum += 1; }
      if (VerifyHash("abc"c, 2, e2)) { sum += 1; }
      if (VerifyHash("abc"c, 3, e3)) { sum += 1; }
      if (VerifyHash("abc"c, 4, e4)) { sum += 1; }
      if (VerifyHash("abc"c, 5, e4)) { sum += 1; }
      if (ConstantTimeCompareBytes(a as int64, e3 as int64, 64)) { sum += 1; }
    } else {
      if (fruehAbbruch(a as int64, e3 as int64, 64)) { sum += 1; }
    }
    n += 1;
  }
  PrintInt(sum); PrintStr("\n"c);
  return 0;
}
EOF
zaehle() {   # $1 = sel, $2 = modus -> Befehle im Benutzermodus
  printf '%s%s' "$1" "$2" | perf stat -x, -e instructions:u -o "$TMP/perf.$1$2" "$TMP/ct" > "$TMP/ct.$1$2.out" 2>/dev/null
  grep -m1 instructions "$TMP/perf.$1$2" | cut -d, -f1
}
if ! command -v perf > /dev/null 2>&1 || ! perf stat -e instructions:u true 2>&1 | grep -qE '^ *[0-9.]+ +instructions'; then
  echo "SKIP Laufzeitmessung: perf stat liefert hier keine Befehlszaehler (kein perf oder VM ohne PMU)"
elif ! "$LYXC" --std-path=. "$TMP/ct.lyx" -o "$TMP/ct" > "$TMP/ct.log" 2>&1; then
  nok "Laufzeitprogramm uebersetzt nicht: $(grep -m1 -i error "$TMP/ct.log")"
else
  p0=$(zaehle 0 0); p1=$(zaehle 1 0); p2=$(zaehle 2 0)
  g0=$(zaehle 0 1); g1=$(zaehle 1 1); g2=$(zaehle 2 1)
  echo "Befehle (Erzeugnis): gleich=$p0 erstes=$p1 letztes=$p2"
  echo "Befehle (Gegenprobe, frueher Abbruch): gleich=$g0 erstes=$g1 letztes=$g2"
  # Wirkung: gleich -> alle sechs Pruefungen treffen je Runde; abweichend -> keine.
  [ "$(cat "$TMP/ct.00.out")" = "12000" ] && ok "Erzeugnis, gleich: alle sechs Pruefungen treffen" || nok "Erzeugnis, gleich: Treffer $(cat "$TMP/ct.00.out")"
  [ "$(cat "$TMP/ct.10.out")" = "0" ] && [ "$(cat "$TMP/ct.20.out")" = "0" ] && ok "Erzeugnis, abweichend: keine Pruefung trifft" || nok "Erzeugnis, abweichend: $(cat "$TMP/ct.10.out") / $(cat "$TMP/ct.20.out")"
  # Toleranz 0,05 % der Gesamtzahl: Prozessstart und Lader schwanken um wenige
  # hundert Befehle, ein fruehes Ende des Vergleichs zaehlt um ein Vielfaches mehr.
  d1=$(( p1 > p0 ? p1 - p0 : p0 - p1 )); d2=$(( p2 > p0 ? p2 - p0 : p0 - p2 )); d3=$(( p1 > p2 ? p1 - p2 : p2 - p1 ))
  tol=$(( p0 / 2000 ))
  if [ "$d1" -le "$tol" ] && [ "$d2" -le "$tol" ] && [ "$d3" -le "$tol" ]; then
    ok "Vergleich: gleich/erstes/letztes Zeichen anders zaehlt dieselben Befehle (Abstand <= $tol)"
  else
    nok "Vergleich haengt von der Abweichungsstelle ab: $p0 / $p1 / $p2 (erlaubt $tol)"
  fi
  # Die Sonde muss den Fall erzeugen: dasselbe mit fruehem Abbruch faellt auf.
  e=$(( g0 > g1 ? g0 - g1 : g1 - g0 ))
  if [ "$e" -gt $(( g0 / 50 )) ] && [ "$g1" -lt "$g2" ]; then
    ok "Gegenprobe: ein Vergleich mit fruehem Abbruch faellt in der Messung auf ($g1 < $g2)"
  else
    nok "Gegenprobe unsichtbar: $g0 / $g1 / $g2 -- die Messung taugt nicht"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
