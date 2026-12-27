#!/usr/bin/env bash
# tests/ifc_fluss_3710_test.sh -- explizite Fluesse innerhalb einer Funktion
# (#3710): je Sprachoperation eine Sonde an PrintLn/PrintInt, dazu die
# Vollstaendigkeit der Knotenarten in src/frontend/ifc_fluss.lyx.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
T='@confidential
type Geheim = pchar;
@confidential
type Zahl = int64;'
bau() { printf '%s\n%s\n' "$T" "$1" > "$TMP/p.lyx"
  timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP" --flow=explicit -o "$TMP/p" > "$TMP/p.log" 2>&1; RC=$?; }
# leck NAME QUELLE: Build scheitert mit LYX-FLOW-001.
leck() { bau "$2"; if [ $RC != 0 ] && grep -q '^LYX-FLOW-001' "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(grep -m3 -e LYX -e rror "$TMP/p.log")"; fi; }
# rein NAME QUELLE: uebersetzt ohne Befund.
rein() { bau "$2"; if [ $RC = 0 ] && ! grep -q '^LYX-FLOW' "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(grep -m3 -e LYX -e rror "$TMP/p.log")"; fi; }
# offen NAME QUELLE: uebersetzt, aber als ungeprueft gemeldet (LYX-FLOW-004).
offen() { bau "$2"; if [ $RC = 0 ] && grep -q '^LYX-FLOW-004' "$TMP/p.log" && grep -q 'UNPROVEN' "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(grep -m3 -e LYX -e rror "$TMP/p.log")"; fi; }
m() { printf 'fn main(): int64 { var p: Geheim := "g"c; var z: Zahl := 7; %s return 0; }' "$1"; }

rein oeffentlich "$(m 'var a: pchar := "x"c; var b: pchar := StrConcat(a, "y"c); PrintLn(b); PrintInt(3);')"
leck direkt     "$(m 'PrintLn(p);')"
leck zuweisung  "$(m 'var a: pchar := "x"c; a := p; PrintLn(a);')"
leck kette      "$(m 'var a: pchar := p; var b: pchar := a; var c: pchar := b; PrintLn(c);')"
leck rueckwaerts "$(m 'var a: pchar := "x"c; var i: int64 := 0; while (i < 2) { PrintLn(a); a := p; i := i + 1; }')"
leck cast       "$(m 'PrintLn(p as pchar);')"
leck cast_int   "$(m 'var a: int64 := p as int64; PrintLn(a as pchar);')"
leck binop_plus "$(m 'PrintLn("a"c + p);')"
leck rechnen    "$(m 'var a: int64 := z * 3 + 1; PrintInt(a);')"
leck vergleich  "$(m 'var a: bool := z == 7; PrintInt(a as int64);')"
leck unaer      "$(m 'PrintInt(0 - z); var a: int64 := -z; PrintInt(a);')"
leck konkat     "$(m 'PrintLn(StrConcat("pw: "c, p));')"
leck format     "$(m 'PrintInt(StrLen(p));')"
leck kopie      "$(m 'PrintLn(StrCopy(p));')"
leck index      "$(m 'var f: int64[4]; f[1] := z; PrintInt(f[2]);')"
leck feld       'type W = struct { a: pchar; b: pchar; };
fn main(): int64 { var p: Geheim := "g"c; var w: W; w.a := p; PrintLn(w.b); return 0; }'
leck feld_typ   'type W = struct { a: Geheim; };
fn main(): int64 { var w: W; w.a := "g"c; PrintLn(w.a); return 0; }'
leck struct_attr '@confidential
type W = struct { a: pchar; };
fn main(): int64 { var w: W; w.a := "g"c; PrintLn(w.a); return 0; }'
leck literal_struct 'type W = struct { a: pchar; };
fn main(): int64 { var p: Geheim := "g"c; var w: W := W { a: p }; PrintLn(w.a); return 0; }'
leck param      'fn f(s: Geheim) { PrintLn(s); }
fn main(): int64 { return 0; }'
leck rueckgabetyp 'fn holen(): Geheim { return "g"c; }
fn main(): int64 { PrintLn(holen()); return 0; }'
leck modulvar   'var g: pchar := "x"c;
fn setze(p: Geheim) { g := p; }
fn main(): int64 { PrintLn(g); return 0; }'
# Gekennzeichnetes Feld kennzeichnet das ganze Objekt.
leck feld_typ_ganz 'type W = struct { a: Geheim; };
fn main(): int64 { var w: W; w.a := "g"c; write(1, w as int64, 8); return 0; }'
leck feld_typ_aufruf 'type W = struct { a: Geheim; };
fn raus(w: W) { write(1, w as int64, 8); }
fn main(): int64 { return 0; }'
leck feld_klasse 'type C = class { a: Geheim; };
fn main(): int64 { var c: C := new C(); write(1, c as int64, 8); return 0; }'
leck feld_geschachtelt 'type W = struct { a: Geheim; };
type V = struct { w: W; };
fn main(): int64 { var v: V; write(1, v as int64, 8); return 0; }'
leck feld_geerbt 'type P = class { a: Geheim; };
type C = class extends P { b: int64; };
fn main(): int64 { var c: C := new C(); write(1, c as int64, 8); return 0; }'
leck feld_self 'type C = class { a: Geheim; fn raus() { write(1, self as int64, 8); } };
fn main(): int64 { return 0; }'
offen exit_code 'type Zahl = int64;
@confidential
type Pin = int64;
fn main(): int64 { var p: Pin := 7; exit(p); return 0; }'
offen param_laenge "$(m 'write(1, "x"c, StrLen(p));')"
offen param_adresse "$(m 'var fd: int64 := sys_socket(2, 2, 0); sys_sendto(fd, "x"c, 1, 0, p as int64, 16);')"
offen param_modus "$(m 'chmod("f"c, StrLen(p));')"
# Modulvariable NACH der schreibenden und lesenden Funktion deklariert
leck spaet_modul 'fn zeig() { PrintLn(gl); }
fn setz(a: Geheim) { gl := a; }
var gl: pchar := "x"c;
fn main(): int64 { return 0; }'
leck global_typ 'var g: Geheim := "g"c;
fn main(): int64 { PrintLn(g); return 0; }'
leck memcpy     "$(m 'var buf: int64[8]; memcpy(buf as int64, p as int64, 2); PrintLn(buf as pchar);')"
leck for_wert   "$(m 'for i := z to 9 do { PrintInt(i); }')"
leck match_bind "$(m 'match (z) { case x => PrintInt(x); }')"
leck wurf       "$(m 'throw z;')"
leck panik      "$(m 'panic(p);')"
leck methode    'type C = class { x: int64; fn zeig(s: Geheim) { PrintLn(s); } };
fn main(): int64 { return 0; }'
leck geschachtelt "$(m 'fn innen(s: Geheim) { PrintLn(s); }')"
leck pipe       'fn main(): int64 { var p: Geheim := "g"c; p |> PrintLn(); return 0; }'

# #3714: die Zusammenfassung traegt den Parameter bis zur Senke.
leck aufruf      'fn send(s: pchar) { PrintLn(s); }
fn main(): int64 { var p: Geheim := "g"c; send(p); return 0; }'
rein rueckgabe   'fn weg(p: Geheim): pchar { return p; }
fn main(): int64 { return 0; }'
rein ref_param   'type W = struct { s: pchar; };
fn f(ref w: W, p: Geheim) { w.s := p; }
fn main(): int64 { return 0; }'
offen fnzeiger   'fn s(x: pchar) { }
fn main(): int64 { var p: Geheim := "g"c; var h: fn(pchar): void := s; h(p); return 0; }'
offen rohspeicher "$(m 'var buf: int64 := 0; poke64(buf, z);')"
offen unbekannt  '@cap(system.exit)
extern fn holen(): pchar link "libc.so.6";
fn main(): int64 { var p: Geheim := "g"c; PrintLn(holen()); return 0; }'
# Parametertyp traegt die Kennzeichnung: nichts geht an der Grenze verloren.
rein typisiert   'fn f(s: Geheim) { }
fn main(): int64 { var p: Geheim := "g"c; f(p); return 0; }'

# Vorrang und Kennzeichnung ohne Werte in der Diagnose.
bau 'fn main(): int64 { var p: Geheim := "STRENGGEHEIM42"c; PrintLn(p); return 0; }'
if [ $RC != 0 ] && ! grep -q STRENGGEHEIM42 "$TMP/p.log" && grep -q "Quelle: p (Typ Geheim)" "$TMP/p.log"; then ok keine_werte; else nok "keine_werte: $(cat "$TMP/p.log")"; fi

# Jede Knotenart des Parsers ist in der Analyse eingeordnet.
fehlt=""
for k in $(grep -oE '^pub con NK_[A-Z0-9_]+' "$ROOT/src/parser.lyx" | awk '{print $3}'); do
  grep -qw "$k" "$ROOT/src/frontend/ifc_fluss.lyx" || { case "$k" in NK_ASM_OPERAND|NK_CLOSURE|NK_EMBED|NK_RESOURCE) ;; *) fehlt="$fehlt $k";; esac; }
done
if [ -z "$fehlt" ]; then ok knotenarten; else nok "knotenarten nicht eingeordnet:$fehlt"; fi
exit $FAIL
