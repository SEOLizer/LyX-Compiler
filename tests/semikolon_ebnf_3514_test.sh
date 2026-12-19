#!/usr/bin/env bash
# tests/semikolon_ebnf_3514_test.sh -- #3514: ebnf.md sagt je Anweisungs- und
# Deklarationsart, wo `;` wahlfrei ist (`[ ";" ]`) und wo es Pflicht ist
# (Abschnitt 12.0, 20.1). Dieser Test misst beides am Compiler; `§` steht fuer die
# geprueft Stelle. Wird eine Seite rot, stimmt die Grammatik nicht mehr.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
EBNF=${EBNF:-$ROOT/docs/ebnf.md}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
lauf() {  # $1 = Quelle mit §, $2 = ";" oder ""; Ausgabe: stdout des Programms
    printf '%b' "${1//§/$2}" > "$T/p.lyx"
    rm -f "$T/p"
    timeout 60 "$LYXC" "$T/p.lyx" --std-path="$ROOT" -o "$T/p" >"$T/log" 2>&1 || return 1
    timeout 10 "$T/p"
}
wahlfrei() {  # $1 = Art, $2 = erwartete Ausgabe, $3 = Quelle
    local s a
    for s in ";" ""; do
        if a=$(lauf "$3" "$s") && [ "$a" = "$2" ]; then ok; else nok "$1 mit '$s'" "$a $(grep -m1 rror "$T/log")"; fi
    done
}
schluckt() {  # wie pflicht: die Folgedeklaration geht verloren, der Fehler kommt erst beim Nutzen
    pflicht "$@"
}
pflicht() {  # $1 = Art, $2 = erwartete Ausgabe mit `;`, $3 = Quelle
    local a
    if a=$(lauf "$3" ";") && [ "$a" = "$2" ]; then ok; else nok "$1 mit ';'" "$a $(grep -m1 rror "$T/log")"; fi
    if lauf "$3" "" >/dev/null || ! grep -q 'rror' "$T/log"; then nok "$1 ohne ';' nicht abgewiesen"; else ok; fi
}
wahlfrei import 'ok' 'unit main;\nimport std.io§\nfn main(): int64 { PrintStr("ok"); return 0; }\n'
wahlfrei con_top '5' 'unit main;\nimport std.io;\ncon A: int64 := 5§\nfn main(): int64 {\nPrintInt(A);\n  return 0;\n}\n'
wahlfrei con_lokal '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\ncon A: int64 := 5§\n PrintInt(A);\n  return 0;\n}\n'
wahlfrei var_top '5' 'unit main;\nimport std.io;\nvar g: int64 := 5§\nfn main(): int64 {\nPrintInt(g);\n  return 0;\n}\n'
wahlfrei var_lokal '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64 := 5§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei var_ohne_init '0' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei let '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nlet a: int64 := 5§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei co '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nco a: int64 := 5§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei tupel '3' 'unit main;\nimport std.io;\nfn p(): (int64, int64) { return (1, 2); }\nfn main(): int64 {\nvar a, b := p()§\n PrintInt(a + b);\n  return 0;\n}\n'
wahlfrei typ_alias '3' 'unit main;\nimport std.io;\ntype T = int64§\nfn main(): int64 {\nvar a: T := 3; PrintInt(a);\n  return 0;\n}\n'
wahlfrei typ_range '3' 'unit main;\nimport std.io;\ntype T = int64 range 0..9§\nfn main(): int64 {\nvar a: T := 3; PrintInt(a);\n  return 0;\n}\n'
wahlfrei typ_struct '3' 'unit main;\nimport std.io;\ntype S = struct { a: int64; }§\nfn main(): int64 {\nvar s: S; s.a := 3; PrintInt(s.a);\n  return 0;\n}\n'
wahlfrei typ_class '3' 'unit main;\nimport std.io;\ntype C = class { a: int64; }§\nfn main(): int64 {\nvar c: C := new C(); c.a := 3; PrintInt(c.a);\n  return 0;\n}\n'
wahlfrei typ_iface '7' 'unit main;\nimport std.io;\ntype I = interface { fn F(): int64; }§\ntype C = class implements I { pub fn F(): int64 { return 7; } };\nfn main(): int64 {\nvar c: C := new C(); PrintInt(c.F());\n  return 0;\n}\n'
wahlfrei enum '1' 'unit main;\nimport std.io;\nenum E { X, Y }§\nfn main(): int64 {\nPrintInt(E.Y);\n  return 0;\n}\n'
wahlfrei struct_feld '3' 'unit main;\nimport std.io;\ntype S = struct { a: int64§ b: int64; };\nfn main(): int64 {\nvar s: S; s.a := 1; s.b := 2; PrintInt(s.a + s.b);\n  return 0;\n}\n'
wahlfrei packed_feld '3' 'unit main;\nimport std.io;\ntype S = packed struct { a: int32§ b: int32; };\nfn main(): int64 {\nvar s: S; s.a := 1; s.b := 2; PrintInt(s.a + s.b);\n  return 0;\n}\n'
wahlfrei klassen_feld '3' 'unit main;\nimport std.io;\ntype C = class { a: int64§ b: int64; };\nfn main(): int64 {\nvar c: C := new C(); c.a := 1; c.b := 2; PrintInt(c.a + c.b);\n  return 0;\n}\n'
wahlfrei iface_sig '3' 'unit main;\nimport std.io;\ntype I = interface { fn F(): int64§ fn G(): int64; };\ntype C = class implements I { pub fn F(): int64 { return 1; } pub fn G(): int64 { return 2; } };\nfn main(): int64 {\nvar c: C := new C(); PrintInt(c.F() + c.G());\n  return 0;\n}\n'
wahlfrei abstr_meth '4' 'unit main;\nimport std.io;\ntype B = abstract class { abstract fn F(): int64§ };\ntype C = class extends B { override fn F(): int64 { return 4; } };\nfn main(): int64 {\nvar c: C := new C(); PrintInt(c.F());\n  return 0;\n}\n'
wahlfrei extern_data '9' 'unit main;\nimport std.io;\nextern "C" sym: int64§\nfn h(): int64 { return 9; }\nfn main(): int64 {\nPrintInt(h());\n  return 0;\n}\n'
pflicht dim '1' 'unit main;\nimport std.io;\ndim Laenge§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
pflicht utype '1' 'unit main;\nimport std.io;\ndim Laenge;\nutype m: Laenge = 1§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei io_check_top '1' 'unit main;\nimport std.io;\n@io_check(true)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei overflow_top '1' 'unit main;\nimport std.io;\n@overflow_check(true)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei bounds_top '1' 'unit main;\nimport std.io;\n@bounds_check(true)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei debug_top '1' 'unit main;\nimport std.io;\n@debug_info(true)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei opt_top '1' 'unit main;\nimport std.io;\n@optimization_level(1)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei io_check_stmt '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\n@io_check(true)§\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei overflow_stmt '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\n@overflow_check(true)§\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei assign '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64 := 0; a := 5§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei plusplus '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64 := 0; a++§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei minusminus '-1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64 := 0; a--§\n PrintInt(a);\n  return 0;\n}\n'
wahlfrei verbund '5' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar a: int64 := 0; a += 5§\n PrintInt(a);\n  return 0;\n}\n'
pflicht for_c_1 '012' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nfor i := 0§ i < 3; i++ { PrintInt(i); }\n  return 0;\n}\n'
pflicht for_c_2 '012' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nfor i := 0; i < 3§ i++ { PrintInt(i); }\n  return 0;\n}\n'
wahlfrei repeat '3' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar i: int64 := 0; repeat { i++; } until (i > 2)§\n PrintInt(i);\n  return 0;\n}\n'
wahlfrei return_wert '3' 'unit main;\nimport std.io;\nfn h(): int64 { return 3§ }\nfn main(): int64 {\nPrintInt(h());\n  return 0;\n}\n'
wahlfrei return_leer '1' 'unit main;\nimport std.io;\nfn h() { return§ }\nfn main(): int64 {\nh(); PrintInt(1);\n  return 0;\n}\n'
wahlfrei break '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nwhile (true) { break§ }\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei continue '2' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar i: int64 := 0; while (i < 2) { i++; continue§ }\n PrintInt(i);\n  return 0;\n}\n'
wahlfrei throw '4' 'unit main;\nimport std.io;\n\nfn main(): int64 {\ntry { throw 4§ } catch (e: int64) { PrintInt(e); }\n  return 0;\n}\n'
wahlfrei ausdruck '12' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nPrintInt(1)§\n PrintInt(2);\n  return 0;\n}\n'
wahlfrei discard '1' 'unit main;\nimport std.io;\nfn h(): int64 { return 1; }\nfn main(): int64 {\ndiscard h()§\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei extern_fn '9' 'unit main;\nimport std.io;\n@cap(sys.proc.info)\nextern fn getpid(): int64 link "libc.so.6"§\nfn h(): int64 { return 9; }\nfn main(): int64 {\nPrintInt(h());\n  return 0;\n}\n'
wahlfrei unit_con '5' 'unit main§\ncon A: int64 := 5;\nfn main(): int64 { PrintInt(A); return 0; }\n'
wahlfrei for_c_schritt '012' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nfor i := 0; i < 3; i++§ { PrintInt(i); }\n  return 0;\n}\n'
wahlfrei match_fall '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nvar i: int64 := 1; match i { case 1 => PrintInt(1)§ case _ => PrintInt(2)§ }\n  return 0;\n}\n'
wahlfrei cpu '1' 'unit main;\nimport std.io;\n@cpu(baseline)§\nfn main(): int64 {\nPrintInt(1);\n  return 0;\n}\n'
wahlfrei energy '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\n@energy(3)§\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei form_member '1' 'unit main;\nform F "x" { widget Button b { text: "a"§ } }\nfn main(): int64 { PrintInt(1); return 0; }\n'
wahlfrei assert '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nassert(1 == 1)§\n PrintInt(1);\n  return 0;\n}\n'
wahlfrei panic '1' 'unit main;\nimport std.io;\n\nfn main(): int64 {\nif (0 == 1) { panic("x")§ }\n PrintInt(1);\n  return 0;\n}\n'
# `@energy(N)` vor einer Funktion.
wahlfrei energy_top '1' 'unit main;\nimport std.io;\n@energy(3)§\nfn main(): int64 { PrintInt(1); return 0; }\n'
# #3575: Ein Name aus mehreren Teilen ohne `;` ist ein Name; der Rest wird laut
# abgewiesen statt uebergangen (vorher schluckte der Scan `x y z` bis zum `;`).
if lauf 'unit main x y z§\nimport std.io;\nfn main(): int64 { PrintStr("ok"); return 0; }\n' "" >/dev/null 2>&1; then nok "unit main x y z ohne ; angenommen"; else ok; fi
# Die Grammatik selbst: je Regel traegt sie die gemessene Form.
regel() { awk -v n="$1" '$0 ~ "^"n" +=" {f=1} f {l=$0; sub(/ *\(\*.*/,"",l); print l; if (l ~ /;$/ && l !~ /";"$/) exit}' "$EBNF"; }
for r in ImportDecl IoCheckDirective OverflowCheckDirective BoundsCheckDirective DebugInfoDirective \
         OptimizationLevelDirective CpuDirective EnergyAttr ConstDecl VarDecl TupleVarDecl ExternDataDecl \
         TypeDecl StructField PackedField MethodSignature FieldDecl MethodDecl EnumDecl LfdMember \
         MatchCase AssignStmt IncDecStmt CompoundAssignStmt ForCStyleStmt RepeatStmt ThrowStmt ReturnStmt \
         BreakStmt ContinueStmt ExprStmt DiscardStmt UnitDecl ExternFnDecl; do
    regel $r | grep -qF '[ ";" ]' && ok || nok "ebnf $r ohne [ \";\" ]"
