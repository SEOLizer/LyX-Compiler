#!/usr/bin/env bash
# tests/laut_melden_tanz_l_test.sh -- Tanz L: was still durchging, wird gemeldet
# oder richtig umgesetzt (#3116 #3168 #3170 #3175 #3180 #3127 #3128 #3158).
#
# Jeder Fall prueft BEIDE Seiten, weil ein Test, der nur die Ablehnung belegt,
# auch von einer viel zu weiten Verbotsregel erfuellt waere: das Falsche wird
# gemeldet UND das Richtige uebersetzt weiter und laeuft. Wo der Defekt in der
# Ausfuehrung lag (Inspect, Lambda in Struct-Feld), wird die AUSGABE bzw. der
# Rueckgabewert des Erzeugnisses gemessen, nicht "Datei entsteht".
#
#   #3116  @jni ohne Anfuehrungszeichen        -> Parse error, nicht Symbol "nativeAdd"
#   #3168  data[2..] / data[2..8] als Ganzzahl   -> sema error statt data[8] (x86) / SIGSEGV (IR)
#   #3170  einfangendes Lambda in Zuweisung     -> codegen error statt rc 139, x86 UND arm64/riscv
#   #3175  StrFormat Format/Argumente           -> sema error statt rc 139 / stiller Text
#   #3180  fn f<T: I> Einschraenkung            -> sema error statt stilles Verwerfen
#   #3127  Inspect typgerecht                   -> 0.5 / true / Hello, Array als Adresse, Struct als {a=.., b=..} (#3360)
#   #3128  Inspect auf riscv64                  -> uebersetzt und gibt dasselbe aus
#   #3158  Builtin-Meldung nennt die Namen      -> "IntToStr, StrFromInt, EPrintInt"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null

ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# uebersetzen: name target -> Log in $TMP/name.log, Binary $TMP/name.bin, rc in $RC
uebers() {
  local n="$1" t="${2:-linux}"
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target="$t" "$TMP/$n.lyx" -o "$TMP/$n.bin" ) >"$TMP/$n.log" 2>&1
  RC=$?
}
# Quelle schreiben: name <stdin>
quelle() { cat > "$TMP/$1.lyx"; }

# Muss scheitern, und die Meldung muss $3 enthalten.
abgewiesen() {
  local n="$1" t="$2" muster="$3" was="$4"
  uebers "$n" "$t"
  if [ "$RC" != "0" ] && grep -q -- "$muster" "$TMP/$n.log"; then ok "$was"
  else bad "$was (rc=$RC, Meldung: $(grep -m1 -iE 'error' "$TMP/$n.log" | cut -c1-110))"; fi
}
# Muss uebersetzen, laufen und $3 zurueckgeben bzw. ausgeben.
laeuft() {
  local n="$1" t="$2" erw="$3" was="$4" ausf="${5:-}"
  uebers "$n" "$t"
  if [ "$RC" != "0" ]; then bad "$was (uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$n.log" | cut -c1-110))"; return; fi
  local got
  got=$( ( ulimit -v 2000000; $ausf "$TMP/$n.bin" ) 2>&1 )
  if [ "$got" = "$erw" ]; then ok "$was"; else bad "$was (erwartet '$erw', bekommen '$(echo "$got" | head -3 | tr '\n' '|')')"; fi
}

