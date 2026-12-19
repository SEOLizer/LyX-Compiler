#!/usr/bin/env bash
# tests/spezifikation_test.sh -- #3494: Sprachregeln aus ebnf.md am Compiler.
# Katalog Regel -> Nachweis: tests/spezifikationskatalog.tsv.
#
# `lauf MARKE QUELLE STDOUT RC`   gueltig wird angenommen, Ausfuehrung liefert
#                                 den Wert (stdout UND rc).
# `abw  MARKE QUELLE ZEILE TEXT`  ungueltig wird abgewiesen: rc 1, Meldungstext,
#                                 Zeile, KEIN Erzeugnis. Jede Abweisung hat in
#                                 derselben Regel einen angenommenen Gegenfall.
# Fehlercode und Spalte prueft der Test nicht: die Diagnosen von lyxc tragen
# beides nicht (Stand 1.3.7C).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

bau() { # quelle
  printf 'import std.io;\n%s\n' "$1" > "$TMP/c.lyx"; rm -f "$TMP/c"
  "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/c.log" 2>&1
}
lauf() { # marke, quelle, stdout, rc
  if ! bau "$2"; then no "$1" "uebersetzt nicht: $(tail -n1 "$TMP/c.log")"; return; fi
  got="$(cd "$TMP" && timeout 20 ./c 2>/dev/null)"; rc=$?
  if [ "$got" = "$3" ] && [ "$rc" = "$4" ]; then ok "$1"
  else no "$1" "rc=$rc '$got', erwartet rc=$4 '$3'"; fi
}
# Die Quelle bekommt vorne eine Zeile (import) -- ZEILE zaehlt ab der Quelle.
abw() { # marke, quelle, zeile, text
  bau "$2"; rc=$?
  z=$(($3 + 1))
  [ -z "${SPEZ_ZEIGE:-}" ] || echo "MSG $1 rc=$rc $(grep -i error "$TMP/c.log" | head -n1)"
  if [ "$rc" != 1 ]; then no "$1" "rc=$rc statt 1"
  elif ! grep -F -- "$4" "$TMP/c.log" | grep -Eq "(line $z\\)|line $z:)"; then
    no "$1" "Meldung/Zeile $z falsch: $(tail -n1 "$TMP/c.log")"
  elif [ -e "$TMP/c" ]; then no "$1" "abgewiesen, aber Erzeugnis entstanden"
  else ok "$1"; fi
}

# Bekannte Abweichung: haelt das HEUTIGE Verhalten fest und wird rot, sobald es
# sich aendert -- dann die Zeile durch `lauf`/`abw` mit dem Sollwert ersetzen.
declare -A ISSUE=([NullCoalesceExpr.ausfuehrung]="#3569" [20.1.indizierter-aufruf]="#3570"
  [BinaryLiteral.grenz]="#3571" [OctalLiteral.grenz]="#3571")
bekannt() { # marke, quelle, "rc:stdout" heute, soll
  if bau "$2"; then got="$(cd "$TMP" && timeout 20 ./c 2>/dev/null)"; ist="$?:$got"
  else ist="c$?:"; fi
  if [[ "$ist" == $3 ]]; then echo "XFAIL $1 (${ISSUE[$1]}): Soll $4"
  else no "$1" "Verhalten geaendert: '$ist' statt '$3' -- Soll $4 pruefen, Eintrag anpassen"; fi
}

M='fn main(): int64 {'

# Gegenprobe des Pruefers selbst: falsche Zeile, falscher Text und ein
# angenommenes Programm muessen als FAIL ankommen.
selbst() {
  local p=$PASS f=$FAIL
  abw s1 "$M"'
  y := 1; return 0; }' 1 "undefined symbol" >/dev/null
  abw s2 "$M"'
  y := 1; return 0; }' 2 "gibt es nicht" >/dev/null
  abw s3 "$M"' return 0; }' 1 "undefined symbol" >/dev/null
  lauf s4 "$M"' return 0; }' "x" 0 >/dev/null
  local d=$((FAIL - f)); PASS=$p; FAIL=$f
  if [ "$d" = 4 ]; then ok "selbstprobe (4 kuenstliche Fehler erkannt)"
  else no "selbstprobe" "nur $d von 4 erkannt"; fi
}
selbst

# --- Ausdruecke -----------------------------------------------------------
lauf AdditiveExpr.gueltig "$M"'
  PrintLn(2 + 3 - 4); return 0; }' "1" 0