done
for r in DimDecl UtypeDecl ForCStyleStmt; do
    regel $r | sed 's/\[ ";" \]//g' | grep -qF '";"' && ok || nok "ebnf $r ohne Pflicht-;"
done
# Ein Zeilenumbruch trennt nicht: ohne `;` geht der Ausdruck weiter.
folge='unit main;\nimport std.io;\nfn main(): int64 {\n var x: int64 := 5§\n -1;\n PrintInt(x); return 0; }\n'
[ "$(lauf "$folge" ";")" = 5 ] && ok || nok "fortsetzung mit ';'"
[ "$(lauf "$folge" "")" = 4 ] && ok || nok "fortsetzung ohne ';'"
# Ist-Zustand eines Defekts: in einer Funktion ohne Rueckgabetyp wird das
# Folgende zum Wert. Weist sema das einmal ab, faellt die zweite Zeile weg.
ret='unit main;\nimport std.io;\nfn h() { return§ PrintInt(8); }\nfn main(): int64 { h(); PrintInt(1); return 0; }\n'
[ "$(lauf "$ret" ";")" = 1 ] && ok || nok "return mit ';'"
[ "$(lauf "$ret" "")" = 81 ] && ok || nok "return ohne ';'"
# Ein `;` allein ist keine Anweisung.
leer='unit main;\nfn main(): int64 {\n var a: int64 := 1;§\n return 0; }\n'
if lauf "$leer" ";" >/dev/null; then nok "leere Anweisung angenommen"; else ok; fi
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