# --- #3116 -------------------------------------------------------------------
quelle jni_ohne <<'E'
unit main;
@jni(class=com.example.MyClass, method=nativeAdd)
pub fn nativeAdd(env: int64, obj: int64, a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { return 0; }
E
abgewiesen jni_ohne linux "@jni erwartet Zeichenketten" "#3116 @jni ohne Anfuehrungszeichen wird gemeldet"
quelle jni_schluessel <<'E'
unit main;
@jni(klasse="com.example.MyClass", method="nativeAdd")
pub fn nativeAdd(env: int64, obj: int64, a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { return 0; }
E
abgewiesen jni_schluessel linux "@jni kennt nur class und method" "#3116 unbekannter Schluessel in @jni wird gemeldet"
quelle jni_fehlt <<'E'
unit main;
@jni(class="com.example.MyClass")
pub fn nativeAdd(env: int64, obj: int64, a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { return 0; }
E
abgewiesen jni_fehlt linux "@jni braucht class UND method" "#3116 @jni ohne method wird gemeldet"
# Gegenseite: die richtige Schreibweise uebersetzt weiter und traegt das Mangling
quelle jni_ok <<'E'
unit main;
@jni(class="com.example.MyClass", method="nativeAdd")
pub fn nativeAdd(env: int64, obj: int64, a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { return 0; }
E
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --shared "$TMP/jni_ok.lyx" -o "$TMP/jni_ok.so" ) >"$TMP/jni_ok.log" 2>&1
if [ -f "$TMP/jni_ok.so" ] && grep -aq 'Java_com_example_MyClass_nativeAdd' "$TMP/jni_ok.so"; then
  ok "#3116 richtige Schreibweise traegt weiter Java_com_example_MyClass_nativeAdd"
else bad "#3116 richtige Schreibweise: Symbol Java_com_example_MyClass_nativeAdd fehlt ($(grep -m1 -iE 'error' "$TMP/jni_ok.log" | cut -c1-100))"; fi

# --- #3168 -------------------------------------------------------------------
# Der geschlossene Bereich ist seit #3169 eine Ansicht (tests/ansicht_3169_test.sh).
# Er darf nicht still als Ganzzahl durchgehen.
for t in linux arm64 riscv64; do
quelle bereich <<'E'
unit main;
import std.ansicht;
fn main(): int64 {
  var data: [16]int64;
  var x: int64 := data[2..8];
  return x;
}
E
abgewiesen bereich "$t" "Ansicht braucht eine Typangabe" "#3168/#3169 data[2..8] in int64 wird gemeldet ($t)"
done
quelle bereich_offen <<'E'
unit main;
fn main(): int64 { var data: [16]int64; var x: int64 := data[2..]; return x; }
E
abgewiesen bereich_offen linux "Bereich in Indexposition" "#3168 data[2..] wird weiter gemeldet (jetzt mit derselben Meldung)"
quelle bereich_ok <<'E'
unit main;
fn main(): int64 {
  var data: [16]int64;
  data[8] := 9;
  var i: int64 := 8;
  if (i in 2..9) { return data[i]; }
  return 0;
}
E
uebers bereich_ok linux
if [ "$RC" = "0" ]; then "$TMP/bereich_ok.bin"; [ "$?" = "9" ] && ok "#3168 Gegenseite: data[i] und i in 2..9 laufen (rc 9)" || bad "#3168 Gegenseite: falscher Rueckgabewert"
else bad "#3168 Gegenseite uebersetzt nicht"; fi

# --- #3170 -------------------------------------------------------------------
# Eine Zuweisung, vier Ziele: Struct-Feld, Variable mit fn-Typ, Modulvariable, Element.
quelle l_feld <<'E'
unit main;
type Halter = struct { f: fn(int64): int64; };
fn main(): int64 {
  var n: int64 := 10;
  var h: Halter;
  h.f := fn(x: int64): int64 { return x + n; };
  return h.f(5);
}
E
quelle l_var <<'E'
unit main;
fn main(): int64 {
  var n: int64 := 10;
  var f: fn(int64): int64;
  f := fn(x: int64): int64 { return x + n; };
  return f(5);
}
E
quelle l_glob <<'E'
unit main;
var g: fn(int64): int64;
fn main(): int64 {
  var n: int64 := 10;
  g := fn(x: int64): int64 { return x + n; };
  return g(5);
}
E
quelle l_elem <<'E'
unit main;
fn main(): int64 {
  var n: int64 := 10;
  var a: [2]fn(int64): int64;
  a[0] := fn(x: int64): int64 { return x + n; };
  return a[0](5);
}
E
for t in linux arm64 riscv64; do
  for f in l_feld l_var l_glob l_elem; do
    abgewiesen $f "$t" "einfangendes Lambda" "#3170 $f: einfangendes Lambda wird gemeldet ($t)"
  done
done
# Gegenseite: ein Local, das einen Satz haelt, darf neu belegt werden; ein Lambda
# OHNE Einfangen passt in jedes fn-Ziel.
quelle l_ok <<'E'
unit main;
type Halter = struct { f: fn(int64): int64; };
fn main(): int64 {
  var n: int64 := 10;
  var c := fn(x: int64): int64 { return x + n; };
  c := fn(x: int64): int64 { return x + n + 1; };
  var h: Halter;
  h.f := fn(x: int64): int64 { return x * 3; };
  var r: int64 := c(5);
  return r + h.f(2);
}
E
uebers l_ok linux
if [ "$RC" = "0" ]; then "$TMP/l_ok.bin"; [ "$?" = "22" ] && ok "#3170 Gegenseite: Satz-Local neu belegen (16) + Lambda ohne Einfangen im Feld (6) = 22" || bad "#3170 Gegenseite: falscher Rueckgabewert"
else bad "#3170 Gegenseite uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/l_ok.log" | cut -c1-110)"; fi

# --- #3175 -------------------------------------------------------------------
sf() { printf 'unit main;\nimport std.string;\nfn main(): int64 {\n  var p: pchar := StrFormat(%s);\n  return StrLen(p);\n}\n' "$2" > "$TMP/$1.lyx"; }
sf sf_s_int '"A=%s|", 42, 0,0,0,0'
abgewiesen sf_s_int linux "bekommt eine Ganzzahl-Konstante" "#3175 %s mit Ganzzahl-Konstante wird gemeldet"
sf sf_unbek '"unbekannt: %z|", 1,0,0,0,0'
abgewiesen sf_unbek linux "unbekannter Spezifizierer" "#3175 unbekannter Spezifizierer wird gemeldet"
sf sf_sechs '"%d %d %d %d %d %d|", 1,2,3,4,5'
abgewiesen sf_sechs linux "mehr als fuenf Platzhalter" "#3175 sechster Platzhalter wird gemeldet"
sf sf_d_str '"A=%d|", "x", 0,0,0,0'
abgewiesen sf_d_str linux "bekommt eine Zeichenkette" "#3175 %d mit Zeichenkette wird gemeldet"
sf sf_ende '"ende %", 0,0,0,0,0'
abgewiesen sf_ende linux "endet mit einem einzelnen" "#3175 Format endet mit % wird gemeldet"
# Gegenseite: alle gueltigen Formen laufen, und die LAENGE der Ausgabe stimmt
# ("A=hi B=42 C=000000ff D=0 100%" = 29 Zeichen)
sf sf_ok '"A=%s B=%d C=%08x D=%x 100%%", "hi" as int64, 42, 255, 0, 0'
uebers sf_ok linux
if [ "$RC" = "0" ]; then "$TMP/sf_ok.bin"; [ "$?" = "29" ] && ok "#3175 Gegenseite: gueltiges Format laeuft, Ausgabelaenge 29" || bad "#3175 Gegenseite: Ausgabelaenge falsch"
else bad "#3175 Gegenseite uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/sf_ok.log" | cut -c1-110)"; fi

# --- #3180 -------------------------------------------------------------------
quelle g_fehlt <<'E'
unit main;
type Vergl = interface { fn Cmp(o: int64): int64; }
type Leer  = class { x: int64; fn Init() { self.x := 1; } }
fn Nimm<T: Vergl>(a: T): int64 { return 1; }
fn main(): int64 { var l: Leer := new Leer(); return Nimm<Leer>(l); }
E
abgewiesen g_fehlt linux "Methode fehlt (#3180)" "#3180 Typargument ohne die verlangte Methode wird gemeldet"
quelle g_name <<'E'
unit main;
fn Nimm<T: GibtsNicht>(a: T): int64 { return 7; }
fn main(): int64 { return Nimm<int64>(1); }
E
abgewiesen g_name linux "unbekanntes Interface (#3180)" "#3180 unbekannter Einschraenkungsname wird gemeldet"
quelle g_eingebaut <<'E'
unit main;
type Vergl = interface { fn Cmp(o: int64): int64; }
fn Nimm<T: Vergl>(a: T): int64 { return 1; }
fn main(): int64 { return Nimm<int64>(5); }
E
abgewiesen g_eingebaut linux "eingebauter Typ hat keine Methoden" "#3180 eingebauter Typ als Typargument wird gemeldet"
quelle g_kein_if <<'E'
unit main;
type Leer  = class { x: int64; fn Init() { self.x := 1; } }
fn Nimm<T: Leer>(a: T): int64 { return 1; }
fn main(): int64 { var l: Leer := new Leer(); return Nimm<Leer>(l); }
E
abgewiesen g_kein_if linux "Einschraenkung ist kein Interface" "#3180 Einschraenkung auf eine Klasse wird gemeldet"
# Gegenseite: eigene Methode, geerbte Methode und Weitergabe des Typparameters passen
quelle g_ok <<'E'
unit main;
type Vergl = interface { fn Cmp(o: int64): int64; }
type Gut  = class { x: int64; fn Init() { self.x := 1; } fn Cmp(o: int64): int64 { return o; } }
type Kind = class extends Gut { y: int64; }
fn Nimm<T: Vergl>(a: T): int64 { return 1; }
fn Zwei<T: Vergl>(a: T): int64 { return Nimm<T>(a) + 1; }
fn Frei<T>(a: T): int64 { return 5; }
fn main(): int64 {
  var g: Gut := new Gut(); var k: Kind := new Kind();
  return Nimm<Gut>(g) + Nimm<Kind>(k) + Zwei<Gut>(g) + Frei<int64>(3);
}
E
uebers g_ok linux
if [ "$RC" = "0" ]; then "$TMP/g_ok.bin"; [ "$?" = "9" ] && ok "#3180 Gegenseite: eigene, geerbte Methode und Weitergabe laufen (1+1+2+5 = 9)" || bad "#3180 Gegenseite: falscher Rueckgabewert"
else bad "#3180 Gegenseite uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/g_ok.log" | cut -c1-110)"; fi