lauf AdditiveExpr.grenz "$M"'
  var m: int64 := 9223372036854775807; PrintLn(m + 1); return 0; }' "-9223372036854775808" 0
abw AdditiveExpr.ungueltig "$M"'
  var x: int64 := true + 1; return x; }' 2 "Operator +: bool"
lauf MultiplicativeExpr.gueltig "$M"'
  PrintLn(2 + 3 * 4); PrintLn(17 / 5); PrintLn(17 % 5); return 0; }' "14
3
2" 0
lauf MultiplicativeExpr.grenz "$M"'
  PrintLn((0 - 7) / 2); PrintLn((0 - 7) % 2); return 0; }' "-3
-1" 0
abw MultiplicativeExpr.ungueltig "$M"'
  var x: int64 := "abc" * 2; return x; }' 2 "Operator *: pchar"
lauf PowerExpr.gueltig "$M"'
  PrintLn(2 ** 3 ** 2); return 0; }' "512" 0
abw PowerExpr.ungueltig "$M"'
  var x: f64 := 2.0 ** 0.5; return 0; }' 2 "ganzzahligen Exponenten"
lauf PowerExpr.f64-basis "$M"'
  var x: f64 := 2.0 ** 3; PrintLn(x); return 0; }' "8.000000" 0
lauf ShiftExpr.gueltig "$M"'
  PrintLn(1 << 4); PrintLn((0 - 16) >> 2); return 0; }' "16
-4" 0
lauf ShiftExpr.grenz "$M"'
  var n: int64 := 64; PrintLn(1 << n); return 0; }' "1" 0
lauf UnaryExpr.gueltig "$M"'
  var x: int64 := 5; PrintLn(-x); PrintLn(~x); PrintLn(!(x == 5)); return 0; }' "-5
-6
false" 0
lauf LogicalAndExpr.gueltig 'fn f(): bool { PrintLn("f"); return true; }
'"$M"'
  if false && f() { return 1; } PrintLn("ende"); return 0; }' "ende" 0
lauf LogicalOrExpr.gueltig 'fn f(): bool { PrintLn("f"); return true; }
'"$M"'
  if true || f() { PrintLn("ende"); } return 0; }' "ende" 0
lauf NullCoalesceExpr.gueltig "$M"'
  var s: pchar? := null; var u: pchar := s ?? "leer"; PrintLn(u); return 0; }' "leer" 0
bekannt NullCoalesceExpr.ausfuehrung "$M"'
  var s: pchar? := null; PrintLn(s ?? "leer"); return 0; }' "0:[0-9]*" "PrintLn gibt den Text aus (heute: die Adresse)"
lauf CastExpr.gueltig "$M"'
  PrintLn(300 as uint8); return 0; }' "44" 0

# --- Anweisungen ----------------------------------------------------------
lauf IfStmt.gueltig "$M"'
  var x: int64 := 2; if x == 1 { PrintLn("a"); } else if x == 2 { PrintLn("b"); } else { PrintLn("c"); } return 0; }' "b" 0
abw IfStmt.ungueltig "$M"'
  if true return 1;
  return 0; }' 2 "if-branch requires a block"
lauf WhileStmt.gueltig "$M"'
  var i: int64 := 0; while i < 3 { i := i + 1; } PrintLn(i); return 0; }' "3" 0
lauf WhileStmt.grenz "$M"'
  while false { return 1; } return 0; }' "" 0
lauf RepeatStmt.gueltig "$M"'
  var i: int64 := 9; repeat { i := i + 1; } until true; PrintLn(i); return 0; }' "10" 0
lauf ForRangeStmt.gueltig "$M"'
  var s: int64 := 0; for i in 1..4 { s := s + i; } PrintLn(s); return 0; }' "10" 0
lauf ForStmt.grenz "$M"'
  for i := 3 to 1 { PrintLn(i); } PrintLn("leer"); for i := 3 downto 2 { PrintLn(i); } return 0; }' "leer
3
2" 0
lauf BreakStmt.gueltig "$M"'
  var i: int64 := 0; while true { i := i + 1; if i == 3 { break; } } PrintLn(i); return 0; }' "3" 0
lauf ContinueStmt.gueltig "$M"'
  var s: int64 := 0; for i in 1..4 { if i == 2 { continue; } s := s + i; } PrintLn(s); return 0; }' "8" 0
lauf DeferStmt.gueltig "$M"'
  if true { defer PrintLn("d"); PrintLn("a"); } PrintLn("b"); return 0; }' "a