# --- #3127 / #3128 -----------------------------------------------------------
quelle insp <<'E'
unit main;
type P = struct { a: int64; b: int64; };
type date = int64;
fn main(): int64 {
  var count: int64 := 42;
  var neg: int32 := -7;
  var isActive: bool := true;
  var isOff: bool := false;
  var message: pchar := "Hello, Debug!";
  var einhalb: f64 := 0.5;
  var d: date := 20261215;
  var fest: [4]int64;
  var p: P;
  fest[2] := 30;
  Inspect(count); Inspect(neg); Inspect(isActive); Inspect(isOff);
  Inspect(message); Inspect(einhalb); Inspect(d);
  Inspect(fest); Inspect(p); Inspect(fest[2]);
  return 0;
}
E
# die Adresszeilen sind zur Laufzeit verschieden -- gemessen wird ihre FORM
insp_pruefen() {
  local was="$1" got="$2"
  local erw
  erw=$'[Inspect:count] 42\n[Inspect:neg] -7\n[Inspect:isActive] true\n[Inspect:isOff] false\n[Inspect:message] Hello, Debug!\n[Inspect:einhalb] 0.500000\n[Inspect:d] 20261215\n[Inspect:fest] [0, 0, 30, 0]\n[Inspect:p] {a=0, b=0}\n[Inspect:?] 30'
  got=$(echo "$got" | sed -E 's/<Adresse [0-9]+>/<Adresse N>/')
  if [ "$got" = "$erw" ]; then ok "$was"; else bad "$was -- bekommen: $(echo "$got" | tr '\n' '|' | cut -c1-260)"; fi
}
uebers insp linux
if [ "$RC" = "0" ]; then insp_pruefen "#3127 Inspect typgerecht auf x86-64 (pchar, f64, bool, Alias, Aggregat)" "$( ( ulimit -v 2000000; "$TMP/insp.bin" ) 2>&1 )"
else bad "#3127 insp x86-64 uebersetzt nicht"; fi
if [ -n "$QEMU_ARM64" ]; then
  uebers insp arm64
  if [ "$RC" = "0" ]; then insp_pruefen "#3127 Inspect typgerecht auf arm64 (qemu), gleiche Ausgabe wie x86-64" "$( ( ulimit -v 2000000; "$QEMU_ARM64" "$TMP/insp.bin" ) 2>&1 )"
  else bad "#3127 insp arm64 uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/insp.log" | cut -c1-100)"; fi