d
b" 0
lauf SwitchStmt.gueltig "$M"'
  var x: int64 := 2; switch (x) { case 1: { PrintLn("a"); break; } case 2: { PrintLn("b"); break; } default: { PrintLn("c"); break; } } return 0; }' "b" 0
abw SwitchCase.ungueltig "$M"'
  var x: int64 := 1;
  switch (x) { case 1: PrintLn("a"); default: { } } return 0; }' 3 "expected {"
lauf TryStmt.gueltig "$M"'
  try { throw 7; } catch (e: int64) { PrintLn(e); } return 0; }' "7" 0
lauf CompoundAssignStmt.gueltig "$M"'
  var x: int64 := 5; x += 3; x *= 2; PrintLn(x); return 0; }' "16" 0
lauf IncDecStmt.gueltig "$M"'
  var x: int64 := 5; x++; x++; x--; PrintLn(x); return 0; }' "6" 0
lauf TupleVarDecl.gueltig 'fn z(): (int64, int64) { return (1, 2); }
'"$M"'
  var a, b := z(); PrintLn(a * 10 + b); return 0; }' "12" 0
abw VarDecl.ungueltig "$M"'
  var x: int64 := "a"; return x; }' 2 "int64 erwartet, pchar gegeben"
lauf VarDecl.grenz "$M"'
  var x: int64; var b: bool; PrintLn(x); PrintLn(b); return 0; }' "0
false" 0
lauf AssignStmt.gueltig "$M"'
  var x: int64 := 1; x := 2; return x; }' "" 2
abw AssignStmt.ungueltig "$M"'
  let x: int64 := 1;
  x := 2; return x; }' 3 "assignment to let/co binding"
lauf ReturnStmt.gueltig "$M"' return 42; }' "" 42

lauf Param.gueltig 'fn f(x: int64): int64 { return x; }
'"$M"' return f(4); }' "" 4
abw Param.ungueltig 'fn f(x: Foo): int64 { return 0; }
'"$M"' return 0; }' 1 "unknown param type"
# #3572: die Meldung nennt den Typ (Spalte: offener Rest, sema kennt keine Quelltextspalte).
if grep -q "unknown param type 'Foo'" "$TMP/c.log"; then ok Param.diagnose
else no Param.diagnose "Meldung ohne Typname: $(tail -n1 "$TMP/c.log")"; fi

# --- 20.0 Rueckgabepfad ---------------------------------------------------
abw 20.0.ohne-return 'fn f(): int64 {
}
fn main(): int64 { return f(); }' 1 "Funktion ohne return"
lauf 20.0.alle-zweige-enden 'fn f(x: int64): int64 { if x > 0 { return 1; } else { return 2; } }
fn main(): int64 { return f(0); }' "" 2
abw 20.0.ein-zweig-offen 'fn f(x: int64): int64 { if x > 0 { return 1; } }
fn main(): int64 { return f(0); }' 1 "return"
lauf 20.0.endlosschleife 'fn f(): int64 { while true { return 3; } }
fn main(): int64 { return f(); }' "" 3

# --- 20.1 Bekannte Abweichungen (Vorrang: Parser nimmt an, spaeter gedeutet)
lauf 20.1.adressoperator.gegen "$M"'
  var z: int64 := alloc(8) as int64; poke64(z, 5); return peek64(z); }' "" 5
abw 20.1.adressoperator "$M"'
  var x: int64 := 1; var p: int64 := &x; return 0; }' 2 "expected expression"
lauf 20.1.strukturliteral.gegen 'type P = struct { t: int64; };
'"$M"'
  var p: P; p.t := 1; return p.t; }' "" 1
abw 20.1.strukturliteral 'type P = struct { t: int64; };
'"$M"'
  var p: P := P { t: 1 }; return 0; }' 3 "expected expression"
bekannt 20.1.indizierter-aufruf 'fn g(a: int64): int64 { return a + 1; }
'"$M"'
  var h: int64[1]; h[0] := g as int64; return h[0](1); }' "2:" "laut 20.1 abgewiesen (heute: der Aufruf laeuft)"
lauf 20.1.static-feld.gegen 'type A = class { static fn v(): int64 { return 6; } };
'"$M"' return A.v(); }' "" 6
abw 20.1.static-feld 'type A = class { static v: int64; };
'"$M"' return 0; }' 1 "statische Felder"
lauf 20.1.tupel-geklammert.gegen 'fn z(): (int64, int64) { return (1, 2); }
'"$M"'
  var a, b := z(); return a * 10 + b; }' "" 12