else bad "#3127 qemu fuer arm64 fehlt -- NICHT gemessen"; fi
if [ -n "$QEMU_RISCV64" ]; then
  uebers insp riscv64
  if [ "$RC" = "0" ]; then insp_pruefen "#3128 Inspect UEBERSETZT auf riscv64 und gibt dieselbe Ausgabe (qemu)" "$( ( ulimit -v 2000000; "$QEMU_RISCV64" "$TMP/insp.bin" ) 2>&1 )"
  else bad "#3128 insp riscv64 uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/insp.log" | cut -c1-100)"; fi
else bad "#3128 qemu fuer riscv64 fehlt -- NICHT gemessen"; fi
# lyxos: nicht mehr stumm -- das Erzeugnis enthaelt den Praefixtext (kein NOP)
uebers insp lyxos
if [ "$RC" = "0" ] && grep -aq '\[Inspect:' "$TMP/insp.bin"; then ok "#3128 lyxos: Inspect ist kein stummer NOP mehr (Praefixtext im Erzeugnis)"
else bad "#3128 lyxos: Praefixtext fehlt im Erzeugnis (rc=$RC)"; fi

# --- #3158 -------------------------------------------------------------------
quelle bn <<'E'
unit main;
import std.io;
fn main(): int64 { PrintLn(IntToStr(42)); return 0; }
E
# IntToStr ist auf esp32 seit #3157 umgesetzt, die Namensprobe laeuft daher auf
# arm-cm4, wo ID 16 weiterhin laut abbricht (Puffer, #1388).
uebers bn arm-cm4
if [ "$RC" != "0" ] && grep -q 'Builtin-ID 16 (IntToStr, StrFromInt, EPrintInt, PrintLn, Inspect)' "$TMP/bn.log"; then ok "#3158 arm-cm4: die Meldung nennt ALLE Namen der ID 16"
else bad "#3158 arm-cm4: Namen fehlen ($(grep -m1 'Builtin-ID' "$TMP/bn.log" | cut -c1-110))"; fi
# Die Abbildung selbst wird gegen die Belegungsliste geprueft (Wertgleichheit
# ueber --pruefen, Vollstaendigkeit unten). NICHT gemessen: eine ID OHNE Namen
# meldet weiter laut -- BuiltinNamenAn druckt dann nichts, die Meldung "Builtin-ID N
# ... nicht umgesetzt" bleibt. Dafuer gibt es keine ID, die ein Backend erreicht
# und die zugleich in der Liste fehlt (builtin_id_test haelt beides zusammen).
if bash "$ROOT/tools/builtin_namen_erzeugen.sh" --pruefen >/dev/null 2>&1; then ok "#3158 builtin_namen.lyx stimmt mit _builtin_ids.md ueberein"
else bad "#3158 builtin_namen.lyx ist veraltet -- tools/builtin_namen_erzeugen.sh fahren"; fi
# Waechter wird rot, wenn ein Eintrag fehlt -- an einer KOPIE, die Quelle bleibt unberuehrt
sed '/if (id == 16) /d' "$ROOT/src/backend/builtin_namen.lyx" > "$TMP/bn_ohne16.lyx"
if BUILTIN_NAMEN_ZIEL="$TMP/bn_ohne16.lyx" bash "$ROOT/tools/builtin_namen_erzeugen.sh" --pruefen >/dev/null 2>&1; then bad "#3158 Waechter bleibt gruen, obwohl ID 16 fehlt"
else ok "#3158 Waechter wird rot, wenn die Abbildung einen Eintrag verliert"; fi
# jede ID der Belegungsliste mit eigener Zeile hat einen Namen
fehlt=$(python3 -I - "$ROOT/src/backend/_builtin_ids.md" "$ROOT/src/backend/builtin_namen.lyx" <<'PY'
import re, sys
doc = open(sys.argv[1], encoding='utf-8').read()
gen = open(sys.argv[2], encoding='utf-8').read()
ids = {int(m.group(1)) for m in re.finditer(r'^\|\s*(\d+)\s*\|', doc, re.M)}
have = {int(m.group(1)) for m in re.finditer(r'if \(id == (\d+)\)', gen)}
print(" ".join(str(i) for i in sorted(ids - have)))
PY
)
if [ -z "$fehlt" ]; then ok "#3158 jede ID mit eigener Zeile in der Belegungsliste hat Namen"
else bad "#3158 IDs ohne Namen: $fehlt"; fi

echo
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