abw 20.1.tupel-geklammert 'fn z(): (int64, int64) { return (1, 2); }
'"$M"'
  var (a, b) := z(); return 0; }' 3 "expected IDENT"
lauf 20.1.tupel-drei.gegen 'fn z(): (int64, int64) { return (3, 4); }
'"$M"'
  var a, b := z(); return a * 10 + b; }' "" 34
abw 20.1.tupel-drei 'fn z(): (int64, int64, int64) { return (1, 2, 3); }
'"$M"' return 0; }' 1 "mehr als zwei Elementen"
lauf 20.1.set.gegen "$M"'
  var s: Map<int64, int64>; s[1] := 8; return s[1]; }' "" 8
abw 20.1.set "$M"'
  var s: Set<int64>; return 0; }' 2 "unknown type"
lauf 20.1.doppelte-mitglieder.gegen 'type A = class { v: int64; };
type B = class { v: int64; };
'"$M"'
  var b: B := new B(); b.v := 7; return b.v; }' "" 7
abw 20.1.doppelte-mitglieder 'type A = class {
  v: int64;
  v: int64;
};
'"$M"' return 0; }' 3 "Feld 'v' ist in A bereits deklariert"
lauf 20.1.const-zuweisung.gegen 'con K: int64 := 9;
'"$M"' return K; }' "" 9
abw 20.1.const-zuweisung 'con K: int64 := 1;
'"$M"'
  K := 2; return 0; }' 3 "assignment to con constant"
lauf 20.1.konstanter-index.gegen "$M"'
  var a: int64[2]; a[1] := 2; return a[1]; }' "" 2
abw 20.1.konstanter-index "$M"'
  var a: int64[2]; a[2] := 1; return 0; }' 2 "Index liegt ausserhalb"
lauf 20.1.enum-werte 'enum E { A = 5, B, C };
'"$M"'
  PrintLn(E.B); PrintLn(E.C); return 0; }' "6
7" 0
lauf 20.1.in-bereich "$M"'
  if 3 in 1..3 { PrintLn("ja"); } if !(4 in 1..3) { PrintLn("nein"); } return 0; }' "ja
nein" 0
lauf 20.1.in-menge-pchar "$M"'
  var l: pchar := "DE"; if l in {"DE", "AT"} { PrintLn("ja"); } return 0; }' "ja" 0
lauf 20.1.schmale-breite "$M"'
  var a: uint8 := 260; var b: int8 := 200; PrintLn(a); PrintLn(b); return 0; }' "4
-56" 0
lauf 20.1.rotation-64 "$M"'
  var a: uint8 := 128; PrintLn(a <<< 1); return 0; }' "256" 0
lauf 20.1.schleifenvariable "$M"'
  var i: int64 := 9; for i in 1..2 { } PrintLn(i); return 0; }' "9" 0
lauf 20.1.benannte-argumente 'fn w(n: int64): int64 { PrintLn(n); return n; }
fn F(a: int64, b: int64) { PrintLn(a * 10 + b); }
'"$M"'
  F(b: w(2), a: w(1)); return 0; }' "1
2
12" 0

# --- weitere Regeln -------------------------------------------------------
lauf ConstDecl.gueltig 'con K: int64 := 2 + 3 * 4;
'"$M"'
  PrintLn(K); return 0; }' "14" 0
abw ConstDecl.ungueltig 'fn g(): int64 { return 1; }
con K: int64 := g();
'"$M"' return 0; }' 2 "not allowed in const expression"
lauf EnumDecl.gueltig 'enum E { A, B, C };
'"$M"'
  PrintLn(E.C); return 0; }' "2" 0
lauf FnDecl.gueltig 'fn add(a: int64, b: int64 = 2): int64 { return a + b; }
'"$M"'
  PrintLn(add(1)); PrintLn(add(1, 5)); return 0; }' "3
6" 0
lauf ArgList.gueltig 'fn add(a: int64, b: int64): int64 { return a + b; }
'"$M"'
  return add(1, 2); }' "" 3
abw ArgList.ungueltig 'fn add(a: int64, b: int64): int64 { return a + b; }
'"$M"'
  return add(1); }' 3 "falsche Argument-Anzahl"
lauf LambdaExpr.gueltig "$M"'
  var f := fn(a: int64): int64 { return a * 2; }; PrintLn(f(4)); return 0; }' "8" 0
lauf ClassDef.gueltig 'type A = class { v: int64; fn get(): int64 { return self.v; } };
'"$M"'
  var a: A := new A(); a.v := 5; PrintLn(a.get()); return 0; }' "5" 0
lauf StructDef.gueltig 'type P = struct { t: int64; u: int64; };
'"$M"'
  var p: P; p.t := 3; PrintLn(p.t + p.u); return 0; }' "3" 0
lauf MatchStmt.gueltig "$M"'
  var x: int64 := 2; match x { case 1 => { PrintLn("a"); } case 2 => { PrintLn("b"); } case _ => { PrintLn("c"); } } return 0; }' "b" 0
lauf RangeClause.grenz 'type R = int64 range 1..3;
'"$M"'
  var r: R := 3; PrintLn(r); return 0; }' "3" 0
abw RangeClause.ungueltig 'type R = int64 range 1..3;
'"$M"'
  var r: R := 4; return 0; }' 3 "ausserhalb des Bereichs"
lauf Ident.gueltig "$M"'
  var _a9: int64 := 1; PrintLn(_a9); return 0; }' "1" 0
abw Ident.ungueltig "$M"'
  var while: int64 := 1; return 0; }' 2 "reserved word 'while'"
lauf HexLiteral.gueltig "$M"'
  PrintLn(0x1F); PrintLn($10); return 0; }' "31
16" 0
lauf BinaryLiteral.gueltig "$M"'
  PrintLn(0b101); return 0; }' "5" 0
bekannt BinaryLiteral.grenz "$M"'
  PrintLn(%11); return 0; }' "c1:" "3 (Grammatik nennt % als Praefix)"
lauf OctalLiteral.gueltig "$M"'
  PrintLn(0o17); return 0; }' "15" 0
bekannt OctalLiteral.grenz "$M"'
  PrintLn(&10); return 0; }' "c1:" "8 (Grammatik nennt & als Praefix)"
lauf DecimalLiteral.gueltig "$M"'
  PrintLn(1_000_000); return 0; }' "1000000" 0
lauf EscapeSequence.gueltig "$M"'
  PrintLn("a\tb\\c"); return 0; }' 'a	b\c' 0

# --- Konstanten: Zyklen (#3537) --------------------------------------------
# Zyklen werden gemeldet (vorher rc 0 mit einem Wert aus halber Rechnung);
# kreisfreie Vorwaerts- und Mehrfachbezuege bleiben gueltig.
abw Konst.zyklus "con A: int64 := B + 1;
con B: int64 := A + 1;
fn main(): int64 { return A; }" 1 "zyklische Konstante"
abw Konst.selbstbezug "con A: int64 := A + 1;
fn main(): int64 { return A; }" 1 "zyklische Konstante"
abw Konst.dreiring "con A: int64 := B; con B: int64 := C; con C: int64 := A;
fn main(): int64 { return A; }" 1 "zyklische Konstante"
lauf Konst.vorwaerts "con A: int64 := B; con B: int64 := C; con C: int64 := 5;
fn main(): int64 { PrintLn(A); return 0; }" "5" 0

# --- sizeof eingebauter Typen (#3574) -------------------------------------
# sizeof(int32) ist die Feldbreite im Layout (4), nicht der Vorgabewert 8;
# @if und Laufzeit rechnen dieselbe Zahl. Ein unbekannter Name ist laut.
lauf Sizeof.primitiv-laufzeit "$M"'
  return sizeof(int32) + sizeof(int16) * 10 + sizeof(uint8) * 100; }' "" 124
lauf Sizeof.primitiv-if '@if(sizeof(int32) == 4) { con W: int64 := 1; } @else { con W: int64 := 2; }
'"$M"' return W; }' "" 1
abw Sizeof.unbekannt '@if(sizeof(Foo) == 8) { con W: int64 := 1; }
fn main(): int64 { return 0; }' 1 "sizeof eines unbekannten Typs"

# --- x as bool (#3567): (x != 0) fuer jede Ganzzahlbreite -----------------
lauf CastExpr.bool-ganzzahl "$M"'
  var a: int64 := 256; var c: uint64 := 4294967296; var d: int64 := 0 - 1;
  var n8: int8 := 4; var n32: int32 := 0; var z: int64 := 0;
  PrintLn((2 as bool) as int64); PrintLn((a as bool) as int64); PrintLn((c as bool) as int64);
  PrintLn((d as bool) as int64); PrintLn((n8 as bool) as int64); PrintLn((n32 as bool) as int64);
  PrintLn((z as bool) as int64); return 0; }' "1
1
1
1
1
0
0" 0
lauf CastExpr.bool-konst 'con K: int64 := (2 as bool) as int64;
'"$M"' PrintLn(K); return 0; }' "1" 0

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
