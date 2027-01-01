# Lyx 1.3.20D — Canonical EBNF Grammar

> Stand 2026-12-31, gegen lyxc 1.3.20D geprueft. Die Keyword-Liste in
> Abschnitt 2.1 wurde Wort fuer Wort gegen den Compiler verifiziert; die
> Typgrammatik in Abschnitt 7 ist um Funktions- und Methodenzeiger ergaenzt,
> und die match-Produktion in Abschnitt 12 entspricht jetzt dem Parser.
> Neu in dieser Fassung: Abschnitt 7 fuehrt die kurze Schreibweise der
> vorzeichenbehafteten Ganzzahltypen (`i8`..`i64`) jetzt auch fuer den
> var-Deklarator, und 20.1 haelt fest, wann Indexzugriffe geprueft werden und
> wo schmale Ganzzahltypen gekuerzt werden.
> Neu: `@formatstring` vor einem Parameter (Abschnitt 6, #3311).
> Bekannte Abweichungen zwischen Grammatik und Compiler stehen in 20.1.

Status: Normativ — verbindliche Fassung. Massgeblich ist ausschliesslich
`ebnf.md` im Compiler-Repository (aurum); Dateien gleichen Namens in anderen
Projekten sind Abschriften und veralten. Wer eine Abweichung zwischen
Grammatik und Compiler meldet, nennt bitte die Versionszeile der Datei, gegen
die er gemessen hat — fuenf Meldungen einer einzigen Runde (#1350, #1353,
#1354, #1356, #1357) stammten aus einer Abschrift des Standes v0.9.3A.
Begleitgrammatik: `lfd-ebnf.md` beschreibt das LFD-DATEIformat, so wie
`std/lfd_parser.lyx` es liest. Das ist ein anderer Leser als der hier
beschriebene: die im Quelltext eingebettete `form`-Deklaration liest
`src/parser.lyx`, und ihre Form steht in Abschnitt 3 als `LfdFormDecl`. Bei
einer Abweichung gilt fuer die SPRACHE diese Datei (#2950).

Target parser: Recursive Descent + Pratt Expression Parser
Scope: Concrete syntax only.

---

# 1. Lexical Grammar

```ebnf
Letter              = "A"…"Z" | "a"…"z" | "_" ;
Digit               = "0"…"9" ;
HexDigit            = Digit | "A"…"F" | "a"…"f" ;
BinaryDigit         = "0" | "1" ;
OctalDigit          = "0"…"7" ;

Ident               = ( Letter | "_" ) { Letter | Digit | "_" } ;

(* Der Unterstrich fehlte hier, obwohl er ueberall verwendet wird -- auch
   fuehrend (`_thrCtl`, `cg_genCall`). Geprueft: `my_var`, `_x` und `x1` sind
   gueltig, `1x` nicht.

   Ein ALLEINSTEHENDER Unterstrich ist dagegen kein gewoehnlicher Ident: der
   Lexer fuehrt ihn als eigenes Token. Er steht nur an zwei Stellen, und
   beide Male als VERWURF -- im Wildcard-Muster eines `match` (Abschnitt 14)
   und in der Zerlegung einer Mehrfachrueckgabe (`var a, _ := f()`, siehe
   VarDecl). `var _: int64 := 5;` wird abgewiesen; dafuer gibt es keine
   Bedeutung. Bis 1.1.3L war er auch in der Zerlegung abgewiesen -- vier
   Testdateien im Bestand benutzten die Schreibweise und uebersetzten
   deshalb nie (#1697). *)

DecimalLiteral      = Digit { Digit | "_" } ;

HexLiteral          = ( "0x" | "0X" | "$" )
                      HexDigit { HexDigit | "_" } ;

BinaryLiteral       = ( "0b" | "0B" | "%" )
                      BinaryDigit { BinaryDigit | "_" } ;

OctalLiteral        = ( "0o" | "0O" | "&" )
                      OctalDigit { OctalDigit | "_" } ;

IntLiteral          = DecimalLiteral
                    | HexLiteral
                    | BinaryLiteral
                    | OctalLiteral ;

(* Hinweise zu den Ganzzahlliteralen (#3538, #3571):

- Wertebereich: Ein Ganzzahlliteral ist hoechstens 2^64-1 (18446744073709551615).
  Darueber meldet der Lexer einen Fehler (rc != 0); der Wert laeuft nicht mehr
  still um. Die Grenze gilt fuer alle Basen: 0x, 0b/%, 0o/&, $ (immer Hex-Praefix) und Dezimal.
- Ein Dezimalliteral ab 2^63 ist ein uint64-Wert. An einem int64-Ziel (Variable,
  Zuweisung, Feld, Parameter einer Funktion derselben Datei, Rueckgabe, PrintInt)
  wird es zu einer negativen Zahl;
  der Compiler warnt dort (#4126). Hex, binaer und oktal sind Bitmuster und bleiben still.
- Praefixe % und &: Die Grammatik nennt sie als Literalpraefixe. Der Lexer
  wertet sie nur dort als Praefix, wo ein Operand beginnen kann (nach
  `(`, `,`, `=`, `return`, einem Operator). Nach einem Operanden sind sie Rest
  bzw. UND: `a %3` ist Rest, `13 &6` ist UND (ergibt 4), `x as int64 &6` ist
  UND. Operanden-Ende sind Bezeichner, Zahl, Zeichenkette, Zeichen, true,
  false, null, `)`, `]`, `}` und die Typworte. *)

FloatLiteral        = Digit { Digit | "_" }
                      "."
                      Digit { Digit | "_" } ;

StringLiteral       = '"'
                      { StringChar | EscapeSequence }
                      '"' ;

StringChar          = ? any Unicode scalar value except '"', '\', CR, LF ? ;

EscapeSequence      = "\\" ( "n" | "r" | "t" | "\\" | '"' | "'" | "0"
                             | "x" HexDigit HexDigit ) ;
(* HexDigit ist in Abschnitt 1 definiert (Zeile 29). Hier stand bis 1.2.61F
   eine zweite, gleichbedeutende Fassung in der Schreibweise `"0".."9"` --
   ein fremder Dialekt: die Legende dieses Dokuments nennt `…` als
   Bereichszeichen, und `..` ist der Bereichsoperator der SPRACHE
   (Abschnitt 7, Abschnitt 14). Eine Erweiterung haette nur eine der beiden
   Stellen getroffen (#2933). *)

BoolLiteral         = "true" | "false" ;
NullLiteral         = "null" ;

Literal             = IntLiteral
                    | FloatLiteral
                    | StringLiteral
                    | BoolLiteral
                    | NullLiteral ;
```

## 1.1 Lexer Disambiguation Rules

```text
The lexer SHALL use longest-match tokenization.

The token "??" SHALL be recognized before "?".

The token "?." SHALL be recognized before "?".

The token "|>" SHALL be recognized before "|".

The token "|~" SHALL be recognized before "|".

The token "?[" SHALL be recognized before "?".            (#2821)

The token "**" SHALL be recognized before "*".            (#2822)
The token "*|" SHALL be recognized before "*".            (#2817)
The token "+|" SHALL be recognized before "+".            (#2817)
The token "-|" SHALL be recognized before "-".            (#2817)

The token "<<<" SHALL be recognized before "<<".          (#2820)
The token ">>>" SHALL be recognized before ">>".          (#2820)

The token "..." SHALL be recognized before "..".
The token ".." SHALL be recognized before ".".

A "." following an integer literal begins a FloatLiteral only if the next character is Digit.
Otherwise "." SHALL be emitted as a Dot token.

Examples:
42.0        => FloatLiteral
42.toStr()  => IntLiteral "." Ident "(" ")"
42.member   => IntLiteral "." Ident
```

---

# 2. Keywords

## 2.1 Reserved Keywords

Diese 69 Woerter sind reserviert und koennen nicht als Bezeichner
verwendet werden. Die Liste ist gegen den Compiler geprueft: jedes Wort wurde
als Parametername eingesetzt und muss einen Fehler ausloesen
(`tests/ebnf_schluesselwoerter_2950_2952_test.sh` fuehrt die Messung bei jedem
Lauf aus, in beide Richtungen).

```text
abstract and array as assert
between break case catch class
co con continue default dim
dispose do downto else enum
extends extern false finally fn
for if implements import in
interface is let Map match
new not null or overlaps
override
panic parallel pool private protected
pub public repeat return RingBuffer
self Set signal static struct
super switch throw to true
try type unit until utype
var virtual while
```

Zwei Sonderfaelle:

- `self` steht nicht in der Keyword-Tabelle des Lexers, sondern wird im Parser
  gesondert behandelt (`src/parser.lyx`) — reserviert ist es dennoch.
- `char` steht umgekehrt in der Keyword-Tabelle, laesst sich aber als Bezeichner
  verwenden: es ist ein Typname, kein reserviertes Wort.

Fruehere Fassungen dieses Dokuments fuehrten ausserdem `Self`, `flat`, `packed`,
`check` und `limit` als reserviert. Das trifft nicht zu; alle fuenf sind als
Bezeichner verwendbar.

`where` stand bis 1.2.62D hier und ist mit #2952 zurueckgebaut: reserviertes
Wort, Parserzweig, Knoten und sema-Behandlung waren vorhanden, Codegen nicht,
und von sieben gemessenen Typpositionen war keine erreichbar. Ein reserviertes
Wort mit halber Umsetzung kostet den Bezeichner und sieht wie eine Eigenschaft
aus. `where` und `value` sind jetzt gewoehnliche Bezeichner (gemessen:
`fn pruef(where: int64, value: int64)` uebersetzt und rechnet). Wer
Verfeinerungstypen bauen will, findet in #2952 die sieben gemessenen Positionen
und die Nachweisbedingung.

`between` (#2810) und `overlaps` (#2812) kamen mit T1 dazu und sind HARTE
Schluesselwoerter: beide stehen an einer Infixstelle, an der ein Bezeichner
sonst der linke Operand eines Aufrufs oder ein Typname sein koennte. Geprueft
wurde vorher, dass kein Wort im Baum als Bezeichner vorkommt (`grep` ueber
`src/**` und `std/**`: nur eine Fehlermeldung ueber ueberlappende Felder
enthaelt das Wort, kein Name). `step` (#2832) wurde dagegen bewusst WEICH
gehalten -- es ist im Baum ein gutes Dutzend Mal ein gewoehnlicher Name
(`std/nn.lyx`, `std/grid.lyx`, `std/complex.lyx`), ein hartes Schluesselwort
haette die alle gebrochen.

Die Zahl in der Einleitung lautete bis dahin 70 und stimmte auch vorher nicht
mit der Liste (68 Woerter) ueberein; sie wird jetzt mitgemessen.

## 2.2 Soft Keywords

Weiche Schluesselwoerter sind **Bezeichner**, die der Parser an einer
bestimmten Stelle im Satzbau am TEXT erkennt. Ueberall sonst sind sie
gewoehnliche Namen. Dies ist die einzige Liste; sie nennt je Wort die
Bedingung, unter der es Syntax ist — ohne die Bedingung ist eine solche Liste
nicht benutzbar.

| Wort | wird Syntax, wenn | Stelle im Parser |
|---|---|---|
| `property` | im Klassenrumpf, gefolgt von einem Bezeichner (#4056); `property: T;` bleibt ein Feld | Klassenzweig, `_isSoftKw(cur, "property") && TokKind(cur+1) == TK_IDENT` |
| `read`, `write` | in einer `property`-Deklaration hinter dem Typ (#4056) | `_parsePropertyDecl` |
| `asm` | in Anweisungsposition und das naechste Token ist `{` | `ParseStmt`, `_isSoftKw(… "asm") && Peek2() == TK_LBRACE` |
| `delete` | in Anweisungsposition, gefolgt von einem Bezeichner und `[` (#2831) | `ParseStmt`, `_isSoftKw(… "delete") && TokKind(cur+1) == TK_IDENT && TokKind(cur+2) == TK_LBRACK` |
| `defer` | in Anweisungsposition, gefolgt von etwas, das eine Anweisung beginnen kann | `ParseStmt` |
| `discard` | in Anweisungsposition, gefolgt von einem Bezeichner, `super` oder `new` (#3436, #3484) | `ParseStmt`, `_isSoftKw(… "discard") && TokKind(cur+1)` in `TK_IDENT`, `TK_SUPER`, `TK_NEW` |
| `limit` | am Kopf einer Schleife vor dem Rumpf (bei `repeat` hinter `until (…)`) und gefolgt von `(` | `_isSoftKw(… "limit") && TokKind(cur+1) == TK_LPAREN` |
| `exhausted` | unmittelbar hinter einer Schleife und gefolgt von `{` (#3201) | `_isSoftKw(… "exhausted") && TokKind(cur+1) == TK_LBRACE` |
| `range` | hinter `in` in einem `for`, sowie in `dim`/`utype` vor `LO..HI` | `Check(TK_IN) && _isSoftKw(cur+1, "range")` |
| `step` | unmittelbar hinter der oberen Grenze einer Zaehlschleife und vor `do`/`{` (#2832) | `_parseSchrittweite`, `_isSoftKw(cur, "step")` |
| `wraps` | wie `range`, in `dim`/`utype` vor `LO..HI`; setzt zusaetzlich Umlauf | `_isSoftKw(… "wraps")` |
| `saturates` | in `utype` vor `LO..HI`; klemmt auf die Grenzen | `_isSoftKw(… "saturates")` |
| `num` | in Typposition innerhalb eines Funktionsrumpfs, sofern die Datei keinen eigenen Typ `num` erklaert (#3648; ausserhalb eines Rumpfs Fehler) | `ParseType`, `_numEnde` |
| `f16`, `bf16` | in Typposition (Typname; der Parser liest sie als Bezeichner, sema loest sie auf, #2887) | `sema.ResolveType`, `_strNEq(nm, nl, "f16", 3)` |
| `form` | als **erstes** Token einer Top-Level-Deklaration | `parseDecl`, `k == TK_IDENT && _tokTextEq(… "form")` |
| `widget` | als erstes Token eines Elements im Rumpf von `form` oder `layout` | `_parseLfdForm` / `_parseLfdLayout` |
| `layout` | ebenso | ebenso |

`char` ist ein **eigener Fall** und gehoert nicht in diese Tabelle: es steht in
der Keyword-Tabelle des Lexers (`_lexLookupKw`), kommt also als eigenes Token
an und ist trotzdem an Bezeichnerstellen zulaessig — es ist ein Typname, kein
reserviertes Wort (gemessen: `fn f(char: int64)` uebersetzt). Es ist damit das
einzige Wort, das im Lexer steht und dennoch Bezeichner sein darf.

Alle uebrigen weichen Woerter stehen **nicht** in der Lexertabelle; sie kommen
als `Ident` an und werden erst im Parser am Text erkannt (`_isSoftKw` bzw.
`_tokTextEq`). Wer ein neues weiches Wort aufnehmen will, aendert also den
**Parser** an der Stelle, an der es wirken soll, nicht die Lexertabelle.

Ein Kommentar in Abschnitt 22 fuehrte bis 1.2.62D eine zweite, laengere Liste
mit zwanzig Woertern und der Begruendung „der Lexer kennt sie". Beides war
falsch: von den zwanzig steht genau eines (`char`) in der Lexertabelle, und
zehn (`end`, `from`, `key`, `loop`, `next`, `of`, `start`, `step`, `then`,
`value`) kommen im ganzen Compilerquellbaum an keiner Stelle vor — sie sind
gewoehnliche Bezeichner ohne jede syntaktische Rolle und waren nie weiche
Schluesselwoerter. `exit` ist der Name eines Builtins, keine Syntax. Dieselbe
Lage wie bei zwei Aufzaehlungen derselben Sache: die prominentere war die
schlechtere (#2951).

Soft keywords are tokenized as identifiers and interpreted contextually by the
parser.

Hinweis zur Geschichte: `layout` und `widget` waren bis 1.1.6C harte
Schluesselwoerter und sperrten damit zwei Bezeichner, die in einer
Oberflaechenbibliothek naheliegen (#1745). `limit` wurde vor #1103 ueberall
erkannt. `defer` lief in einem inneren Block lange am Funktionsende statt am
Blockende (#1006, samt Argument-Zeitpunkt #1030), und `range(N)` erzeugte gar
keinen Code (#1007). Alles behoben.

```text
"defer" is recognized as DeferStmt only when an identifier token with text "defer"
appears in statement position and is followed by a token sequence that can start a Statement.

Otherwise, "defer" remains a normal identifier.
```

Ein weiches Wort kann mit einem Bezeichner desselben Namens zusammentreffen.
Der Parser entscheidet dann nach der Bedingung oben, nicht nach der
Deklaration: in einem Rumpf mit `var defer: int64` ist `defer { … }` weiter
eine DeferStmt, und `defer;` ist ein Lesezugriff auf die Variable.

---

# 3. Program Structure

```ebnf
Program             = { ModuleDocAttr } [ UnitDecl ] [ ForbidAttr ] { TopDecl } EOF ;
(* #3667: ForbidAttr (Abschnitt 22) steht nach UnitDecl, vor dem ersten
   ImportDecl und der ersten anderen TopDecl, hoechstens einmal je Datei. *)

UnitDecl            = [ IntegrityAttr ] "unit" [ DotPath ] [ ";" ] ;
(* #3575: Das `;` ist optional (#3514). Der Name endet mit dem letzten
   Bezeichner, der Parser liest danach keinen weiteren Code mehr ein. *)

DotPath             = Ident { "." Ident } ;

TopDecl             = ImportDecl
                    | ConstDecl
                    | VarDecl
                    | [ Visibility ] StaticDecl
                    | ResourceDecl
                    | FnDecl
                    | ExternFnDecl
                    | ExternDataDecl
                    | TypeDecl
                    | EnumDecl
                    | DimDecl
                    | UtypeDecl
                    | LfdFormDecl
                    | ModuleDocAttr
                    | NumericDirective
                    | Directive ;

(* #3577: `static` als Modul- und Anweisungsvariable (WP-BC-60). Ohne Typ
   ist der Wert der Ausdruck; `=` steht gleichwertig neben `:=`. Das Wort
   `wraps` nach dem Typ ist ein weiches Schluesselwort (Abschnitt 2.2). Am
   Feld ist `static` NICHT erlaubt (Abschnitt 20.1).

   #4134: In einem Funktionsrumpf hat `static` EINEN Platz je Deklaration
   (auch in Methoden und generischen Funktionen) und behaelt seinen Wert
   ueber die Aufrufe. Der Anfangswert wird einmal beim Programmstart
   ausgewertet, nicht beim ersten Aufruf; lokale Variablen und Parameter darf
   er nicht verwenden. Ohne Typ ist nur ein Literal oder `new K()` erlaubt. *)
StaticDecl          = "static" Ident
                      [ ":" Type [ "wraps" ] ]
                      [ ( ":=" | "=" ) Expr ]
                      [ ";" ] ;

(* #3577: `@resource("name", "pfad");` auf Modulebene (#1961 Stufe 2). Fehlt
   die Datei, meldet der Uebersetzer `@resource: Datei nicht lesbar`. *)
ResourceDecl        = "@resource" "(" StringLiteral "," StringLiteral ")"
                      [ ";" ] ;

ImportDecl          = "import" ImportItem { "," ImportItem } [ ";" ] ;

ImportItem          = DotPath
                      [ "as" Ident ]
                      [ "grant"    "[" CapabilityList "]" ]
                      [ "restrict" "[" CapabilityList "]" ] ;

(* #2833: qualifizierter Zugriff ueber den Modulnamen. Die beiden `:` stehen
   ohne Zwischenraum. Der letzte Ident ist das Symbol, davor steht der Alias,
   der volle Punktpfad (mit `::` statt `.`) oder dessen letztes Segment.
   Aufloesung und Kollisionsregeln: Abschnitt 20.1. *)
ModulQualifier      = Ident "::" { Ident "::" } ;

(* WP-BC-41 / #2950: Eine form-Deklaration steht am Programmanfang einer
   gewoehnlichen .lyx-Datei und uebersetzt; bis 1.2.62D kam "form" in keiner
   Produktion dieser Datei vor, nur zweimal in Prosa. "form" ist ein weiches
   Schluesselwort (Abschnitt 2.2) und wird nur als erstes Token einer
   Top-Level-Deklaration erkannt. *)

LfdFormDecl         = "form" Ident ( StringLiteral | Ident ) "{" { LfdElement } "}" ;

LfdElement          = LfdWidget | LfdLayout ;

LfdWidget           = "widget" Ident Ident "{" { LfdMember } "}" ;

LfdLayout           = "layout" Ident "{" { LfdElement } "}" ;

LfdMember           = [ "signal" ] LfdMemberName ":" LfdValue [ ";" ] ;

LfdMemberName       = Ident | Keyword ;

LfdValue            = StringLiteral | IntLiteral | Ident ;

(* Der Layoutname wird auf vier Arten abgebildet: "Horizontal", "Grid",
   "Form", alles andere "Vertical" (_parseLfdLayout). Der Titel darf auch ein
   Bezeichner sein, nicht nur eine Zeichenkette.

   #2950: Das ist NICHT die Grammatik aus `lfd-ebnf.md`. Es gibt zwei
   LFD-Leser, und sie lesen verschiedene Sprachen: `std/lfd_parser.lyx` liest
   LFD-DATEIEN (kein Bezeichner je Element, Titel direkt hinter "form",
   kein "signal" — gemessen: "signal" kommt in `std/lfd_parser.lyx` und in
   `lfd-ebnf.md` nullmal vor), waehrend die Produktion hier die im Quelltext
   eingebettete Form beschreibt, die `src/parser.lyx` liest (benannte Widgets,
   "layout V", "signal OnClick: handler"). `lfd-ebnf.md` ist Begleitgrammatik
   fuer das DATEIformat und beschreibt den anderen Leser; normativ fuer die
   Sprache ist diese Datei. Ob die beiden Leser zusammengelegt werden, ist eine
   eigene Frage und nicht Teil von #2950. *)
```

---

# 4. Attributes and Directives

```ebnf
Visibility          = ( "pub" | "public" ) ;

(* #1245: `public` wurde vom Parser schon immer angenommen, war hier aber nicht
   verzeichnet -- bei MemberVisibility stand es bereits. Wer nachschlug, hielt
   `public fn` fuer ungueltig, obwohl es uebersetzt. Kanonisch bleibt `pub`;
   `public` ist die gleichwertige Langform. *)

Directive           = IoCheckDirective
                    | OverflowCheckDirective
                    | BoundsCheckDirective
                    | DebugInfoDirective
                    | OptimizationLevelDirective
                    | CpuDirective ;

(* #2935: CpuDirective stand bis 1.2.61F in keiner Aufzaehlung -- definiert,
   aber nirgends eingehaengt. `Directive` ist die richtige Stelle, weil sie
   sowohl in TopDecl als auch in Statement vorkommt, und genau das nimmt der
   Uebersetzer an (gemessen mit 1.2.61F: `@cpu(avx2)` auf Modulebene und im
   Funktionsrumpf uebersetzen beide, beide ueber _parseAtCpu). Stand
   1.2.61F, seit #2942 ueberholt: Was die
   Direktive im RUMPF bedeuten soll, ist damit noch nicht entschieden: heute
   hebt sie die Stufe programmweit und bis zum Ende der Uebersetzung an, auch
   fuer Funktionen, die nichts zusagen (#2942, am Erzeugnis gemessen). Faellt
   die Entscheidung auf "im Rumpf unzulaessig", ist diese Einhaengung auf
   TopDecl einzuengen. *)

IoCheckDirective            = "@io_check" "(" BoolLiteral ")" [ ";" ] ;
OverflowCheckDirective      = "@overflow_check" "(" BoolLiteral ")" [ ";" ] ;
BoundsCheckDirective        = "@bounds_check" "(" BoolLiteral ")" [ ";" ] ;
DebugInfoDirective          = "@debug_info" "(" BoolLiteral ")" [ ";" ] ;
OptimizationLevelDirective  = "@optimization_level" "(" IntLiteral ")" [ ";" ] ;

FuncAttr            = EnergyAttr
                    | DalAttr
                    | CriticalAttr
                    | WcetAttr
                    | StackLimitAttr
                    | PerformanceAttr
                    | IntegrityAttr
                    | FlightCritAttr
                    | CapabilityAttr
                    | UsesCallerCap
                    | AllowAttr
                    | MustUseAttr
                    | AccuracyAttr
                    | NumericAttr
                    | FpAttr
                    | EffectAttr
                    | FlowSinkAttr
                    | VerifiedAttr
                    | PortableAttr
                    | PreserveAttr
                    | FlowReleaseAttr ;

(* #2894: Freigaben fuer den x86-64-Vektorisierer, Standard ist (false), also
   strikt IEEE 754. Funktionsannotation OHNE ';', nur an freien Funktionen
   mit Rumpf. @fp_reassoc erlaubt, die Summe `s := s + a[i]` (oder a[i]*b[i],
   s: f64) in Teilsummen zu bilden: f64 in 2, f32 in 4 Bahnen (#4029: bei
   step/downto auch f32 nur 2). @fp_contract
   erlaubt, a*b+c bzw. a*b-c mit EINER Rundung zu rechnen (#2895, nur mit
   CPU-Zusage `fma`). Die Zusagen sind Erlaubnisse: arm64/riscv64 nutzen sie
   nicht und rechnen strikt.
   #4030, gemessen (tests/x86_fp_bitgleich_4030_test.sh): x86-64 vektorisiert
   elementweise Schleifen auch ohne Annotation. "Bitgleich" gilt fuer die WERTE
   (auch NaN-Nutzlasten), nicht fuer den Maschinencode. Summen bleiben ohne
   @fp_reassoc skalar; mit ihm darf das Ergebnis anders gerundet sein. Die
   Reduktion gibt es auf allen x86-64-Zielen mit AST-Codegen (Linux, win64,
   macosx64), nicht auf den IR-Zielen (#2875). *)
FpAttr              = ( "@fp_reassoc" | "@fp_contract" ) "(" BoolLiteral ")" ;

EnergyAttr          = "@energy" "(" IntLiteral ")" [ ";" ] ;

(* #2191: Mindest-CPU ab dieser Stelle fuer die folgenden Funktionen des
   Bereichs. Wie @energy eine eigene Anweisung, kein Funktionsattribut: in
   den Attributbits von FuncDecl ist kein Platz mehr. Hebt die Stufe aus
   --target-cpu nur nach OBEN.

   #3285 (Entscheidung): Die Direktive auf oberster Ebene gilt NICHT fuer die
   ganze Datei oder Unit, sondern fuer die Funktionen, die IN DERSELBEN DATEI
   auf sie folgen, bis zur naechsten @cpu-Direktive oder zum Dateiende.
   Funktionen davor bleiben unberuehrt. Sie wirkt ueber keine Dateigrenze:
   weder aus einer Unit in den Importeur noch vom Importeur in die Unit.
   `@cpu(baseline)` beendet den Bereich (es gilt wieder --target-cpu).
   Das beschreibt x86-64. Auf arm64/riscv64 gibt es keinen Funktionsbereich:
   eine Direktive auf oberster Ebene des uebersetzten Hauptmoduls gilt wie
   --target-cpu fuer das ganze Erzeugnis (#3844). Die Direktive einer
   importierten Unit zaehlt dort nicht (#3894): TARGET_HAS_* bleibt auch in
   ihr 0, und ein Builtin, das das Merkmal verlangt, bricht laut ab. Nennt
   sie ein Merkmal des Ziels, das --target-cpu nicht zusagt, meldet der
   Uebersetzer das als Warnung (#4020). Dasselbe gilt fuer eine .lyu:
   --compile-unit wendet die Direktive dort nicht an. *)
CpuDirective        = "@cpu" "(" CpuName { "," CpuName } ")" [ ";" ] ;
CpuName             = CpuLevel | CpuFeature ;
CpuLevel            = "baseline" | "sse4" | "avx2" | "avx512" ;
CpuFeature          = "bmi1" | "bmi2" | "adx" | "fma" | "f16c"
                    | "vpclmulqdq" | "avx512vnni" | "avxvnni" | "gfni" | "amxint8"
                    | "+" Ident ;
(* "+" Ident: die ARM-/RISC-V-Namen aus src/backend/cpu_merkmale.lyx.
   bmi1/bmi2/adx/fma/f16c und die fuenf Namen ab vpclmulqdq stehen nicht zusammen
   mit mehr als einer Stufe. *)

DalAttr             = "@dal" "(" DalLevel ")" ;
DalLevel            = "A" | "B" | "C" | "D" | "E" ;

CriticalAttr        = "@critical" ;

WcetAttr            = "@wcet" "(" IntLiteral ")" ;   (* Iterationen, 1..16777215.
   #3577: nur als Funktions- oder Methodenattribut (FuncAttr). Als Anweisung
   oder vor einer Schleife meldet der Uebersetzer `undefined function 'wcet'`.
   #4033: ein Aufruf ueber einen Funktionszeiger ist nicht nachweisbar --
   Parameter, lokale oder Modulvariable, `o.name()` mit einem Feld `name` mit
   Funktionstyp (in irgendeiner Unit des Laufs) und `tab[i]()`. *)

StackLimitAttr      = "@stack_limit" "(" IntLiteral ")" ;   (* Bytes, 1..16777215 *)

(* #3708/#3711: Informationsfluss (docs/ifc-spezifikation.md). Die drei
   Kennzeichnungen stehen vor `type`-Alias oder `struct`; ein gekennzeichneter
   Alias ist ein eigener Typ (#3709). @flow_sink steht vor einer Funktion,
   Methode oder extern-Deklaration; `data` nennt Parameterindizes ab 0. Ohne
   `--flow` aendert keines der vier das Erzeugnis. *)
FlowLabelAttr       = "@confidential" | "@no_log" | "@local_only" ;
FlowSinkAttr        = "@flow_sink" "(" "kind" ":" ( '"log"' | '"network"' )
                      "," "data" ":" "[" IntLiteral { "," IntLiteral } [ "," ] "]" ")" ;

(* #3721/#3723: Freigabe an einer freien Funktion und Infrastrukturkennzeichen
   an `type`-Alias oder `struct`. Policy, Zwecke und Regionen stehen nicht im
   Quelltext, sondern in --flow-trust (docs/ifc-spezifikation.md). *)
FlowReleaseAttr     = "@declassify" "(" "policy" ":" StringLiteral ")" ;
FlowInfraAttr       = "@personal_data"
                    | "@purpose" "(" StringLiteral ")"
                    | "@storage" "(" ( Ident | StringLiteral ) ")"
                    | "@retention" "(" "days" ":" IntLiteral [ "," "anchor" ":" StringLiteral ] ")" ;

(* #3730: Vertrag an einer freien, geschachtelten Funktion oder Methode mit
   Rumpf. Grenzen sind Ganzzahlliterale von 0 bis 2^63-1. `max_cycles` und
   `target_cycles` schliessen sich aus; `target_cycles` verlangt `evidence`;
   `cycles` in `prefer` verlangt eines der beiden Zeitfelder. `max_stack`,
   `max_heap: 0`, `max_code_size` und `scope` werden am fertigen Code geprueft
   (LYX-PERF-002 verletzt, LYX-PERF-003 Effekt unbekannt; #3731-#3734).
   `max_cycles` endet mit LYX-PERF-004, jeder andere Schluessel mit
   LYX-PERF-001 und dem freischaltenden Issue; jedes Ziel ausser x86-64 Linux
   mit LYX-PERF-001. `variant` waehlt die Uebersetzung der Schleifen (#3738);
   ohne zulaessige Schleife LYX-PERF-005. *)
PerformanceAttr     = "@performance" "(" PerfArg { "," PerfArg } [ "," ] ")" ;
PerfArg             = PerfBound ":" IntLiteral
                    | "scope" ":" ( '"closure"' | '"local"' )
                    | "evidence" ":" ( '"estimate"' | '"measured"' )
                    | "variant" ":" ( '"scalar"' | '"unroll2"' | '"unroll4"' | '"vector"' )
                    | "prefer" ":" "[" PerfMetric { "," PerfMetric } [ "," ] "]" ;
PerfBound           = "max_stack" | "max_heap" | "max_code_size" | "max_rodata"
                    | "max_static" | "target_cycles" | "max_cycles" ;
PerfMetric          = '"cycles"' | '"code_size"' | '"stack"' | '"heap"'
                    | '"rodata"' | '"static"' ;

(* #3755: Effektvertraege, ueber die ganze Aufrufhuelle, am fertigen Code wie
   @performance geprueft. @no_heap ist dieselbe Pruefung wie max_heap: 0.
   @no_network verbietet Socket-Systemaufrufe (network@1); FAIL nur mit einem
   solchen Aufruf im erzeugten Code, sonst UNPROVEN, wenn die Huelle offen ist
   (extern, Funktionszeiger, virtuell, asm, Rekursion, execve, unbekannte
   Systemaufrufnummer) oder nur die Effekttabelle Netz nennt. *)
EffectAttr          = "@no_heap" | "@no_network" ;

(* #3758: Sammelauftrag ueber ein versioniertes Pruefprofil, an Funktionen und
   Methoden. "lyx.effekte@1" stellt @no_heap und @no_network. Ohne benanntes,
   bekanntes Profil LYX-EVID-003. Der Belegbericht fuehrt je ausgeloester
   Pruefung eine Verpflichtung und dazu `verified` (Information, nie PASS). *)
VerifiedAttr        = "@verified" "(" '"lyx.effekte@1"' ")" ;

(* #3761: an Funktionen und Methoden. Jeder Eintrag ist ein ZIELPROFIL
   ("linux-x86_64-sysv-v1", "linux-arm64-aapcs64-v1",
   "linux-riscv64-lp64d-v1" oder die id aus --target-profile); ein blosser
   Architekturname ist LYX-EVID-011. Der Belegbericht fuehrt je Profil eine
   Verpflichtung `portable:<profil>`; Uebersetzen allein ergibt nie PASS,
   unbekannte Profile sind UNSUPPORTED. *)
PortableAttr        = "@portable" "(" "[" StringLiteral { "," StringLiteral } [ "," ] "]" ")" ;

(* #3762: Referenzname fuer den Verhaltensvergleich
   (docs/edp-preserve-behaviour.md). Der Belegbericht fuehrt die Verpflichtung
   `preserve_behaviour`; belegen kann sie nur tools/behaviour_compare.py. *)
PreserveAttr        = "@preserve_behaviour" "(" StringLiteral ")" ;

FlightCritAttr      = "@flight_crit" ;

(* #3436: nur an einer freien Funktion (fn) auf oberster Ebene, vor oder
   nach `pub`. Ein Aufruf, dessen Rueckgabewert verworfen wird, meldet der
   Uebersetzer als Hinweis; `discard f();` schweigt. An Methoden,
   geschachtelten Funktionen, Structs und extern fn ist das Attribut ein
   Fehler. Importierte Funktionen tragen es ueber die Deklaration in der
   .lyu (Flag bit0 der Signatur). *)
MustUseAttr         = "@must_use" ;

(* #3648: numerische Praezision (Epic #3646). Freigegeben sind fuer Programme auf
   x86-64 (#3653-#3657) sowie arm64, riscv64 und lyxos (#3659): `precision
   bits=24|53`, `adaptive` und `fixed width=32`; alles andere (andere Ziele und
   Ausgabeformen, unvertraegliche Attribute, adaptive mit mehr als sechs
   Parametern auf den IR-Zielen) ist NUM005. #3660: importierte Units duerfen
   `num` nutzen; die Unit-Direktive gilt nur in ihrer Unit, die Kommandozeile
   auch fuer Funktionen importierter Units ohne eigenes Profil. #4105:
   --compile-unit (x86-64, arm64, riscv64, lyxos) darf `num` uebersetzen. Die
   `.lyu` vermerkt je Funktion Profil, Herkunft, Vertrag, Ziel, Rundung und
   den Compilerstand (--unit-info). Das Einbinden bricht mit NUM005 ab, wenn
   Compilerstand oder Ziel abweichen oder ein Profil von der Kommandozeile
   stammt und der Lauf ein anderes (oder keines) nennt. --compile-unit weist
   `@integrity(mode: scrubbed)` und ein adaptives `@stack_limit` mit NUM005 ab. #3661:
   Attribute an num-Funktionen: `@wcet` (statische Profile haben keine Schleife; adaptiv braucht N >=
   2 x (Operationen + 4 x Mul/Div)), `@stack_limit` (die
   Laufzeithelfer zaehlen mit), `@flight_crit` und `@dal` (nicht mit adaptive,
   auch nicht als Aufrufziel unter @flight_crit). #4104: `@integrity` (nur
   x86-64): `software_lockstep` rechnet den ganzen num-Rumpf zweimal (Abbruch
   133 bei Abweichung; @wcet adaptiv doppelt), `scrubbed` prueft auch die
   Tabellen der adaptiven Stufen (sie liegen dann im Code). `@redundant var
   x: num` haelt jeden Wert der Variablen dreifach, jedes Lesen stimmt ab (auch
   auf den IR-Zielen); `@redundant(register)` ist NUM005. Lockstep und TMR
   ersetzen keinen Genauigkeitsnachweis, er gilt unveraendert. `@energy` und
   `@critical` bleiben NUM005: hinter ihnen steht keine Pruefung. Fehlendes Profil ist NUM001. Beide nur an einer freien Funktion der
   obersten Ebene, vor oder nach `pub`. `NumericAttr ";"` ist die Direktive der
   Unit und steht vor der ersten Funktion (nicht nach `pub`). Rangfolge
   (#3649): Funktion vor Unit vor Kommandozeile (--numeric-mode,
   --numeric-precision, --numeric-max-precision, --numeric-fixed-width,
   --numeric-fraction-bits), immer das ganze Profil. Unvollstaendige oder
   widerspruechliche Schalter sind NUM001. Weicht eine Funktion oder Unit von
   der Kommandozeile ab, meldet der Lauf die Herkunft; erreicht ein
   CLI-Modus oder eine Unit-Direktive keine Funktion, warnt er. abs und rel: endlich, nichtnegativ, mindestens eines
   positiv; kein Schluessel doppelt. *)
AccuracyAttr        = "@accuracy" "(" AccuracyParam [ "," AccuracyParam ] [ "," ] ")" ;
AccuracyParam       = ( "abs" | "rel" ) ":" ( IntLiteral | FloatLiteral ) ;

NumericAttr         = "@numeric" "(" NumericParam { "," NumericParam } [ "," ] ")" ;
NumericParam        = "mode" ":" ( "precision" | "adaptive" | "fixed" )
                    | ( "bits" | "max_bits" | "width" | "frac" ) ":" IntLiteral ;
(* Je Modus genau diese Schluessel:
   precision: bits = 24 | 53
   adaptive:  bits = 24, max_bits = 53
   fixed:     width = 32, frac = 0..31 *)
NumericDirective    = NumericAttr ";" ;

(* #3651: Rumpf einer num-Funktion (sonst NUM006): freie Funktion der obersten
   Ebene, Rueckgabetyp f64, nur
     "var" Name ":" "num" ":=" NumExpr ";" | Name ":=" NumExpr ";"
   und als letzte Anweisung "return" NumExpr "as" "f64" ";".
   NumExpr: Literal, num-Variable, Parameter "as" "num", unaeres "-", + - * /.
   Parameter in der Rechnung brauchen einen Ganzzahltyp oder einen Bereichstyp
   derselben Unit (sonst NUM004); `wraps` und importierte Typen haben keinen. *)

(* #3653: precision 53 = IEEE binary64, je Grundoperation einmal zur naechsten
   (bei Gleichstand gerade) gerundet; das Programm bricht ab, wenn MXCSR eine
   andere Rundung, FTZ oder DAZ eingestellt hat.
   #3654: fixed 32/F: int32 in Einheiten 2^-F; Eingabe, `*` und `/` runden zur
   naechsten, bei Gleichstand gerade; Ueberlauf und Division durch null brechen
   ab -- auch unter @overflow_check(false).
   #3655: precision 24 = binary32 je Grundoperation einmal gerundet (x86-64:
   addss/subss/mulss/divss; IR-Ziele: binary64-Operation mit sofortigem
   Verengen, fuer diese vier Operationen dasselbe). Die allgemeine Sprache
   rechnet f32-Ketten in binary64 und verengt erst beim Speichern; num nicht.
   #3656/#3657: adaptive rechnet den Ausdruck mit 24 Bit, prueft den
   Kandidaten zur Laufzeit (__lyx_num_pruef) und rechnet bei Ablehnung einmal
   mit 53 Bit aus denselben Eingaben. Besteht auch der nicht, bricht das
   Programm mit `panic: num: NUM_ACCURACY_UNPROVEN` ab; es gibt keine
   ungepruefte Rueckgabe. Die Pruefung bildet ein binary64-Intervall um den
   exakten Wert (Aufweitung um eine ULP statt Umschalten des Rundungsmodus, auf
   allen Zielen gleich; exakte Nullen werden nicht aufgeweitet) und akzeptiert
   E <= A + R*min|y|. Ist der Ausdruck ein Quotient exakter Werte mit einem
   ganzzahligen Teiler unter 2^29, gilt in der ersten Stufe der exakte Resttest
   |b*r - a| <= A*|b| + R*|a|. `__lyx_num_zweit` zaehlt die zweiten Versuche
   (Diagnose). Beim Bau scheitert adaptive (NUM003), wenn fuer eine Eingabe
   beide Stufen den exakten Wert verfehlen. Unmaskierte Gleitkomma-Ausnahmen
   und ein verstellter Rundungsmodus (MXCSR, arm64 FPCR; riscv rundet statisch)
   brechen ab. *)

(* #3652: Nachweis vor der Codeerzeugung. Eine erfolgreiche Rueckgabe erfuellt
   |r - y| <= A + R*|y| (y = exakter Wert). NUM002 Eingabe/Literal passt nicht
   ins Format, NUM003 Gegenbeispiel, NUM004 nicht entscheidbar (keine Aussage
   ueber die Erfuellbarkeit). Bis 200000 Eingaben wird jede gerechnet, darueber
   gilt eine Intervallschranke, sonst Stichproben. --numeric-report gibt
   Profil, Bereich, Toleranz, Nachweisweg, bewiesene Schranke, Messwert und
   Laufzeitpruefungen aus (auf stderr); je @decision(exact)-Stelle zusaetzlich
   eine JSON-Zeile `== decision-report: {...}` (Schema lyx.decision/0.1). *)

(* #3403: Linterwarnungen an der Stelle unterdruecken. Steht vor einer
   Deklaration (Funktion, Methode, verschachtelte Funktion, Variable) ODER vor
   einer Anweisung (if, while, for, Block, ...) und gilt fuer genau diese Stelle
   samt Rumpf. Der Parser nimmt das Attribut nach dem Lexen aus der Tokenfolge:
   es erreicht Baum und .lyu nicht, das Erzeugnis ist mit und ohne bitgleich.
   Ein Name, der mit "W" und einer Ziffer beginnt, aber kein Code W001..W041 ist,
   wird abgewiesen. *)
AllowAttr           = "@allow" "(" LintName { "," LintName } ")" ;
LintName            = "W001" | "W002" | ... | "W041" | "defekt" | "stil" ;

IntegrityAttr       = "@integrity" "(" IntegrityParams ")" ;

IntegrityParams     = IntegrityMode [ "," IntegrityInterval ] ;

IntegrityMode       = "mode" ":"
                      ( "software_lockstep"
                      | "scrubbed"
                      | "hardware_ecc" ) ;

IntegrityInterval   = "interval" ":" IntLiteral ;   (* ms, 1..3600000 *)

(* #1878, seit 1.1.15A: `mode` ist PFLICHT -- `@integrity()` ohne Modus wird
   abgewiesen. `software_lockstep` rechnet den Rueckgabeausdruck zweimal und
   vergleicht vor dem `ret`; `interval` ist dort ein Widerspruch und wird
   abgewiesen. `scrubbed` haengt einen periodischen CRC32-Sweep ueber den
   geladenen Code ein (SIGALRM, Standardintervall 1000 ms). Das Intervall zaehlt
   ab dem Ende eines Durchgangs (einmaliger Zeitgeber, #4013).
   `hardware_ecc` nennt die Grammatik, umgesetzt ist es NICHT: es braucht
   ECC-Speicher und einen Weg an dessen Fehlerzaehler. Der Compiler weist den
   Modus mit dieser Begruendung ab, statt ihn anzunehmen und nichts zu tun. *)

VarAttr             = "@redundant"   (* TMR: drei Kopien + Mehrheitsentscheid, §20.1 *)
                    | "@volatile"
                    | "@align" "(" IntLiteral ")" ;
(* "@align(N) var ..." — Allokations-Alignment (N Bytes) für array/heap-backed Locals.
   LyxOS: über-alloziert + rundet Pointer auf N auf (emitAlloc). Skalare Stack-Locals: n/a. *)

EndianAttr          = "@big_endian"
                    | "@little_endian" ;

ModuleDocAttr       = ( "@description" | "@author" | "@copyright" | "@version" )
                      "(" StringLiteral ")" ;
(* Modulkopf-Angaben vor `unit`/`import`. Rein beschreibend; der Bestand
   benutzt sie durchgaengig (#1099). *)
```

Ein Attributname ausserhalb dieser Mengen ist ein Fehler, ebenso ein
fehlendes, ueberzaehliges oder falsch getipptes Argument (#1099). Welche
Attribute eine Wirkung haben und welche nur vermerkt werden, steht in
Abschnitt 20.1.

Doppelung (#3753): `@performance`, `@stack_limit`, `@wcet`, `@dal`, `@integrity`,
`@energy`, `@capabilities`, `@uses_caller_cap`, `@cap`, `@jni`, `@lifecycle`,
`@operation`, `@confidential`, `@no_log`, `@local_only`, `@flow_sink`,
`@declassify`, `@personal_data`, `@purpose`, `@storage`, `@retention`,
`@no_heap` und `@no_network` stehen
je Deklaration hoechstens einmal (Codes CDC005, LYX-PERF-001, LYX-IFC-001,
sonst LYX-EVID-001). Alle Attribute stehen im Register
`src/frontend/vertraege.lyx`.

Zielpruefung (#3706): Ein Attribut an einer Deklaration, an der es nicht wirkt,
ist ein Fehler (Meldung mit Attribut, Ziel und Zeile). Die Produktionen oben
sagen, wo ein Attribut stehen darf; diese Tabelle schraenkt sie ein.

| Attribut | zulaessiges Ziel |
| --- | --- |
| `@export` `@jni` `@operation` `@lifecycle` `@dal` | freie Funktion |
| `@critical` | freie Funktion, Methode |
| `@fp_reassoc` `@fp_contract` | freie Funktion |
| `@energy` `@stack_limit` | freie und geschachtelte Funktion |
| `@wcet` `@flight_crit` `@performance` `@no_heap` `@no_network` | freie und geschachtelte Funktion, Methode |
| `@integrity` | wie `@wcet`, dazu `unit` (`scrubbed`) |
| `@capabilities` | Funktion, Methode, extern, `type X = class`, `unit`, `import` |
| `@confidential` `@no_log` `@local_only` | `type`-Alias, `struct` |
| `@flow_sink` | Funktion, geschachtelte Funktion, Methode, extern |
| `@declassify` | freie Funktion |
| `@personal_data` `@purpose` `@storage` `@retention` | `type`-Alias, `struct` |
| `@uses_caller_cap` | Funktion, Methode |
| `@cap` | extern |
| `@packed` | `struct` |
| `@little_endian` | `struct`, Feld |
| `@big_endian` | nur `struct`-Feld |
| `@volatile` `@redundant` `@align` | Variable |
| `@description` `@author` `@copyright` `@version` | beschreibend, nicht geprueft |
| `@fastpath` | nur in der Capability-Liste |

`@energy`, `@cpu`, `@io_check`, `@overflow_check`, `@bounds_check`,
`@debug_info` und `@optimization_level` als erstes Attribut auf oberster Ebene
sind eigene Anweisungen und gelten fuer das Folgende. Ausnahme (#4135):
`@energy(N)` ohne `;` unmittelbar vor einer Funktion (auch vor weiteren
Attributen) gilt nur fuer diese Funktion; die Bereichsvorgabe heisst
`@energy(N);`. In einer Attributkette
ist von ihnen nur `@energy` an einer Funktion zulaessig.

In einem `@if`-Block auf oberster Ebene gelten die Attribute wie ausserhalb
(`@dal`, `@stack_limit`, `@wcet`, `@integrity`, `@jni`, `@operation`,
`@must_use`, `@volatile`, `@redundant`, `@align`; #3823, #3893); im nicht
genommenen Zweig sind sie wirkungslos. `@accuracy` und `@numeric` bleiben dort
abgewiesen. `@align(N)` an einer Modulvariablen legt den Slot auf eine N-Grenze
(Zweierpotenz bis 4096; gemessen auf x86-64, arm64 und riscv64). Eine `.lyu` fuer
ein IR-Ziel traegt die Ausrichtung nicht; `--compile-unit` weist sie dort ab.

---

# 5. Declarations

```ebnf
ConstDecl           = [ Visibility ]
                      "con"
                      Ident
                      ":"
                      Type
                      ":="
                      ConstExpr
                      [ ";" ] ;

(* #3174: Ruft der Wert einer `con` eine Funktion, wird sie zur
   Uebersetzungszeit ausgewertet; im Erzeugnis steht nur das Ergebnis.
   Ausgewertet werden nicht-generische Funktionen mit Rumpf aus derselben
   Unit; Parameter int64 oder bool; Ergebnis int64, bool oder [N]int64;
   lokale Variablen int64, bool oder [N]int64. Anweisungen: var, con, :=, if,
   while, return, break, continue, Aufruf. Alles andere (Builtins, Syscalls,
   alloc, asm, Gleitkomma, Zeichenketten, globale var, for, switch) wird
   gemeldet. Grenzen je Konstante: 10000000 Schritte, 1048576 Feldelemente,
   Schachtelung 200. In einer `con` innerhalb eines Blocks muss jeder dort
   genannte Name in der Unit eindeutig sein.

   Traegt eine solche `con` einen Typ, ist er int64, bool oder [N]int64.

   `con T: [N]int64 := ...` ist ein Feld, nur auf oberster Ebene, auch mit
   `pub`. Die Werte stehen im Datenbereich des Erzeugnisses; auf arm64,
   riscv64, wasm32, lyxos, i386 und arm32 traegt die Startfunktion nur seine
   Adresse ein. `T := x` und
   `T[i] := x` werden gemeldet; ein Schreiben ueber einen Alias
   (`var a := T; a[i] := x`) wird NICHT erkannt. Eine `.lyu` ohne Quelltext
   liefert die Namen eines `pub`-Feldes nicht: die Uebersetzung bricht mit
   einer Meldung ab. *)

VarDecl             = [ Visibility ]
                      { VarAttr }
                      VarKind
                      IdentList
                      ":"
                      Type
                      [ RegionKlausel ]
                      [ ":=" Expr ]
                      [ ";" ] ;

RegionKlausel       = "region" Ident ;

(* #2908: `region NAME` legt eine MODULVARIABLE (#4021: auch eine lokale
   Variable in main oder in privaten, nicht wiedereintretbaren Funktionen)
   in die benannte Speicherregion
   des Zielprofils (--speicherprofil=DATEI). `region` ist ein weiches Wort: es
   steht nur hinter dem Typ einer `var`/`let`-Deklaration, wo sonst nie ein
   Bezeichner folgen kann. Zulaessig: feste Arrays und Structs (#4021, ohne
   @redundant) sowie ganzzahlige Typen, bool, f64 und f32, diese auch
   mit `@redundant` (alle drei Zellen liegen dann in der Region). Abgewiesen,
   jeweils zur Uebersetzungszeit: kein Zielprofil, unbekannte Region,
   ein anderer Typ, `@redundant(register)`, eine lokale Variable, ein anderes Ziel
   als x86-64, arm64, riscv64, lyxos und wasm32. `ro` (#4021): nur mit
   konstantem Anfangswert und ohne `@redundant`; jede Zuweisung wird
   abgewiesen; x86-64/Linux schuetzt die Seiten zusaetzlich per mprotect.
   Ein Zielprofil ist eine Textdatei: `region NAME size=BYTES
   [rw|ro]`, `fault flag|hard` und `handler=NAME` (nicht zusammen mit `fault
   hard`), `#` beginnt einen Kommentar. Entwurf: docs/speicherregionen-2908.md. *)

(* #3269: Eine lokale Variable ohne Startwert (`var x: T;`) ist 0 -- der
   Nullwert ihres Typs. Das gilt auf allen Zielen; der IR-Weg (arm64, riscv,
   wasm32, lyxos, esp32) las vorher den Rest eines frueheren Aufrufs, x86 nullte.
   Array-, Struktur- und Map-Locals bekommen ihren Speicher wie bisher.
   #3880: eine lokale Variable einer Klasse ohne Methode in der ganzen Kette
   (`var k: K;`) ist wie ein Struct mit einem genullten Objekt belegt, nicht
   null; `K?` ist null. Globale Variablen und Felder dieses Typs sind null.
   Klassen mit Methoden verlangen `new` oder eine spaetere Zuweisung (#1519). *)

VarKind             = "var" | "let" | "co" ;

TupleVarDecl        = VarKind ( Ident | "_" ) "," ( Ident | "_" )
                      ":=" Expr [ ";" ] ;

(* Zerlegung einer Mehrfachrueckgabe. Genau zwei Namen -- die
   Aufrufkonvention traegt zwei Rueckgabewerte (rax, rdx), siehe Abschnitt 7.
   An jeder der beiden Stellen darf `_` stehen und verwirft den Wert; beide
   zugleich sind erlaubt, aber sinnlos. Ein Typ wird nicht angegeben, er
   kommt aus dem Rueckgabetyp des Aufgerufenen.

   `Expr` muss NACHWEISLICH zwei Werte liefern (#2941, seit 1.2.62A): der
   Aufruf einer Funktion mit Tupelrueckgabe, oder ein Tupelausdruck `(a, b)`.
   Jede andere Form -- Literal, Rechnung, Bezeichner, Funktionsname als Wert,
   Aufruf einer einwertigen Funktion -- wird abgewiesen; bis 1.2.61F
   uebersetzte sie und der zweite Name wurde still 0. Was sema nicht
   entscheiden kann, wird durchgelassen: ein Builtin (`sys_open` liefert fd
   und err), ein Methodenaufruf und alles ueber eine Unitgrenze tragen ihre
   Rueckgabeform nicht im Baum -- unentscheidbar heisst hier nicht
   "einwertig".

   TupleVarDecl ist nur in `Statement` eingehaengt, nicht in `TopDecl`: auf
   Modulebene wird die Zerlegung abgewiesen (#2940, Begruendung in
   Abschnitt 12). *)

(* `let` und `co` binden einmal: eine Zuweisung nach der Initialisierung
   wird abgewiesen. `var` bleibt beschreibbar. Bis 1.0.11D trug `let` den
   Schutz nur im Namen und `co` wurde vom Parser gar nicht angenommen --
   siehe #1083. *)

IdentList           = Ident { "," Ident } ;
```

---

# 6. Functions

```ebnf
FnDecl              = { FuncAttr }
                      [ Visibility ]
                      "fn"
                      Ident
                      [ FnTypeParamClause ]
                      "(" [ ParamList ] ")"
                      [ ":" ReturnType ]
                      Block ;

NestedFnDecl        = "fn"
                      Ident
                      [ TypeParamClause ]
                      "(" [ ParamList ] ")"
                      [ ":" ReturnType ]
                      Block ;

ExternFnDecl        = [ FlowSinkAttr ]
                      [ "@cap" "(" CapabilityPath ")"
                      | CapabilityAttr ]
                      "extern"
                      "fn"
                      Ident
                      "(" [ ParamList ] ")"
                      [ ":" Type ]
                      "link"
                      StringLiteral
                      [ "grant" ( "[" CapabilityList "]" | CapabilityPath ) ]
                      [ "restrict" ( "[" CapabilityList "]" | CapabilityPath ) ]
                      [ ";" ] ;
(* #3575: Das `;` ist optional (#3514). Die Deklaration endet mit dem
   Linkstring; danach liest der Parser keinen Code mehr ueber.
   `grant` und `restrict` an `extern fn` werden geprueft gelesen und wirken
   nicht; der Uebersetzer warnt. *)

(* WSP-07: externes Daten-Symbol. Der Linkage-String steht DIREKT nach `extern`
   (Unterscheidung von ExternFnDecl, wo `fn` folgt). Der Bezeichner liefert an
   jeder Nutzung die ADRESSE des Symbols; sie wird zur Link-Zeit von `ld` aufgelöst
   (z.B. Linker-Skript-Symbole __kernel_start/__kernel_end). Erfordert Ausgabe als
   relocatable Objekt (`--emit=obj`); ohne Objektmodus ist es ein Compile-Fehler.
   `--emit=obj` gibt es fuer x86-64-Linux und arm64 (Linux, Android); die anderen
   Ziele weisen die Option ab (#3808). Auf arm64 ist `extern` als Datensymbol
   nicht umgesetzt, `extern fn` bleibt im Objekt offen und bindet der Binder.
   Ein arm64-Objekt darf ohne `main` sein. Hat es dann Modulvariablen mit
   berechnetem Startwert, ruft niemand sie auf: der Wirt ruft
   `__lyx_modinit` einmal vor der ersten Lyx-Funktion. *)
ExternDataDecl      = "extern" StringLiteral Ident ":" Type [ ";" ] ;

TypeParamClause     = "<" TypeParamList ">" ;

TypeParamList       = Ident { "," Ident } ;

(* #3180: Die generische FUNKTION darf ihren Typparametern eine Einschraenkung
   geben, die ein Interface nennt: `fn Nimm<T: Vergl>(a: T)`. Die Typdeklaration
   darf das nicht (siehe unten, laut abgewiesen). sema prueft am Aufruf mit
   Typargumenten: das Interface muss es geben, das Typargument darf kein
   eingebauter Typ sein, und jede Interface-Methode muss in der Klasse oder
   einer ihrer Eltern stehen -- ein Interface wird in Lyx STRUKTURELL erfuellt,
   `implements` ist nicht noetig. Bis 1.3.4D wurde die Einschraenkung
   angenommen und verworfen. Ein importierter Typ oder eine nicht aufloesbare
   Elternklasse ist unentscheidbar und wird nicht gemeldet. *)
FnTypeParamClause   = "<" FnTypeParam { "," FnTypeParam } ">" ;

FnTypeParam         = Ident [ ":" Ident ] ;

(* Die eckige Form `[T]` stand hier frueher und war nie gueltig -- der Parser
   erwartet spitze Klammern. `tests/generics_monomorph_test.lyx` folgte der
   alten Angabe und scheiterte deshalb.

   Generische FUNKTIONEN sind seit #1009 nutzbar: `fn Id<T>(x: T): T`, mehrere
   Typparameter (`fn Pair<A, B>(a: A, b: B): A`), Aufrufe mit Struct-Typen
   (`Id<P>(p)`) und -- seit #1117 -- die Weitergabe des eigenen Typparameters
   an einen generischen Aufruf (`fn Twice<T>(x: T): T { return Id<T>(x); }`).
   Ein Typparameter gilt nur INNERHALB seiner Funktion; ausserhalb ist er ein
   unbekannter Typ und wird gemeldet.

   Bis 1.2.15A wurden generische TYPEN (`type P<T> = struct {...}`) nicht
   angenommen. Seit #2134 steht TypeParamClause auch an der Typdeklaration
   (Abschnitt 7, TypeDecl).

   Je Kombination von Typargumenten entsteht EIN Rumpf, mit T ersetzt -- auf
   allen Zielen, x86 eingeschlossen (bis 1.2.15A war der x86-Rumpf
   typgeloescht: ein Feld ueber T lieferte 0, f64 wurde abgewiesen). Die
   Anzahl der Typargumente muss der der Typparameter entsprechen (sema,
   #2134). Ein Aufruf OHNE Typargumente (`Max(8, 2)`) nimmt weiterhin den
   typgeloeschten Rumpf; haengt darin ein Feldzugriff an T, bricht er an
   dieser Stelle zur Laufzeit ab. Eine innere Funktion in einer generischen
   Funktion wird auf x86 abgewiesen. *)

ParamList           = Param { "," Param } ;

Param               = { "@formatstring" } [ "con" ] [ "ref" ] Ident ":" Type [ "=" Expr ] ;

(* #3311: `@formatstring` unmittelbar vor einem Parameter markiert ihn als Format
   im Sinne von StrFormat (%s %d %x %0Nx %%). sema prueft an jedem Aufruf der
   Funktion ein Zeichenketten-LITERAL an dieser Stelle wie bei StrFormat selbst
   (#3175): unbekannter Spezifizierer, einzelnes `%`, mehr Platzhalter als
   Parameter hinter dem Format, `%s` mit Ganzzahl-Konstante, `%d`/`%x` mit
   Zeichenkette. Kein Literal: nicht entscheidbar, keine Meldung. Nur Aufrufe
   ueber den Namen einer Funktion derselben Uebersetzung; die Marke an einer
   importierten Funktion wird (noch) nicht ausgewertet. An einer Funktion
   bleibt `@formatstring` ein unbekanntes Attribut. *)
(* #1528: `ref` uebergibt einen STRUCT-Parameter nach Referenz. Ohne `ref` ist
   ein Struct-Parameter ein WERT: die Funktion bekommt beim Eintritt eine
   Kopie, und Aenderungen daran bleiben in der Funktion. Das entspricht der
   Zuweisung (`var b: T := a` kopiert seit #1351).

   `ref` ist ein WEICHES Schluesselwort: es gilt nur unmittelbar vor einem
   Parameternamen, der von einem Doppelpunkt gefolgt wird. `ref: int64` bleibt
   ein Parameter, der schlicht so heisst, und `var ref := 5` eine gewoehnliche
   Variable.

   An einem eingebauten Skalartyp ist `ref` wirkungslos und wird gemeldet;
   Klassen sind ohnehin Referenzen und werden nie kopiert. *)

ReturnType          = Type | TupleType ;
```

---

# 7. Type Grammar

```ebnf
TypeDecl            = { FlowLabelAttr | FlowInfraAttr } [ Visibility ] "type" Ident [ TypeParamClause ] "=" TypeDef [ ";" ] ;

(* #2134: generische Typen. Mit TypeParamClause ist TypeDef nur StructDef,
   FlatStructDef, PackedStructDef oder ClassDef -- kein Interface, kein
   Alias, keine Einschraenkung `T: I` (laut abgewiesen).

     type Box<T> = class { v: T; fn Get(): T { return self.v; } };
     var b: Box<int64> := new Box<int64>();

   Jede Nennung `Box<A>` (GenericTypeRef) steht fuer eine eigene Klasse
   "Box<A>": Feld-Layout, Methoden und VMT entstehen je Typargument. Zwei
   Nennungen derselben Kombination sind derselbe Typ; geschachtelt
   (`Box<Box<int64>>`) und selbstbezueglich (`next: Node<T>`) geht.

   Seit #2143 auch: ein generischer Typ einer ANDEREN Unit (`import gt;
   Box<int64>` -- die Instanz entsteht in der Unit der Deklaration, deren
   private Helfer gelten; ein Typ der rufenden Unit als Typargument wird
   abgewiesen, dort waere er unbekannt) und ein Typparameter einer
   generischen Funktion als Typargument (`Box<T>` in `fn f<T>`, je
   Spezialisierung "Box<int64>"; der typgeloeschte Rumpf -- Aufruf ohne
   Typargumente -- bricht dann zur Laufzeit ab). Ein Local vom Typparameter
   (`var q: T`) ist so gueltig wie ein Parameter.

   Laut abgewiesen (nicht umgesetzt): Ableitung von einer Instanz
   (`extends Box<int64>`), ein Typargument, das kein schlichter Typname ist
   (`Box<int64[]>`), eine generische Typdeklaration in einem `@if`-Zweig. *)

TypeDef             = Type
                    | RangeTypeDef
                    | StructDef
                    | FlatStructDef
                    | PackedStructDef
                    | ClassDef
                    | InterfaceDef ;

RangeTypeDef        = BaseIntType RangeClause ;

RangeClause         = "range" RangeBound ".." RangeBound ;

RangeBound          = [ "-" ] IntLiteral ;

Type                = PrimaryType [ "?" ] ;

PrimaryType         = BuiltinType
                    | GenericTypeRef
                    | [ Ident "." | ModulQualifier ] Ident
                    | ArrayType
                    | ParallelArrayType
                    | TensorType
                    | TupleType
                    | MapType
                    | SetType
                    | FnPtrType
                    | ClosureType
                    | MethodPtrType
                    | PointerType ;

(* #2813/#2837: typisierter Zeiger. `^void` ist der ungetypte Zeiger. Der Zieltyp
   ist ein einfacher Typname, wieder ein Zeiger oder ein Feld fester Laenge: kein dynamisches Array, fn, Tupel, `?`.
   Semantik siehe Abschnitt 20.1, Zeile "Zeiger ^T". *)
PointerType         = "^" ( BuiltinType | [ Ident "." ] Ident | PointerType | FixedArrayType ) ;
(* `^int64[4]` ist ein Zeiger auf ein Feld fester Laenge (Nutzerentscheidung 2026-12-22),
   gelesen als `^(int64[4])`; eindimensional, die Groesse eine positive Konstante.
   Den Zeiger bekommt man mit `@name` eines Arrays; `p^[i]` liest und schreibt das Element
   (Abschnitt 20.1, Zeile "Zeiger ^T"). *)

GenericTypeRef      = Ident "<" TypeArgList ">" ;   (* #2134, siehe TypeDecl *)
ImplName            = Ident | GenericTypeRef ;       (* #3278, Eintrag der implements-Liste *)

BuiltinType         = "bool"
                    | BaseIntType
                    | "f16"
                    | "bf16"
                    | "f32"
                    | "f64"
                    | "pchar"
                    | "void" ;

BaseIntType         = "int8"  | "i8"
                    | "int16" | "i16"
                    | "int32" | "i32"
                    | "int64" | "i64"
                    | "uint8"  | "u8"
                    | "uint16" | "u16"
                    | "uint32" | "u32"
                    | "uint64" | "u64" ;

(* #2887: `f16` und `bf16` sind weiche Woerter: nur in Typposition ein Typname,
   sonst gewoehnliche Bezeichner (ein Feld `f16: int64` bleibt gueltig). Siehe 15.3a. *)

(* Beide Schreibweisen sind gueltig und bezeichnen denselben Typ; die kurze
   (`u8`) ist im Bestand die haeufigere. Bis 1.0.11B kannte der Compiler die
   kurze Form im var-Deklarator und die lange nur als Feldtyp -- `var x: uint8`
   wurde abgewiesen, `feld: uint8` stillschweigend angenommen (#1010).

   `isize` und `usize` standen hier frueher ebenfalls; der Compiler kennt sie
   nicht (`unknown type in var decl`).

   Die kurze Schreibweise der VORZEICHENBEHAFTETEN Typen (`i8`, `i16`, `i32`,
   `i64`) wurde im var-Deklarator bis 1.0.11D abgewiesen -- als Feldtyp und im
   `as`-Cast ging sie durch. Das ist dieselbe Asymmetrie, die #1010 fuer die
   vorzeichenlose Haelfte geschlossen hat; sie ist seit #1151 beseitigt. *)

(* Qualifizierter Zugriff gibt es seit 1.0.18F ueber den Import-Alias und seit
   #2833 auch als `Modul::Name` (ModulQualifier, Abschnitt 20.1). `import std.math as m;` legt die
   Unit in einen eigenen Namensraum; ihre Symbole heissen dann `m.Clamp64(...)`
   und sind UNQUALIFIZIERT NICHT mehr sichtbar. Ohne Alias bleibt es beim
   flachen Namensraum. Ein Typ aus der Unit steht genauso: `var t: m.T` (#3634).
   Der Name muss unter dem Alias existieren; `Unitname.T` ohne Alias ist laut
   abgewiesen, und ein Typname, den zwei Units tragen, ist ebenfalls laut
   abgewiesen (der Codegen bindet Typen nach dem Namen).

   `std.math.Clamp64(...)` mit Punkten ist ungueltig -- ein Punktpfad bezeichnet eine Datei, keinen Namensraum. Bis 1.0.18E
   gab es gar keinen qualifizierten Zugriff; 31 Unit-Paare der eigenen
   Standardbibliothek liessen sich deshalb nicht gemeinsam importieren
   (#1262). Frueher stand hier `QualifiedIdent = Ident "::" Ident`; `::`
   erzeugte bis 1.3.9B einen Parse-Fehler. *)

ArrayType           = "array" "[" Type "]"
                    | "Array" "<" Type ">"
                    | FixedArrayType ;

FixedArrayType      = "[" ConstExpr "]" Type
                    | Type "[" ConstExpr "]" ;

(* SPEICHERLAYOUT (#3811). Hinter dem {cap,len}-Kopf (16 Byte) liegen die
   Elemente von `int8`/`uint8`/`char` im Abstand 1, `int16`/`uint16`/`f16`/`bf16` 2,
   `int32`/`uint32`/`f32` 4 Byte; alle anderen Elemente (auch `bool`, Enum,
   Bereichstyp, Typalias aus einer importierten Unit) im Abstand 8. Beim
   Speichern wird auf die Breite gekuerzt.

   Darum mischen sich Arrays verschiedener Elementbreite nicht: Initialisierung,
   Zuweisung, Rueckgabe, Feld und Argument mit etwa `int8[]` an `int64[]` sind
   ein Fehler, in beide Richtungen; `f32[]` und `int32[]` ebenso. Abgewiesen
   wird ausserdem ein schmales Array an nacktes `array`, an ein generisches
   `T[]`, an ein Ziel unbekannter Breite und `var b := a;` ohne Typangabe.
   Die Regeln gelten auch in importierten Units, ueber die Unit-Grenze
   (Funktion, Methode, Konstruktor, Feld, Modulvariable) und ueber .lyu. *)

(* Beide Schreibweisen ergeben denselben Typ -- fuer EINE Dimension. `T[N][M]`
   wird abgewiesen (#4114); zwei Dimensionen schreibt man `[N][M]T`. Die Groesse ist eine Konstante,
   ein Bereich (`int64[0..100]`) wird abgewiesen. Eine Konstante ist ein
   Literal oder der Name eines `con` mit positivem Wert (#3550); `[M]u8` und
   `int64[M]` ergeben dieselbe Groesse M. GENAU EINE Verschachtelung
   ist umgesetzt: `[N][M]T` liegt FLACH -- N*M Slots hinter einem
   `{cap,len}`-Kopf --, `m[i]` liefert die ADRESSE der Zeile i und `m[i][j]`
   liest von dort mit der Schrittweite des Elements. Beide Indizes werden unter
   `--runtime-checks` geprueft. Eine ganze Zeile zuzuweisen (`m[i] := x`) hat
   keine Bedeutung und wird gemeldet, ebenso eine dritte Dimension: der
   Lesepfad kennt genau eine Zeilenlaenge. Bis 1.0.16G wurde `[N][M]T`
   abgewiesen, davor belegte es nur N Slots und stuerzte bei JEDEM Zugriff ab
   (#1230).
   Ein Literal fuer `[N][M]T` wird als N ausgeschriebene Zeilen mit je M
   Elementen geschrieben und flach abgelegt (`[[1,2,3],[4,5,6]]`); jede andere
   Form mit abweichender Elementzahl wird gemeldet (#4061). Struct-Elemente
   werden in die Objekte des Arrays KOPIERT.

   Ein festes Array, das INLINE liegt (Feld, Zeile), traegt keinen Kopf.
   Zuweisung von Literal, Feld oder Array an ein solches Feld und Feld oder
   Zeile an eine Variable kopieren die Elemente (#4017); Quelle und Ziel
   brauchen dieselbe Elementzahl, hoechstens 512, und duerfen nur aus Namen,
   Feldern und Index mit Name oder Zahl bestehen. Ein Literal, das aus dem
   Ziel liest, und ein ganzes [N][M]T werden gemeldet. Zwei lokale Arrays
   (`var q: int64[4] := a`) teilen sich weiter die Elemente. Die
   Wertkopie eines Structs kopiert auch die Elemente seiner `[N]Struct`-Felder
   (#4040); Elemente von Klassentyp bleiben Referenzen.

   `T[][]` ist ein dynamisches Array aus dynamischen Arrays, fuer jede
   Elementart (#4040). `len`, Index, `push` und `pop` wirken auch auf `g[i]`;
   `push(g[i], x)` schreibt den neuen Zeiger nach `g[i]` zurueck und wertet `g`
   und `i` einmal aus.

   `push(a, x)`, `append(a, x)`, `a.push(x)` und `a.append(x)` haengen EIN
   Element an. Ist `x` ein Array derselben Elementart wie `a` (auch als
   Literal), bricht die Uebersetzung ab (#4078); bei `a: T[][]` ist ein `T[]`
   das Element und gueltig. Ein `array` ohne Elementtyp zaehlt dabei als
   `int64[]`. *)

TensorType          = "Tensor" "[" IntLiteral { "," IntLiteral } "," TensorElemType "]" ;

TensorElemType      = "i1" | "bf16" | "f16" | "f32" | "f64"
                    | "i8" | "i32" | "u8" | "u16" | "u32" ;

(* #2791: Tensortyp mit STATISCHER Form, nur mit `--target=stablehlo`. Die
   Dimensionen sind Zahlliterale, der letzte Eintrag ist der Elementtyp:
   `Tensor[128,256,bf16]`. Rang 0 gibt es nicht, und eine Dimension <= 0 wird
   gemeldet. `i1` ist der Ergebnistyp der Vergleiche `== != < <= > >=`
   (#2806); gerechnet wird darauf nicht, nur `And`/`Or`/`Not`/`Select`.

   WARUM NUR LITERALE. Das Erzeugnis dieses Ziels ist StableHLO-Text; eine
   unbeschraenkte dynamische Dimension laesst libtpu abort() rufen und nimmt
   den Prozess mit, waehrend das CPU-PJRT-Plugin sie bloss ablehnt. Die Form
   gehoert damit in den Typ und nicht in die Laufzeit.

   `Tensor` ist KEIN Schluesselwort: der Name hat diese Bedeutung nur
   unmittelbar vor einer eckigen Klammer in Typposition. Eine Variable namens
   Tensor bleibt uebersetzbar.

   Auf jedem anderen Ziel wird der Typ abgewiesen, und die Meldung nennt das
   ZIEL -- die CPU-Ziele haben fuer ihn keine Entsprechung. *)

ParallelArrayType   = "ParallelArray" "<" Type ">" ;

(* Elementart: f32, f64, int8, int16, int32 oder int64. Alles andere wird
   abgewiesen -- die Ablage braucht eine Schrittweite je Elementbreite und
   die Vektorschleife eine Operation je Elementart (#2199, #2224, #2247).

   Welche RECHNUNGEN es gibt, haengt an der Elementart, weil die CPUs nicht
   mehr hergeben:

     Gleitkomma        + - * /
     int8, int64       + -
     int16, int32      + - *

   Fuer die Multiplikation auf 8 und 64 Bit und fuer Division und Rest auf
   JEDER Ganzzahlbreite gibt es weder auf x86 (PMULLQ fehlt, Ganzzahl-
   Division gar nicht) noch auf ARM64 (kein 64-Bit-MUL als Vektor) einen
   Befehl. Das wird GEMELDET und nicht emuliert: eine Emulation waere eigener
   Code mit eigener Laufzeit, und solange sie nicht da ist, ist die Meldung
   die ehrliche Antwort.

   `*` auf int32 braucht PMULLD und damit `--target-cpu=sse4`; ohne die
   Zusage wird abgebrochen statt still etwas Langsameres zu erzeugen (#2191).
   Auf ARM64 ist die Vektormultiplikation Grundbestand.

   Ein Element wird VORZEICHENERWEITERT gelesen -- dieselbe Bedeutung, die
   peek8/peek16/peek32 tragen (#2300). *)

TupleType           = "(" Type "," Type ")" ;

(* Die eckige Schreibweise `[T, T]` ist gleichbedeutend und bleibt gueltig;
   der Bestand benutzt sie. GENAU ZWEI Elemente: die Aufrufkonvention traegt
   zwei Rueckgabewerte (rax, rdx). Die Produktion liess bis 1.0.13P beliebig
   viele zu, der Compiler wies ab drei ab -- jetzt sagen beide dasselbe.
   (#1088, #1122) *)

(* Funktions- und Methodenzeiger (seit 1.0.4A). In der Praxis ueber einen
   Typalias verwendet:

       type Cb = fn(int64): int64;
       var f: Cb := dbl;          // Funktionsname als Wert
       f(21)

   Ein Methodenzeiger fuehrt den Empfaenger als ersten Parameter und bindet
   beim Zuweisen die Instanz; intern ist er ein 16-Byte-Paar {Code, Daten}:

       type TM = method(TC): int64;
       btn.on_click := form.Handle;   // bindet form als self
       btn.on_click(rcv)

   Gebunden wird die Methode, die `form.Handle(..)` an dieser Stelle riefe:
   bei `virtual`/`override` und ueber einen Interface-Typ die des Objekts
   (#4027; bis dahin band x86-64 die der statischen Klasse).

   `var u := form.Handle` ist ebenfalls ein Methodenzeiger. Die Rueckgabe darf
   `f64`, `bool` oder ein Struct sein. Ein `fn(...)`-Ziel nimmt keinen
   Methodenzeiger, weil es nur eine Adresse traegt: die Uebersetzung bricht ab
   (#4038). `method(...)` und `closure(...)` nehmen ihn.

   Auch eine freie Funktion, ein `fn(...)`-Wert oder ein Lambda passt in ein
   `method(...)`-Ziel (Variable, Feld, Element, Parameter, Rueckgabe); es wird
   ohne Empfaenger gerufen (#4058).

   Der Typ darf inline geschrieben werden (`var f: fn(int64): int64 := g;`) --
   als lokale Variable, als Parameter und als Feld. Bis 1.0.11B stuerzte der
   AUFRUF eines inline geschriebenen fn-Zeigers ab, weil der Aufrufpfad ihn nur
   am Namen eines Typalias erkannte (#1003); der Typalias war deshalb die
   einzige verlaessliche Form.

   Die beiden Anmerkungen im Beispiel stehen als Doppelschraegstrich, nicht
   als ISO-Kommentar: ISO-EBNF-Kommentare schachteln NICHT. Ein eingebetteter
   Kommentar beendet mit seiner Schlussklammer den aeusseren, und der Rest
   dieses Blocks waere danach formal Grammatik -- dieselbe Falle wie in
   Abschnitt 16 (#2932), hier zweimal. *)

FnPtrType           = "fn" "(" [ FnPtrParams ] ")" [ ":" Type ] ;

ClosureType         = "closure" "(" [ FnPtrParams ] ")" [ ":" Type ] ;

(* #3171: `closure` ist ein weiches Wort, nur unmittelbar vor `(` in
   Typposition. Der Wert ist ein Satz {Code, Umgebung}; er nimmt einfangende
   und nicht einfangende Lambdas und Funktionsnamen auf. `fn(...)` bleibt die
   nackte Adresse (FFI, Tabellen); ein Satz mit Umgebung an `fn(...)` wird
   weiter abgewiesen (Literal beim Uebersetzen, Variable zur Laufzeit).

   ERLAUBT an: Parameter einer Funktion oder Methode, lokale Variable,
   Rueckgabetyp, Struct-/Klassenfeld und Element eines lokalen Arrays fester
   Groesse (`var a: [N]closure(..)`, ohne Initialisierer). Aufruf direkt:
   `s.g(x)`, `a[i](x)`. Ein nie belegtes Feld/Element zu lesen bricht zur
   Laufzeit mit Meldung ab. Alles andere weist die Uebersetzung ab:
   dynamisches Array, Array als Feld, Modulvariable, Typalias, `extern fn`,
   Parameter eines Lambdas oder einer generischen Funktion, Methoden
   importierter Klassen, die Funktion selbst als Wert. Eine Methodenreferenz
   (`obj.Methode`) als closure-Wert -- Deklaration, Zuweisung, Feld, Element,
   Argument, Rueckgabe -- ruft die Methode wie `obj.Methode(..)`: virtuell, ueber
   einen Interface-Typ, geerbt und importiert, auf x86-64, arm64 und riscv64
   (#3895, #4027). Ebenso auf LyxOS (#4038, auf dem Kern unter QEMU gemessen).

   LEBENSDAUER: die Umgebung liegt auf dem Heap, sie ueberlebt die Funktion,
   die sie angelegt hat. Niemand gibt sie frei. EINFANGEN bleibt by value. *)

MethodPtrType       = "method" "(" [ FnPtrParams ] ")" [ ":" Type ] ;

FnPtrParams         = FnPtrParam { "," FnPtrParam } ;

FnPtrParam          = [ Ident ":" ] Type ;   (* Parametername optional *)

MapType             = "Map" "<" Type "," Type ">" ;

(* Seit #1152/#1205 ein benutzbarer Typ, nicht nur ein Wort: das Literal
   `{k: v, ...}` legt an, `m[k]` liest, `m[k] := v` schreibt (legt an oder
   aktualisiert), `k in m` prueft, `len(m)` zaehlt. Eine Deklaration OHNE
   Initialisierung ist ebenfalls benutzbar — sie legt eine leere Map an.
   Ein fehlender Schluessel liefert 0.

   SCHLUESSELTYP: nur ganzzahlig (und `bool`). Die Laufzeit vergleicht den
   Schluessel als Zahl; bei `pchar` waere das die ADRESSE, und gleich
   geschriebene Literale haben verschiedene Adressen. `Map<pchar, V>` wird
   deshalb bei der Deklaration abgewiesen — siehe #1291.

   Bis 1.0.15A war nichts davon nutzbar: Lesen lieferte still eine Adresse,
   Schreiben stuerzte ab, `in` war immer falsch. Die falschen WERTE kamen aus
   dem Parser — `{5: 100}` verlor den Doppelpunkt an die Format-Schreibweise
   `expr:breite` (§13) und wurde zur MENGE, deren Zweig jeden Wert auf 1 setzt.
   `delete m[k]` und `for k, v in m`: siehe §12 (#2831). *)

SetType             = "Set" "<" Type ">" ;

(* #2825: Menge. ELEMENTTYPEN T: Ganzzahlen, `bool`, `char`, Enums; alles andere
   (auch `pchar`, `f32`/`f64`, Structs, Typparameter) weist die Semantikpruefung ab.
   ANLAGE: `var s: Set<T>;` ist leer; `:= {a, b}` oder `:= {}`. Doppelte Werte
   zaehlen einmal. `var s := {a, b};` ist ebenfalls eine Menge.
   OPERATIONEN: `x in s` (bool), `s.add(x)` (true, wenn x neu war), `s.remove(x)` (true, wenn x
   enthalten war), `len(s)`. Kein Index `s[x]`, keine Iteration, keine
   Vereinigung/Schnitt/Differenz/Teilmenge. Operatoren auf einer Menge und eine
   Menge als Bedingung werden abgewiesen; erlaubt ist `== null` / `!= null`.
   Zuweisung und Parameteruebergabe teilen dieselbe Menge (Referenz, wie Map).
   LAUFZEIT: Hashtabelle wie Map (mmap, waechst bei 3/4, schrumpft nicht).
   `add`, `remove` und `in` sind in `@wcet`-Funktionen abgewiesen.
   ZIELE: ausgefuehrt auf x86-64, arm64, riscv64, wasm32, win64. Uebersetzt,
   nicht ausgefuehrt: windows-arm64, macOS, android-arm64, lyxos, lyxos-kernel.
   Laut abgewiesen: i386, arm32 (keine Map-Laufzeit), arm_cm, esp32 (kein
   alloc), android-x86_64 ohne --shared, stablehlo/mlir.
   GRENZEN: eine Menge als Feld eines Structs/einer Klasse oder als
   Array-Element muss vor dem ersten Zugriff zugewiesen werden; sonst bricht
   `add`/`remove`/`len`/`in` mit "Set<T> nicht initialisiert" ab. Kein `?.`;
   `add`/`remove`/`len` auf Feldern eines IMPORTIERTEN Typs und auf
   importierten Modulvariablen wird nicht erkannt (Abbruch beim Uebersetzen). *)

(* #3273: `Map`, `Set` und `RingBuffer` sind als METHODENname (`fn Set(...)` im
   Klassen-, Struct- oder Interface-Rumpf) und nach dem Punkt (`q.Set(...)`)
   gewoehnliche Namen. Eine freie Funktion dieses Namens bleibt abgelehnt. *)
```

---

# 8. Structs

```ebnf
StructDef           = [ "@little_endian" ]
                      "struct"
                      "{"
                      { StructField }
                      "}" ;

FlatStructDef       = "flat"
                      "struct"
                      "{"
                      { StructField }
                      "}" ;

PackedStructDef     = "packed"
                      "struct"
                      "{"
                      { PackedField }
                      "}" ;

StructField         = [ EndianAttr ] Ident ":" Type [ ";" ] ;

PackedField         = Ident ":" Type [ "at" "(" IntLiteral ")" ] [ ";" ] ;
```

`flat` und `packed` sind WEICHE Schluesselwoerter und werden nur unmittelbar
vor `struct` als solche gelesen (§2.1 haelt fest, dass sie nicht reserviert
sind); ueberall sonst bleiben sie gewoehnliche Bezeichner. Beide Formen legen
die Felder ohne Auffuellung hintereinander, jedes so breit wie sein Typ --
dasselbe, was die Annotation `@packed` bewirkt. `at(N)` ist ein **Byte**-Offset
vom Anfang des Structs, kein Bit-Offset. (#1084)

---

# 9. Classes

```ebnf
ClassDef            = [ "abstract" ]
                      "class"
                      [ "extends" Type ]
                      [ "implements" ImplName { "," ImplName } ]   (* #3278 *)
                      "{"
                      { ClassMember }
                      "}" ;

InterfaceDef        = "interface"
                      "{"
                      { MethodSignature | DefaultMethod }
                      "}" ;

MethodSignature     = "fn" Ident "(" [ ParamList ] ")" [ ":" ReturnType ] [ ";" ] ;

DefaultMethod       = [ WcetAttr ] "fn" Ident "(" [ ParamList ] ")" [ ":" ReturnType ] Block ;

(* Eine Signatur ohne Rumpf ist abstrakt, eine mit Rumpf eine Default-Methode
   (#2834, Abschnitt 20.1). Alle sind implizit oeffentlich. `implements` sagt zu, dass die Klasse jede genannte
   Methode traegt; die Semantikpruefung weist einen unbekannten Interface-Namen
   ("unknown interface") und eine fehlende Methode ("class missing interface
   method") ab. Der Aufruf ueber den Interface-Typ laeuft ueber die VMT, die
   Methode braucht dafuer KEIN `virtual` -- die Zusage steckt im `implements`.
   Bis 1.0.14C fehlte beides in dieser Grammatik, und der Aufruf lieferte
   still 0 (#1133). *)

ClassMember         = FieldDecl
                    | MethodDecl
                    | PropertyDecl ;

(* #4056: Zugriff ueber den Eigenschaftsnamen. Mindestens `read` oder `write`;
   beide nennen ein Feld oder eine Methode der Klasse oder einer Basis. *)
PropertyDecl        = [ MemberVisibility ]
                      "property"
                      Ident
                      ":"
                      Type
                      [ "read" Ident ]
                      [ "write" Ident ]
                      ";" ;

(* #3577: `static` an einem Feld gibt es nicht: der Parser weist es ab
   (Abschnitt 20.1). Die Form steht hier nicht mehr in der Grammatik. *)
FieldDecl           = [ MemberVisibility ]
                      Ident
                      ":"
                      Type
                      [ ";" ] ;

MethodDecl          = { FuncAttr }
                      [ MemberVisibility ]
                      [ MethodModifier ]
                      "fn"
                      Ident
                      [ TypeParamClause ]
                      "(" [ ParamList ] ")"
                      [ ":" ReturnType ]
                      ( Block | [ ";" ] ) ;

MethodModifier      = "static"
                    | "virtual"
                    | "override"
                    | "abstract" ;

MemberVisibility    = "private"
                    | "protected"
                    | ( "pub" | "public" ) ;

(* `public` ist eine gleichwertige Schreibweise zu `pub` -- an Funktionen wie
   an Klassenmitgliedern (#1104). *)
```

### Properties (#4056)

```lyx
type THund = class {
  private FFarbe: int64;
  private fn SetFarbe(value: int64) {
    if (self.FFarbe != value) { self.FFarbe := value; }
  }
  pub property Farbe: int64 read FFarbe write SetFarbe;
};
```

`h.Farbe := 3` ruft `SetFarbe(3)` auf. `h.Farbe` liest `FFarbe`.

- Ein Getter hat die Form `fn G(): T`, ein Setter die Form `fn S(value: T)`.
  Ein Feld als Accessor hat den Typ `T`. Statische Methoden sind nicht erlaubt.
- Ohne `write` ist die Property nur lesbar, ohne `read` nur schreibbar.
  Der jeweils andere Zugriff ist ein Uebersetzungsfehler.
- `h.Farbe += 1` und `h.Farbe++` lesen und schreiben. `h` wird einmal ausgewertet.
- Auch `self.Farbe` geht ueber die Property. Im Setter selbst schreiben Sie
  `self.FFarbe`, sonst ruft sich der Setter endlos auf.
- Properties werden vererbt. Ein `virtual`-Getter oder -Setter wird virtuell aufgerufen.
- Ein Feld oder eine Methode darf den Namen einer Property nicht wiederholen,
  auch nicht in einer abgeleiteten Klasse.
- Nicht erlaubt sind `@h.Farbe`, `h.Farbe()` und `THund.Farbe`.
- Nicht erlaubt ist `?.`, wenn ein Getter oder Setter dahintersteht.
- Nicht erlaubt ist das Schreiben in das Struct-Ergebnis eines Getters (`h.Pos.x := 1`).
- Nicht enthalten sind indizierte Properties, `default`, `static` und Properties in Interfaces.

---

# 10. Enums

```ebnf
EnumDecl            = [ Visibility ]
                      "enum"
                      Ident
                      "{"
                      EnumBody
                      "}"
                      [ ";" ] ;

EnumBody            = EnumMember { "," EnumMember } [ "," ] ;

EnumMember          = Ident [ "(" Type { "," Type } ")" ] [ "=" IntLiteral ] ;
```

**Generisches Enum (#4015).** `enum Opt<T> { Some(T), None }` — nach dem Namen
stehen Typparameter wie bei `type Box<T>`; mindestens eine Variante braucht eine
Nutzlast. Je Typargumentliste (`Opt<int64>`) entsteht eine eigene Instanz, ein
eigener Typ. Die Instanzen teilen sich die Variantennamen; welche gemeint ist,
sagt der Zieltyp: Deklaration, Zuweisung, `return`, Argument, Feld, Element,
`push`, verschachtelte Nutzlast, bei `switch` und `match` der Typ der Variable,
bei `==` und `!=` der Typ der anderen Seite. Argumente importierter Methoden und
Konstruktoren haben den Zieltyp aus der Signatur. Ohne Zieltyp
(`var y := Some(1)`) ist es ein Fehler.

**Nutzlast (#3164).** Traegt mindestens eine Variante eine Typliste, ist das
Enum eine Tagged Union. Ein Wert entsteht durch `Ok(41)`, `E.Ok(41)`, `Nix`
oder `E.Nix` und ist ein Zeiger auf einen Block aus Marke und so vielen
8-Byte-Feldern, wie die groesste Variante braucht. Der Block wird wie bei `new`
angefordert. Er geht am Blockende (und bei Neuzuweisung der alte) in die
Freiliste zurueck (#3840), wenn die Variable den Wert nachweislich nicht
weitergibt: Startwert ist eine Erzeugung, und der Name erscheint nur als Subjekt
von `match`/`switch`, in `==`/`!=` und als Ziel einer Zuweisung einer neuen
Erzeugung, nicht in Lambda, `defer`, `asm` oder `pool`. Jeder andere Wert (Alias,
Argument, Rueckgabe, Feld, Element, Modulvariable) bleibt bis zum Programmende
belegt. Regeln:

* Erlaubte Feldtypen: `int64`, `uint64`, `f64`, `bool`, `pchar` und Enums.
* Ein ausdruecklicher Variantenwert ist ein Ganzzahlliteral in
  0..4294967295; Variantennamen sind programmweit eindeutig.
* Ausgewertet wird mit `match` (Abschnitt 14). Das Subjekt ist eine Variable,
  ein Parameter oder eine Bindung, die als dieses Enum deklariert ist.
* Ein `var` ohne Typangabe bekommt den Enum-Typ seines Startwerts (#4015).
* `==`/`!=` (#4015) vergleichen WERTE desselben Enums (Variable, Feld, Element,
  Aufrufergebnis, Erzeugung): erst die Variantenmarke, dann die Felder. `pchar`
  nach Zeicheninhalt, verschachtelte Nutzlast-Enums rekursiv, `f64` nach IEEE
  754 (`NaN != NaN`, `-0.0 == 0.0`), alles uebrige nach dem 8-Byte-Wert. Eine
  Erzeugung als Operand (`e == Ok(1)`) fordert dabei einen Block an, der nicht
  freigegeben wird. In einer generischen Funktion `fn f<T>(a: T, b: T)`
  vergleicht `a == b` wie bei `pchar` nur das Maschinenwort.
* `switch` ueber eine als dieses Enum deklarierte Variable nimmt Varianten als
  `case` (ohne Bindung, #3840).
* Eine Variante passt nur in eine Variable ihres Enums (Deklaration und
  Zuweisung); sonst Fehler. Freigegeben wird nur bei ausgeschriebenem Typ und
  ohne `@redundant`.
* Auf Modulebene erzeugbar als `var` (beim Programmstart), nicht als `con`.
* `pub` Enums gelten ueber Unitgrenzen; Varianten eines nicht-`pub` Enums sind
  unit-intern. Eine `.lyu` traegt die Nutzlast nicht: `--compile-unit` weist ein
  `pub` Nutzlast-Enum ab. Eine Unit mit `pub`
  Nutzlast-Enum laesst sich nicht unter einem Alias importieren (Fehler).
* Als Fehler gemeldet: `<`, `<=`, `>`, `>=` auf Enum-Werten, der Vergleich
  zweier verschiedener Enums und der Vergleich mit etwas anderem.
* Ebenso gemeldet (#4063): jede Rechnung mit einem solchen Wert (`+ - * / %`,
  Bit- und Schiebeoperatoren, `&&`, `||`, unaere Operatoren). Der Wert ist ein
  Zeiger; `e as int64` bleibt als ausdruecklicher Weg.
* Ein nie zugewiesenes Feld vom Typ eines solchen Enums ist 0; ein `match`
  darauf endet mit einem Speicherzugriffsfehler.

---

# 11. Dimensions and Unit Types

```ebnf
DimDecl             = [ Visibility ]
                      "dim"
                      Ident
                      [ "=" DimExpr ]
                      ";" ;

DimExpr             = DimTerm { ( "*" | "/" ) DimTerm } ;

DimTerm             = Ident ;

UtypeDecl           = [ Visibility ]
                      "utype"
                      Ident
                      ":"
                      Ident
                      "="
                      NumericFactor
                      [ UtypeRangeModifier ]
                      ";" ;

NumericFactor       = IntLiteral | FloatLiteral ;

UtypeRangeModifier  = "range" NumericFactor ".." NumericFactor
                    | "wraps" NumericFactor ".." NumericFactor
                    | "saturates" NumericFactor ".." NumericFactor ;
(* #2898: `saturates` klemmt bei Zuweisung, Initialisierung, Feld und `as`
   auf [LO, HI]; ein Wert innerhalb bleibt unveraendert, NaN bleibt NaN.
   Ein KONSTANTER Wert ausserhalb wird wie bei `range` abgewiesen (Entscheidung:
   eine hingeschriebene Zahl ist ein Tippfehler, keine uebergelaufene
   Rechnung). Nur x86-64; andere Ziele weisen `saturates` laut ab. *)
```

---

# 12. Statements

```ebnf
Block               = "{" { Statement } "}" ;
(* #3539: Hoechstens 500 Blockebenen ineinander. Darueber meldet der Parser
   "Blockverschachtelung zu tief" und ueberliest den Block, statt lyxc zum
   Stacküberlauf zu bringen. Dieselbe Grenze gilt fuer Klammern (ParseExprPrec),
   fuer else-if-Glieder je Kette und fuer Indexglieder je Ausdruck. Die tiefste
   Verschachtelung im Bestand (src/, std/) liegt bei 15 Ebenen. *)

Statement           = Block
                    | Directive
                    | ConstDecl
                    | VarDecl
                    | StaticDecl
                    | TupleVarDecl
                    | NestedFnDecl
                    | EnergyAttr
                    | AssignStmt
                    | IncDecStmt
                    | CompoundAssignStmt
                    | IfStmt
                    | DecisionIfStmt
                    | WhileStmt
                    | ForStmt
                    | ParallelForStmt
                    | ScopeStmt
                    | SpawnStmt
                    | RepeatStmt
                    | SwitchStmt
                    | MatchStmt
                    | TryStmt
                    | ThrowStmt
                    | ReturnStmt
                    | BreakStmt
                    | ContinueStmt
                    | DeferStmt
                    | DeleteStmt
                    | MoveStmt
                    | AsmStmt
                    | PoolStmt
                    | DiscardStmt
                    | ExprStmt ;

(* #2935: Die Zerlegung ist in Abschnitt 5 als TupleVarDecl definiert und
   dort oben in dieser Aufzaehlung eingehaengt. Bis 1.2.61F stand hier eine
   zweite Regel `TupleUnpackStmt`, die dieselbe Sache zweimal und beide Male
   falsch beschrieb: nur `var` statt VarKind, und `{ "," Ident }` fuer beliebig
   viele Namen. Gemessen mit 1.2.61F: `var`, `let` und `co` gehen alle, `_` ist
   an jeder der beiden Stellen erlaubt, und drei Namen melden
   `Parse error: expected :=, got ','` -- es sind GENAU ZWEI, so wie
   TupleVarDecl es sagt. Die Zerlegung gibt es nur im Rumpf -- bis 1.2.62A
   nahm der Parser sie auf Modulebene an und verwarf sie ersatzlos, es entstand
   KEINER der beiden Namen und gemeldet wurde nichts (#2940); seither weist
   sema sie dort mit eigener Meldung an der Deklaration ab. Auf Modulebene ist
   die Zerlegung nicht umgesetzt. Ebenfalls bis 1.2.62A wurde
   die rechte Seite nicht auf "liefert ein Paar" geprueft -- `var a, b := 7;`
   uebersetzte und `b` wurde still 0 (#2941); seither muss sie nachweislich
   zwei Werte liefern (siehe Abschnitt 5). Beides steht hier nicht in der
   Grammatik: die Regel nennt die gewollte Form. *)

(* WP-BC-09 / #2952 / #3342: pool { ... } ist eine ARENA je Block. Gelesen wird
   ein gewoehnlicher Block (ParseBlock); der Codegen ruft am Eintritt
   AllocPoolBeginn() und am Blockende AllocPoolEnde(token) aus std.alloc (x86 in
   CGN_POOL, die IR-Ziele in lowerPool). Dazwischen kommt JEDES alloc()/
   allocZeroed() -- auch in gerufenen Funktionen -- aus einer Arena, die am Ende
   des Blocks ganz zurueckgegeben wird (munmap); free() auf ein Arenastueck ist
   ein No-op. Schachtelung gilt: der innere Block gibt nur seine Arena frei.
   Gemessen: 20 000 Bloecke zu je 800 KB laufen unter 400 MB Adressraum, dasselbe
   Programm ohne `pool` nicht (tests/pool_arena_3342_test.sh, x86, arm64, riscv64).

   Grenzen -- sie sind der Vertrag, nicht Zufall:
   - `pool` braucht `import std.alloc;`; sonst meldet sema es.
   - Ein Zeiger aus der Arena ist nach dem Blockende ungueltig (Arena-Vertrag).
   - Erfasst werden alloc()/allocZeroed() (auch in gerufenen Funktionen) sowie
     `new`, Array-Literale und StrNew, die im Block selbst stehen (#3432). Was
     eine gerufene Funktion per `new`/Literal/StrNew anlegt, und jedes mmap,
     geht daran vorbei.
   - Der Block darf nicht per return, throw, `?` oder break/continue aus einer
     Schleife AUSSERHALB des Blocks verlassen werden -- sema weist es ab, statt
     die Arena zu verlieren. break/continue in einer Schleife INNERHALB des
     Blocks sind erlaubt. Ein throw im Block gilt nur dann als gefangen, wenn
     ein try IM Block ihn faengt (catch ohne Typ, oder eine Klausel mit der
     Typkennung des Wurfs, #3423); sonst weist sema ab. Eine Ausnahme, die ein
     gerufener Zwischenrahmen hinausreicht, umgeht AllocPoolEnde; in einem
     Programm mit `pool` merkt sich jedes try den Stand der Pool-Kette
     (AllocPoolStand) und gibt am Landepunkt zurueck, was danach angelegt wurde
     (AllocPoolZurueck, #3423; tests/pool_reste_3423_test.sh).
   - Je Faden (#3477, Linux x86-64/arm64/riscv64): jeder Faden sieht nur seine
     eigenen Bloecke. Auf den anderen Zielen bricht AllocPoolBeginn ab, wenn
     schon ein Thread gestartet wurde.
   - Ziele ohne Freigabe weisen den Block laut ab: wasm32 (Bump-Heap) und lyxos
     (munmap ohne Wirkung); i386/arm32 kennen panic nicht, das AllocPoolBeginn
     braucht. Bis 1.3.5H war es auf x86/lyxos ein wirkungsloser Block und brach
     auf arm64/riscv64/wasm32 mit "kennt Opcode 115 nicht" ab. *)

PoolStmt            = "pool" Block ;

AssignStmt          = LValue ":=" Expr [ ";" ] ;

IncDecStmt          = LValue ( "++" | "--" ) [ ";" ] ;

(* Compound assignment: `x += y` wirkt wie `x := x + y` (ebenso -= *= /= %=, und
   `x++` / `x--` wie `x += 1` / `x -= 1`), mit EINEM Unterschied (#3515): das
   Ziel wird nur einmal ausgewertet. Jeder Aufruf im Index oder in der
   Objektkette des Ziels (`a[i()] += v`, `obj().f++`, `m[k()] -= 1`) laeuft
   genau einmal, von links nach rechts, VOR dem Lesen des alten Werts und vor
   der rechten Seite. Gelesen und geschrieben wird dasselbe Element. *)
CompoundAssignStmt  = LValue ( "+=" | "-=" | "*=" | "/=" | "%=" ) Expr [ ";" ] ;

IfStmt              = "if"
                      "(" Expr ")"
                      Block
                      [ "else" ElseBranch ] ;

ElseBranch          = IfStmt | Block ;

(* #3690, Epic #3688: exakte Entscheidung an einer numerischen Schwelle.
   Die Markierung ist KEIN Attribut im Sinn von "aendert nie die Semantik":
   sie waehlt, WAS verglichen wird (die mathematische Referenz der
   num-Funktion statt ihres gerundeten f64-Ergebnisses). Wer sie entfernt,
   aendert das Verhalten. *)
DecisionIfStmt      = "@decision" "(" "exact" ")" "if"
                      "(" Ident "(" Ident ")" DecisionRelop [ "-" ] DecisionNumber ")"
                      Block [ "else" Block ] ;
DecisionRelop       = ">=" | ">" | "<=" | "<" | "==" | "!=" ;
(* Dezimalziffern mit hoechstens einem Punkt: kein Exponent, kein Suffix,
   keine Basis (0x/0b), kein Trennzeichen "_". *)
DecisionNumber      = Digit { Digit } [ "." Digit { Digit } ] ;

(* Diagnosen: DEC001 Modus, Position, doppelte Markierung. DEC002 die
   mathematische Herkunft fehlt (gespeicherter Wert, fremde Funktion).
   DEC003 Form oder Ausdruck ausserhalb des Umfangs. DEC004 Seiteneffekt,
   moeglicher Abbruch oder Bereich nicht an der Stelle bewiesen. DEC005
   Referenz undefiniert. DEC006 Nachweis oder Ressourcen reichen nicht.
   DEC007 Ziel, Attributkombination oder Profil nicht freigegeben. DEC008
   die Gegenpruefung widerspricht dem Plan (Compilerfehler).
   Jeder nicht freigegebene Ausgabepfad meldet DEC007 und erzeugt nichts.

   Freigegeben: ein ausfuehrbares Programm fuer linux-x86_64 (Schnellweg),
   linux-arm64, linux-riscv64 und lyxos (IR-Weg), jede Optimierungsstufe; die Funktion ist eine num-Funktion derselben oder
   einer importierten Unit mit genau einem ganzzahligen Parameter; die Stelle
   darf auch in einer importierten Quell-Unit stehen. Es gibt keinen Plan-Cache:
   jede Uebersetzung leitet die Grenze neu ab. Eine .lyu traegt dafuer je
   num-Funktion die Formel als Quelltext (Art 21), sie wird beim Einbinden neu
   geprueft; fehlt sie: DEC002.
   Schutzattribute: @flight_crit, @dal, @integrity und @redundant sind DEC007
   (der direkte Vergleich liefe an Voter und Pruefungen vorbei). @wcet zaehlt
   weiter den ersetzten Aufruf (obere Schranke), @stack_limit misst das
   erzeugte Programm, @energy aendert am Vergleich nichts. Profile: `precision, bits: 53`, `fixed, width: 32, frac: F`
   und `adaptive, bits: 24, max_bits: 53`. `precision, bits: 24` ist DEC007.

   Grad 2 (x*x, konstante Divisoren): keine einzelne Grenze. lyxc setzt
   `f(x) >= T_hi || (f(x) >= T_lo && P(x) >= 0)` (je Operator entsprechend)
   ein; T folgt aus @accuracy und dem Bereich, P ist das Ganzzahlpolynom mit
   dem Vorzeichen von Y - t, in int64 belegt (sonst DEC006). Grad ueber 2 und
   veraenderliche Divisoren sind DEC003; unter @wcet ist es DEC007. Fuer die
   Abbruchfreiheit gilt der folgende Absatz unveraendert.

   Abbruchfreiheit: bei affinem Y entfaellt der Aufruf und mit ihm seine
   Abbrueche; der Filter (Grad 2) ruft die Funktion auf, die deshalb ebenso
   nicht abbrechen darf. Kann die
   Wertfunktion fuer eine Eingabe des Bereichs abbrechen (Divisor null,
   int32-Ueberlauf bei fixed, NUM_ACCURACY_UNPROVEN bei adaptive), meldet die
   Stelle DEC004. lyxc rechnet dafuer jede Eingabe durch, hoechstens 200000;
   darueber DEC004 (bei precision entfaellt das, wenn kein Divisor vom
   Parameter abhaengt).

   Semantik: die Bedingung ist wahr genau dann, wenn Y(x) OP t gilt -- Y die
   exakt gerechnete Funktion (ohne die abschliessende `as f64`), t das
   Dezimalliteral als Bruch (20.3 und 20.30 sind gleich, -0 ist 0). lyxc
   rechnet bei affinem Y die Schwelle zur Uebersetzungszeit zurueck und emittiert
   `x OP grenze` oder eine Konstante; die Funktion wird an der Stelle nicht
   aufgerufen (damit entfaellt dort auch die Pruefung des Rundungsmodus).

   Bereich an der Stelle: weil der Aufruf entfaellt, muss der Typ des
   Arguments (lokale Variable mit Startwert oder Parameter, Bereichstyp dieser
   Unit oder schmaler Ganzzahltyp) im Parameterbereich liegen, sonst DEC004.
   Ebenso DEC004, wenn im Gueltigkeitsbereich `@name`, asm, eine
   verschachtelte Funktion oder ein Lambda steht, der Wert @volatile ist oder
   einem Lambda als Parameter gehoert. Abhilfe: `var r: Raw := x;` davor. *)

WhileStmt           = "while"
                      "(" Expr ")"
                      LoopRumpf ;

LoopRumpf           = Block
                    | LoopLimit Block [ ExhaustedBlock ] ;

LoopLimit           = "limit" "(" ConstExpr ")" ;

ExhaustedBlock      = "exhausted" Block ;

(* limit(N) begrenzt die Zahl der DURCHLAEUFE des Rumpfes, einschliesslich:
   N sind erlaubt, N+1 bricht mit panic ab. Die Schranke wird durchgesetzt,
   nicht nur vermerkt -- sie ist das Mittel, die Endlichkeit einer Schleife
   zuzusichern, und ein ungeprueftes Versprechen sagt darueber nichts aus.
   N muss zur Uebersetzungszeit feststehen (Literal oder `con`); der Zaehler
   beginnt bei jedem EINTRITT in die Schleife neu. `limit` ist ein weiches
   Schluesselwort, siehe Abschnitt 2.2. (#1103)

   #3201: Die Schranke gibt es an ALLEN Schleifenformen. N ist ein
   Ganzzahlliteral oder der Name eines `con`. Mit `exhausted` entfaellt der
   Abbruch: beginnt nach N Durchlaeufen ein weiterer, endet die Schleife und
   der Block laeuft genau einmal. Nach `break`, `return` oder regulaerem Ende
   laeuft er nicht; ein mit `continue` beendeter Durchlauf zaehlt. Variablen
   des Rumpfes und die Laufvariable sind im Block nicht sichtbar; `break` und
   `continue` darin meinen die UMGEBENDE Schleife (ohne sie: Fehler; `break`
   darf auch einen umgebenden `switch` verlassen). `exhausted` ohne `limit`
   ist ein Fehler, ebenso `limit(0)` an `repeat`. Ein Funktions- oder
   Lambda-Rumpf liegt in keiner umgebenden Schleife. Im C-artigen `for` mit
   leerem Schritt beginnt `limit(` die Schranke, nicht einen Aufruf. *)

ForStmt             = ForRangeStmt
                    | ForCStyleStmt ;

ForRangeStmt        = "for"
                      ( Ident
                        ( ":=" Expr ( "to" | "downto" ) Expr [ ForSchritt ]
                        | "in" Expr ".." Expr [ ForSchritt ]
                        | "in" Expr "downto" Expr [ ForSchritt ]
                        | "in" "range" "(" Expr [ "," Expr ] ")"
                        | "in" Ident )
                      | Ident "," Ident "in" Ident )
                      [ "do" ]
                      LoopRumpf ;

ParallelForStmt     = "parallel" "for" Ident ":=" Expr "to" Expr [ "do" ] Block ;

(* #3146: Thread-Parallelitaet ueber std.rt (`import std.rt.muster;` noetig).
   Wird zum Aufruf `RtParallelForCl(a, b, fn(i: int64) Block)`; a..b
   EINSCHLIESSLICH wie bei `for`. Kehrt zurueck, wenn alle Aufrufe fertig sind.
   NICHT die SIMD-Form `parallel Array<T>(n)` (Ausdruck/Typ, Datenparallelitaet
   in einem Faden); `parallel for` beginnt eine Anweisung.
   Der Rumpf ist ein Lambda: aeussere Locals sind by value erfasst. Daher
   abgewiesen: Schreiben (`:=`, `+=`, `++`), `@`, `push`/`pop` auf ein
   aeusseres Local sowie `return`, `break`, `continue`, `throw`, die den Rumpf
   verlassen. Modulvariablen (ueber die atomic-Builtins) und Elemente/Felder sind geteilt.
   Kein `downto`, kein `step`. Laeuft auf x86-64, arm64 und riscv64 (Linux,
   #4027). Startet der Pool nicht (z. B. Cache-Zeilenlaenge weder ueber CPUID
   noch ueber sysfs bestimmbar), bricht das Programm mit Meldung ab. *)

ScopeStmt           = "scope" Ident Block ;
SpawnStmt           = "spawn" Expr [ ";" ] ;

(* #3173: strukturierte Nebenlaeufigkeit (`import std.scope;` noetig). `scope`
   und `spawn` sind weiche Woerter; `spawn` gilt nur im Block eines `scope`.
   Ident ist eine vorhandene int64-Variable: sie erhaelt nach dem Block den
   ersten Fehlerwert in Startreihenfolge (0 = keiner). Expr ist ein
   `closure(): int64`; ein Lambda braucht `: int64`. Am Blockende wartet das
   Programm auf ALLE Aufgaben. `return`/`break`/`continue`/`throw` aus dem
   Block sind abgewiesen (sie uebersprangen das Warten); eine Ausnahme aus
   einem GERUFENEN Code durchquert den Block ohne Warten. Je Aufgabe ein
   Thread (std.thread). Fehler sind Rueckgabewerte: ein Signal im Thread
   (Division durch null) beendet weiter den Prozess. *)

DeleteStmt          = "delete" Ident { "." Ident } "[" Expr "]" [ ";" ] ;
(* #4032: auch ein Map-Feld (`delete o.m[k]`, `delete self.m[k]`); ein nie
   zugewiesenes Feld bricht mit "Map-Feld nicht initialisiert" ab. *)

MoveStmt            = "move" Ident "to" Ident [ ";" ] ;

(* #2908: `move q to g;` verschiebt den Wert der Quelle q in die Modulvariable g,
   die mit `region NAME` in einer Speicherregion liegt (bei `@redundant` in allen
   drei Zellen). `move` ist ein weiches Wort: nur `move Ident to Ident` am
   Anfang einer Anweisung ist ein move; `move(x)` und `move := 1` bleiben, was
   sie waren.
   Quelle: die naechste lokale Deklaration vor dem move, sonst ein Parameter, sonst
   eine Modulvariable -- diese nur, wenn sie nicht `pub` ist, der move in `main`
   steht, `main` nirgends gerufen wird und keine andere Deklaration der Datei sie
   nennt. Beide Seiten haben denselben ausdruecklich angegebenen skalaren Typ;
   kein `@q`.
   Stelle: eine Anweisung in einem Block, in einem Zweig (`if`) oder in einer
   Schleife (`while`, `for`). Zwischen Deklaration der Quelle und move darf keine
   Schleife liegen; liegt die Deklaration selbst in einer Schleife, braucht sie
   einen Anfangswert. Nicht in Ausdruck, match, try, repeat oder Abschluss.
   Die Quelle ist danach UNGUELTIG (moved-out): jede Nennung in einer spaeteren
   Anweisung bis zum Ende ihres Blocks (auch eine Zuweisung) sowie jede Nennung in
   einem `defer` oder Abschluss des Rumpfs ist ein Fehler. Der andere Zweig
   desselben `if` darf sie nennen.
   Nach dem Schreiben liest der Code JEDE Zelle des Ziels zurueck und vergleicht
   sie mit dem Wert. Eine Abweichung zaehlt `MoveFehler()` hoch und ruft, wenn das
   Profil `handler=NAME` nennt, die parameterlose Funktion NAME. Mit `fault hard`
   bricht das Programm stattdessen ab (x86-64: SIGILL, Exit 132; IR-Ziele:
   Meldung, Exit 1). Der Parser erzeugt den Aufruf `__lyx_move(q, g)`, mit
   Handler `if (__lyx_move(q, g) != 0) { NAME(); }`. *)

(* #3172 / #2831: Schleifen ueber eingebaute Sammlungen.

   `for x in S`     S ist ein Array vom Typ `T[N]`, `[N]T`, `array<T>`,
                    `array[T]` oder `Ansicht<T>`.
   `for k, v in m`  m ist eine `Map<K,V>`. ZWEI Namen heissen immer Schluessel
                    und Wert; eine Form Index+Wert fuer Arrays (`for i, s in
                    scores`) gibt es nicht und wird abgewiesen.
   `delete m[k]`    entfernt den Eintrag zu k; fehlt k, geschieht nichts. Es ist
                    eine Anweisung ohne Wert. Erlaubt ueberall, wo auch
                    `m[k] := v` erlaubt ist (auch an einer mit `let` gebundenen Map).

   AUFLOESUNG (#3838). S und m duerfen sein: Variable, Parameter,
   Modulvariable, Feld (`self.items`, `o.a.b`, auch geerbt), Element
   (`rows[i]`), Aufruf- oder Methodenergebnis, Teilbereich `a[lo..hi]` (ohne
   Ansicht-Kopie, Grenzen EINSCHLIESSLICH, beide beim Eintritt festgehalten).
   Ihr Typ steht in DIESER Datei VOR der Schleife oder -- seit #4016 -- in
   einer importierten Unit (`pub`): Felder, Methoden- und Funktionsergebnisse
   importierter Typen, Felder und Ergebnisse generischer Klassen, importierte
   mehrdimensionale Arrays, Aufruf mit Ergebnis `[N]T`. Eine importierte Map
   stuerzt auf arm64/riscv64 noch beim Lesen ab, unabhaengig von der Schleife.
   Ist der Typ nicht bestimmbar, ist das ein Fehler. Mehrdimensional
   `[N][M]T`: x ist eine Zeile `[M]T` (Kopie).

   EINMAL. Ein Aufruf in S laeuft genau einmal. Ein dynamisches Array aus Feld,
   Element oder Aufruf wird beim Eintritt als Verweis festgehalten. Ein festes
   `[N]T` wird je Durchlauf ueber den Ausdruck gelesen; seine Namen (Basis,
   Index) duerfen im Rumpf nicht zugewiesen werden.

   WERT. x, k und v sind Kopien wie bei `var x: T := S[i]` (bei Structs der
   Inhalt). Zuweisen ist erlaubt und aendert die Sammlung nicht. Sie gelten nur
   im Rumpf. `break` und `continue` wirken wie in jeder Zaehlschleife.

   REIHENFOLGE. Arrays in Indexfolge. Die Folge einer Map ist nicht zugesichert.
   Die Durchlaufzahl steht beim Eintritt fest; eine leere Sammlung laeuft
   nullmal.

   VERAENDERN IM RUMPF. Abgewiesen werden: eine Zuweisung an S bzw. m, `push`
   und `pop` auf S, `delete m[...]`, und jedes Schreiben in m ausser `m[k]` mit
   dem unveraenderten Schleifenschluessel (sonst koennte die Map wachsen).
   Geprueft wird nur der direkte Zugriff. Aendert eine gerufene Funktion oder
   ein zweiter Name die Sammlung, ist undefiniert, welche Elemente die Schleife
   noch besucht.

   @wcet. `T[N]` ist nachweisbar. Bei `array<T>` und `Map` haengt die
   Durchlaufzahl an der Laufzeit; die Analyse meldet „nicht nachweisbar".

   IMPORT. Map-Schleife und `delete` rufen `std.mapops`; der Compiler importiert
   die Unit selbst. `for c in s` ueber `pchar` ist nicht Teil der Sprache. *)

ForSchritt          = "step" ConstExpr ;

(* Vier Schreibweisen, zwei Bedeutungen der oberen Grenze:
   `:= a to b`, `in a..b` und `in a downto b` laufen EINSCHLIESSLICH bis b,
   `in range(a, b)` AUSSCHLIESSLICH bis b (`range(n)` beginnt bei 0). `in a..b`
   gab es bis 1.0.13S nicht -- der Parser wies es ab, obwohl `in` und `..` als
   Ausdruck beide existieren (#1129).

   #2832: Rueckwaerts laeuft `downto`, und zwar jetzt in BEIDEN Schreibweisen
   -- `for i in 10 downto 1` ist dieselbe Schleife wie `for i := 10 downto 1`.
   Die Richtung steht am Schluesselwort, nicht am Vorzeichen der Schrittweite.

   `step K` gibt die Schrittweite an. K ist ein KONSTANTENausdruck: die
   Schrittweite geht in die Schranke von @wcet ein, und eine zur Laufzeit
   veraenderliche haette dort keine. K muss groesser als 0 sein -- eine Null
   wird GEMELDET und nicht auf 1 verbessert, denn sie waere eine Schleife ohne
   Ende. `step` ist ein weiches Schluesselwort (§2.2): ueberall sonst bleibt es
   ein gewoehnlicher Bezeichner, und im Baum ist es das rund ein Dutzend Mal. *)

ForCStyleStmt       = "for"
                      Ident
                      ":="
                      Expr
                      ";"
                      [ Expr ]
                      ";"
                      [ ForStep ]
                      [ ";" ]
                      [ "do" ]
                      LoopRumpf ;

ForStep             = LValue ( "++" | "--" | ":=" Expr ) ;

RepeatStmt          = "repeat"
                      Block
                      "until"
                      "(" Expr ")"
                      ( [ ";" ]
                      | LoopLimit ( [ ";" ] | ExhaustedBlock ) ) ;

SwitchStmt          = "switch"
                      "(" Expr ")"
                      "{"
                      { SwitchCase }
                      [ SwitchDefault ]
                      "}" ;

SwitchCase          = "case" ConstExpr ":" Block ;

SwitchDefault       = "default" ":" Block ;

(* #1232: Hier stand `{ Statement }`, also eine Anweisungsfolge ohne Klammern.
   Der Parser verlangt einen Block; `case 1: PrintLn("a"); break;` scheitert mit
   "expected {, got IDENT". Der Bestand hatte sich bereits nach dem Compiler
   gerichtet und schrieb ueberall Bloecke -- die Grammatik sagte etwas anderes
   zu, als der Compiler traegt. *)

(* Jeder Zweig muss mit `break` oder `return` enden; ein durchfallender Zweig
   wird gemeldet ("switch case may fall through"). Das kehrt das Verhalten von
   C bewusst um: dort faellt ein Zweig ohne `break` in den naechsten, und die
   haeufigste Fehlerquelle des Konstrukts ist genau das vergessene `break`.
   Die Regel ist eine semantische Pruefung; die Grammatik allein erzwingt sie
   nicht (#1104). *)

MatchStmt           = "match"
                      [ "(" ] Expr [ ")" ]
                      "{"
                      { MatchCase }
                      "}" ;

MatchCase           = "case"
                      Pattern
                      { "|" Pattern }
                      [ "if" Expr ]          (* Guard *)
                      "=>"
                      ( Expr | Block )
                      [ ";" ] ;

(* Dieselbe Form ist auch als Ausdruck verwendbar (Abschnitt 15,
   PrimaryExpr -> MatchExpr) und liefert dann den Wert des getroffenen
   Fallrumpfes; trifft kein Fall, ist das Ergebnis 0.

   Ein BLOCK als Fallrumpf traegt eine Anweisungsfolge -- das ist der Weg zu
   mehreren Schritten je Zweig, denn eine Zuweisung ist in Lyx kein Ausdruck.
   Als Ausdruck benutzt liefert ein Block den Wert seiner LETZTEN Anweisung,
   sofern das ein Ausdruck ist; sonst 0. *)

MatchExpr           = MatchStmt ;

(* Korrekturen gegenueber frueheren Fassungen dieses Dokuments:
   - Der Guard (`case p if cond => ...`) fehlte hier ganz, existiert aber.
   - Ein `MatchDefault` mit dem Wort `default` gibt es NICHT -- der Parser
     erwartet `case`. Der Auffangfall wird als `case _ =>` geschrieben.
   - Der Fallrumpf durfte bis 1.0.11C nur ein AUSDRUCK sein; seit #1024 ist
     auch ein Block zugelassen. *)

TryStmt             = "try"
                      Block
                      { "catch" [ "(" Ident [ ":" Type ] ")" ] Block }
                      [ "finally" Block ] ;
(* - Die Bindung ist seit #1147 lesbar: `catch (e: int64)` legt `e` im
     catch-Block an und traegt den geworfenen Wert. Sie verdeckt eine
     gleichnamige aeussere Variable NUR im Rumpf. Bis 1.0.15A wies der Parser
     die Typangabe ab und band den Bezeichner nicht.
   - Die Typangabe darf fehlen; der geworfene Wert ist dann `int64` (das rohe
     Maschinenwort).
   - Mehrere catch-Klauseln (#2835) waehlen nach dem TYP des geworfenen Werts
     aus: die Klauseln werden der Reihe nach geprueft, die erste passende
     laeuft. Die Klausel ohne Typ faengt alles und steht zuletzt. Eine
     Klausel mit Typ, zu der kein Wurf passt, laesst den Wurf weiterlaufen
     (finally, dann aeusserer Handler). Doppelte Typen, eine Klausel ohne Typ
     vor einer anderen und ein Wurf ohne bestimmbaren Typ werden gemeldet.
   - Der Typfilter gilt, sobald es mehrere Klauseln gibt oder eine Klausel
     einen anderen Typ als int64 traegt. `catch (e: int64)` allein faengt
     weiter alles, wie bisher.
   - Die Fangvariable traegt den Typ aus `catch (b: T)` auf allen Zielen
     (#3293): `PrintLn(b)` bei `catch (b: pchar)` geht auf x86, arm64 und riscv
     gleich. Bis 1.3.5D lief das auf den IR-Zielen nur mit Struct-Typen.
   - OHNE catch faengt der try-Block nichts: `finally` raeumt auf, danach geht
     die Ausnahme WEITER zum naechsten Handler, und findet sie keinen, endet
     das Programm mit 1. Bis 1.0.16G war sie verschluckt -- das finally lief,
     der Code dahinter ebenfalls, und das Programm meldete rc=0, wo der nackte
     `throw` mit rc=1 abbricht (#1242).
   - Alle Ziele senken try/catch/finally ab: x86-64 im eigenen Codegenerator,
     die IR-Ziele (arm64, riscv, wasm32, arm-cm4, lyxos, esp32) im gemeinsamen
     IR-Weg (#3159). Dort gilt: return, break und continue aus einem try mit
     finally werden laut abgewiesen (#3159). Der Typfilter (#2835) laeuft auf
     allen Zielen gleich. Ein Struct-Wurf (Bezeichner mit Struct-Typ) kopiert
     seine Nutzlast in den dauerhaften Bereich; die Fangvariable bekommt den
     Struct-Typ und liest ihre Felder (#2835 Stufe B). Freistehende Ziele
     (arm-cm4, esp32) haben keinen Allokator und weisen das laut ab. Ein Wurf
     ohne bestimmbaren Typ (z. B. Aufruf) wird mit Typfilter laut abgewiesen. *)

ThrowStmt           = "throw" Expr [ ";" ] ;

(* Findet der Wurf keinen Handler, endet das Programm mit 1. Auf den IR-Zielen
   ist das der Abbruch ueber IRO_THROW (bis 1.0.16G erzeugte `throw` dort gar
   keinen Code und war ein No-op, #1281). Auf xtensa wird der unbehandelte
   `throw` laut gemeldet (#3159): dort fehlt eine gepruefte Trap-Kodierung. *)

ReturnStmt          = "return" [ Expr ] [ ";" ] ;
(* #3576: In einer Funktion OHNE Rueckgabetyp ist `return` ohne Wert gemeint,
   wenn das `;` fehlt. Der Ausdruck in der Folgezeile wird dort NICHT als
   Rueckgabewert gelesen: der Parser meldet "`;` fehlt nach `return`". Mit
   Rueckgabetyp bleibt der Umbruch gueltig. *)

BreakStmt           = "break" [ ";" ] ;

(* #3513: `break` verlaesst die innerste umgebende Schleife, `switch`- ODER
   `match`-Anweisung. Ein `break` in einem Fallrumpf beendet also nur den
   `match`, nicht die Schleife darum; `continue` gilt immer der Schleife.
   Gleich auf allen Zielen. *)

ContinueStmt        = "continue" [ ";" ] ;

DeferStmt           = "defer" Statement ;

(* Die angemeldete Anweisung laeuft beim Verlassen des Rahmens in LIFO-Reihen-
   folge -- auf dem `return`-Weg, bei `break`/`continue` aus einer Schleife und
   seit 1.0.16G auch dann, wenn die Funktion per `throw` verlassen wird. Bis
   dahin uebersprang genau der Ausnahmeweg die Kette: ein `defer CloseFile(fd)`
   leckte still im Fehlerfall, also in dem einzigen Fall, fuer den man es
   schreibt (#1241). NICHT erfasst ist der DURCHLAUFENE Rahmen: wirft eine
   gerufene Funktion, springt die Ausnahme ueber die Zwischenrahmen hinweg zum
   Handler, und deren defers laufen nicht -- die Kette ist zur Uebersetzungszeit
   bekannt, die erreichte Tiefe eines fremden Rahmens dagegen nicht.

   Die Argumente eines angemeldeten Aufrufs werden bei der ANMELDUNG
   ausgewertet, nicht beim Ablauf: `var x := 1; defer z(x); x := 2;` ruft
   `z(1)` auf. Die Funktion selbst wird beim Verlassen aufgerufen. Gemessen auf
   x86-64, arm64 und riscv64. *)

AsmStmt             = "asm" "{" { StringLiteral }
                      [ ":" [ AsmOperandList ] [ ":" [ AsmOperandList ] ] ] "}" ;
AsmOperandList      = AsmOperand { "," AsmOperand } ;
AsmOperand          = ( "out" | "in" ) "(" StringLiteral "," Expr ")" ;

ExprStmt            = Expr [ ";" ] ;

(* #3436: `discard` verwirft den Rueckgabewert eines Aufrufs ausdruecklich.
   Gegenstueck zu @must_use. Nur ein Funktionsaufruf ist zulaessig; ein
   anderer Ausdruck wird abgewiesen. Der Knoten ist ein ExprStmt mit
   iVal 1; die Verwerfen-Pruefung der Sema schweigt dort. *)
DiscardStmt         = "discard" Expr [ ";" ] ;
```

## 12.0 Semikolon (#3514)

`[ ";" ]` in einer Regel heisst: der Compiler nimmt die Form mit und ohne
Semikolon an.

**Pflicht** (ohne `;` abgewiesen, `expected ;`): `DimDecl`, `UtypeDecl` und
beide Trenner im Kopf von `ForCStyleStmt`.

**Ueberlesen statt Pflicht:** Bei `UnitDecl` und `ExternFnDecl` liest der
Parser beliebige Token still bis zum naechsten `;`. Die Regeln nennen die
gemeinte Form; die Abweichung steht in Abschnitt 20.1.

Ein Zeilenumbruch hat keine Bedeutung. Ohne `;` liest der Parser den Ausdruck
weiter, solange das naechste Token ihn fortsetzen kann: `var x: int64 := 5`
gefolgt von `-1;` ergibt 4. `return` ohne Wert braucht `;` oder `}` dahinter,
sonst wird das Folgende zum Rueckgabewert -- auch in einer Funktion ohne
Rueckgabetyp. Ein `;` allein ist keine Anweisung und wird abgewiesen.

## 12.2 Inline-Assembly Rule (WSP-05)

```text
### Operandenbindung (#1324)

Nach den Mnemonics koennen zwei durch `:` getrennte Abschnitte folgen: zuerst
die AUSGABEN, dann die EINGABEN — dieselbe Reihenfolge wie bei GCC. Beide
Abschnitte duerfen leer sein (`asm { "..." : : in("dx", p) }`).

Jeder Operand nennt sein Register AUSGESCHRIEBEN, nicht als
Constraint-Buchstaben: es gibt keinen Registerzuteiler, und ein Buchstabe
wuerde eine Wahl versprechen, die niemand trifft.

    asm { "in eax, dx" : out("eax", wert) : in("dx", port) }

* `in("<reg>", <Ausdruck>)` — der Ausdruck wird VOR dem Block ausgewertet und
  in das Register gelegt. Mehrere Eingaben werden erst vollstaendig berechnet
  und danach verteilt; die Auswertung der zweiten kann die erste also nicht
  zerstoeren.
* `out("<reg>", <Variable>)` — NACH dem Block wird das Register in die
  Variable geschrieben. Ziel ist eine lokale oder globale Variable.

Erkannt werden rax/rcx/rdx/rbx/rsi/rdi samt ihren 32-, 16- und 8-Bit-Namen
(eax, ax, al, ...). Geladen wird immer 64 Bit; welcher Teil benutzt wird,
entscheidet die Instruktion im Block. Ein unbekannter Registername wird
gemeldet.

Die Bindung gilt derzeit fuer den x86-64-Weg (ELF, macOS, Windows). Auf den
IR-Zielen weist ein Block mit Portbefehl laut ab, statt etwas Halbes zu
erzeugen.

"asm" is a soft keyword: it is recognized as AsmStmt only when an identifier
token with text "asm" appears in statement position and is immediately followed
by "{". Otherwise "asm" remains a normal identifier.

Each StringLiteral in the block is one instruction mnemonic. The accepted
mnemonic set is ARCHITECTURE-SPECIFIC (chosen by the compilation --target):

    x86-64 / lyxos : cli sti hlt nop pause cpuid iretq wbinvd invd sfence
                     lfence mfence rdtsc ud2 int3 leave ret
                     in eax, dx / in al, dx / out dx, eax / out dx, al  (#1324)
                     "lgdt [rdi]" "lidt [rdi]" "invlpg [rdi]"
    arm64          : nop wfi wfe sev sevl yield isb dsb dmb svc brk hlt ret eret
    arm-cm4 (Thumb): nop wfi wfe sev yield isb dsb dmb svc bkpt "cpsid i" "cpsie i"
    riscv (linux)  : nop wfi fence fence.i ecall ebreak mret sret
    xtensa (esp32) : nop

A mnemonic not in the target's set is a hard compile error (no silent NOP).
Mnemonics from a different architecture are therefore rejected. The block is
never removed by optimization (each instruction has a side effect).
```

## 12.1 If/Else Binding Rule

```text
The then-branch of an IfStmt SHALL always be a Block.

An "else" branch binds to the nearest preceding IfStmt that does not already have an else branch.

Because the then-branch requires a Block, the classic dangling-else example

    if (a) if (b) { f(); } else { g(); }

is syntactically invalid in Lyx.

The valid form is:

    if (a) {
        if (b) { f(); } else { g(); }
    }
```

---

# 13. LValues

```ebnf
LValue              = [ ModulQualifier ] Ident { LValueSuffix } ;

LValueSuffix        = "." Ident
                    | "[" Expr "]"
                    | "^" ;                  (* #2837: `p^ := v`, `p^.feld := v` *)
```

---

# 14. Patterns

```ebnf
Pattern             = LiteralPattern
                    | RangePattern
                    | IdentPattern
                    | EnumPattern
                    | WildcardPattern
                    | TuplePattern
                    | StructPattern ;

LiteralPattern      = Literal ;

RangePattern        = RangeBound ".." [ RangeBound ] ;

(* RangeBound ist in Abschnitt 7 definiert (bei RangeClause) und gilt hier
   unveraendert. Bis 1.2.61F stand die Regel hier ein zweites Mal, wortgleich
   (#2933). *)

(* #1113: Grenzen sind EINSCHLIESSLICH, wie beim Bereichstyp in Abschnitt 7.
   Die obere Grenze darf fehlen (`case 13001.. =>`), die untere nicht. Bei
   Ueberschneidung gewinnt der ERSTE passende Zweig, wie bei den uebrigen
   Mustern auch; eine Luecke zwischen zwei Baendern faellt an den Wildcard und
   nicht an das naechstliegende Band. Ein Bereich ist auch als Alternative
   eines Or-Musters (`case 0..9 | 20..29`) und mit Guard verwendbar.

   Erzeugt werden zwei Vergleiche je Bereich, keine Sprungtabelle. *)

IdentPattern        = Ident ;

EnumPattern         = [ Ident "." ] Ident "(" PayloadBinding { "," PayloadBinding } ")"
                    | Ident "." Ident ;   (* z. B. Ok(v), Color.Green *)

PayloadBinding      = Ident | "_" ;

(* #3164: INNERHALB der Klammern steht nie ein Verweis, sondern immer ein
   Bindungsname (oder `_`). Die Zahl der Bindungen ist die Zahl der Felder der
   Variante. Ein Zweig mit Guard zaehlt bei der Vollstaendigkeitspruefung eines
   Enums mit Nutzlast nicht. *)

(* Erreichbar sind: LiteralPattern, WildcardPattern, IdentPattern (aufgeloest
   ueber Konstanten und Enum-Mitglieder), EnumPattern in qualifizierter Form
   (`Color.Green`), Guards und Or-Muster -- letztere auch mit Bezeichnern auf
   beiden Seiten.

   BINDENDE Muster (#2827; bis 1.3.9B waren sie nicht umgesetzt). Die Regel
   ist die Sichtbarkeit: benennt ein blanker Bezeichner eine sichtbare
   Variable, `con` oder ein Enum-Mitglied, ist er ein VERWEIS und wird
   verglichen wie bisher; benennt er nichts, BINDET er den Wert. Ein
   qualifizierter Name (`Color.Green`) bindet nie. Damit verdeckt eine Bindung
   nie etwas; ein vertippter Konstantenname wird zur Bindung und faellt auf,
   sobald danach noch ein Zweig steht (siehe unten).

   Binden duerfen: das Muster selbst (`case x =>`), Teilmuster eines Tupels
   und Feldmuster eines `struct` (`case P { t: x } =>`). Die Bindung traegt den
   Typ des Werts bzw. Felds (struct-Werte als Kopie); Tupelelemente sind
   `int64`, ausser das Subjekt ist ein Tupel-Literal. Array- und Map-Felder
   sind nicht bindbar und werden abgewiesen. Sie gilt nur in Guard und Rumpf
   ihres Zweigs, ist UNVERAENDERLICH, und derselbe Name zweimal in einem Muster
   ist ein Fehler. Ein unbewachtes `case x =>` faengt jeden Wert: es zaehlt fuer
   Vollstaendigkeit und Rueckgabepfade wie `case _`, und jeder Zweig dahinter
   wird als nicht erreichbar abgewiesen. Dasselbe gilt seit #3841 fuer ein
   unbewachtes `case _ =>`: es steht zuletzt. In Oder-Mustern gibt es keine
   Bindung (#3841: gemeldet). Tupel- und Strukturmuster laufen auf allen
   Zielen (#3841); Feld- und Oder-Muster nehmen negative Literale.

   Ein qualifiziertes Enum-Muster wird ueber den MITGLIEDSnamen aufgeloest --
   Enum-Mitglieder liegen in einer flachen Konstantentabelle. Der Typname davor
   dient der Lesbarkeit; zwei Enums mit gleichnamigen Mitgliedern kollidieren
   deshalb weiterhin.

   `match` ist Anweisung UND Ausdruck. Als Ausdruck liefert es den Wert des
   getroffenen Fallrumpfes; trifft kein Fall und gibt es keinen Default, ist
   das Ergebnis 0. *)

WildcardPattern     = "_" ;

TuplePattern        = "(" Pattern "," Pattern { "," Pattern } ")" ;

(* Umgesetzt seit 1.0.16I (#1250). Geprueft wird zuerst die LAENGE -- ein
   Muster mit zwei Teilen passt nicht auf ein dreielementiges Tupel --, dann
   Element fuer Element. Teilmuster sind ein Ganzzahlliteral (auch negativ),
   ein sichtbarer Name (Verweis), ein unbekannter Name (Bindung, #2827) oder
   `_`. Beliebig viele
   Teilmuster sind zulaessig, weil der Tupel-Ausdruck die Ablage eines
   Array-Literals hat; die Zweierschranke aus TupleType gilt nur fuer
   RUECKGABEwerte. Bis 1.0.16I fehlte das Muster ganz und die Meldung lautete
   `expected =>, got (`. *)

StructPattern       = Ident "{" [ FieldPattern { "," FieldPattern } ] "}" ;

FieldPattern        = Ident ":" ( IntLiteral | Ident | "_" ) ;

(* Struktur-Muster: `case P { t: 1, f: _ }`. Das Muster passt, wenn ALLE
   genannten Felder passen; nicht genannte Felder werden nicht geprueft.
   Der Feldwert ist ein Vergleich (Ganzzahlliteral oder `con`), `_` (Feld
   ungeprueft) oder eine BINDUNG: ein Bezeichner, der nichts benennt, bindet
   den Feldwert an diesen Namen und ist im Fallrumpf sichtbar. Die Lesart
   "Bezeichner = Verweis, wenn er einen kennt" ist dieselbe wie beim
   Enum-Muster.

   Ein unbekannter Typname oder Feldname wird gemeldet. Bis #1104 passte das
   Muster IMMER: der Sprung bei einem nicht passenden Feld ging auf die
   naechste Anweisung statt zum naechsten Fall, und der Vergleich lief
   ohnehin nie an. Ein `match` mit mehreren Struktur-Fallen nahm damit stets
   den ersten -- ohne Meldung.

   Als WERT ist dieselbe geschweifte Form seit #2826 ein Struktur-Literal
   (Abschnitt 15, StructLiteralExpr). *)
```

---

# 15. Runtime Expression Grammar

The runtime expression grammar is precedence-ordered. The lowest precedence is defined first.

```ebnf
Expr                = PipeExpr ;

PipeExpr            = NullCoalesceExpr
                      { "|>" PipeTarget } ;

PipeTarget          = Ident [ "(" [ PipeArgList ] ")" ]
                    | FieldPipelineTarget ;

FieldPipelineTarget = Ident "." Ident [ "(" [ PipeArgList ] ")" ] ;

PipeArgList         = "?" { "," Expr }
                    | Expr { "," Expr } ;

(* Der gepipte Wert wird VORANGESTELLT: `50 |> Clamp(0, 30)` heisst
   `Clamp(50, 0, 30)`. Steht ein `?` in der Liste, tritt der Wert an DESSEN
   Stelle und wird nicht zusaetzlich vorangestellt. Bis 1.0.16I fiel er ohne
   Platzhalter ersatzlos weg, und der Aufruf scheiterte an der Argumentzahl --
   benutzbar war `|>` damit nur ohne weitere Argumente oder mit `?` (#1253). *)

NullCoalesceExpr    = LogicalOrExpr
                      { "??" LogicalOrExpr } ;

(* `&&` und `||` werten KURZ: ist das Ergebnis nach der linken Seite bereits
   entschieden, wird die rechte gar nicht ausgewertet. Damit traegt das
   uebliche Null-Guard-Idiom `p != 0 && deref(p)`.

   Bis lyxc 1.0.11A war das nicht so -- beide Seiten wurden ausgewertet und
   danach verknuepft, wodurch genau dieses Idiom segfaultete. Siehe Issue
   #1023. Das Ergebnis ist in beiden Faellen 0 oder 1. *)

LogicalOrExpr       = LogicalAndExpr
                      { ( "||" | "or" ) LogicalAndExpr } ;

LogicalAndExpr      = BitwiseOrExpr
                      { ( "&&" | "and" ) BitwiseOrExpr } ;

(* `and`, `or` und `not` sind gleichwertige Schreibweisen zu `&&`, `||` und
   `!` -- gleiche Praezedenz, gleiche KURZSCHLUSSauswertung: die rechte Seite
   wird nur ausgewertet, wenn die linke sie nicht schon entscheidet (#1104). *)

BitwiseOrExpr       = BitwiseXorExpr
                      { ( "|" | "|~" ) BitwiseXorExpr } ;

(* `|~` ist BITWEISES NOR: `a |~ b` entspricht `~(a | b)`. Auf Ganzzahlen ist
   das nachrechenbar -- `12 |~ 10` = `~14` = `-15`.

   Auf WAHRHEITSWERTEN ist es KEIN logisches NOR, und das ist die Falle:
   `true |~ false` rechnet `~1` = `-2`, und alles ungleich 0 ist wahr. Wer
   logisches NOR meint, schreibt `not (a or b)`. Ein Test in
   `regression/operators/` hat sich genau daran verrechnet und war jahrelang
   gruen, weil sein Fall `false |~ false` = `-1` zufaellig ebenfalls wahr ist
   (#1819). Bis 1.0.x emittierte der Codegen fuer `|~` ausserdem gar nichts und
   lieferte still 0 -- der Operator stand in Lexer und Parser, aber in keinem
   Emit-Zweig. *)

BitwiseXorExpr      = BitwiseAndExpr
                      { "^" BitwiseAndExpr } ;

BitwiseAndExpr      = EqualityExpr
                      { "&" EqualityExpr } ;

EqualityExpr        = RelationalExpr
                      { ( "==" | "!=" ) RelationalExpr } ;

RelationalExpr      = ShiftExpr
                      { ( "<" | "<=" | ">" | ">=" | "in" ) ShiftExpr
                      | "between" ShiftExpr "and" ShiftExpr
                      | "overlaps" ShiftExpr } ;

(* "between" (#2810) prueft einen Bereich mit EINSCHLIESSENDEN Grenzen und ist
   damit derselbe Test wie `x in lo..hi`: der Parser bildet ihn genau darauf ab
   (NK_IN_EXPR ueber NK_RANGE). Daraus folgt beides, was das Lastenheft
   verlangt -- die einmalige Auswertung des linken Operanden und die Geltung in
   ConstExpr -- ohne eine zweite Umsetzung in den Backends. Verneint wird mit
   `!(a between lo and hi)`; ein `not between` gibt es nicht.

   "overlaps" (#2812) verlangt auf BEIDEN Seiten einen Bereich `a..b` mit
   oberer Grenze und ist wahr, wenn sich die beiden einschliessenden Bereiche
   beruehren: `a <= d && c <= b`. Auch das bildet der Parser auf vorhandene
   Knoten ab; jeder der vier Operanden steht dabei genau einmal im Baum. *)

ShiftExpr           = AdditiveExpr
                      { ( "<<" | ">>" | "<<<" | ">>>" ) AdditiveExpr } ;

(* "<<<" und ">>>" (#2820) rotieren zyklisch: herausgeschobene Bits kommen am
   anderen Ende wieder herein. Gerechnet wird auf 64 BIT -- der Maschinenbreite
   dieses Compilers --, und die Weite wird modulo 64 genommen. Schmalere Typen
   (i8..i32, u8..u32) liegen in Lyx ebenfalls in einem 64-Bit-Slot; eine
   Rotation ueber 8 Bit haette dort keinen Traeger, und `<<`/`>>` halten es
   genauso. Gleitkomma und Zeiger sind nicht zulaessig. *)

AdditiveExpr        = MultiplicativeExpr
                      { ( "+" | "-" | "+|" | "-|" ) MultiplicativeExpr } ;

MultiplicativeExpr  = PowerExpr
                      { ( "*" | "/" | "%" | "*|" ) PowerExpr } ;

(* "+|", "-|" und "*|" (#2817) SAETTIGEN statt umzuschlagen: statt eines
   Ueberlaufs ergibt sich die naechste Grenze des Typs (int64: MIN bzw. MAX).
   Welche Grenze, entscheidet das Vorzeichen der EINGABEN -- das des
   umgeschlagenen Ergebnisses ist gerade das falsche. *)

PowerExpr           = UnaryExpr [ "**" PowerExpr ] ;

(* "**" (#2822) ist RECHTSassoziativ: `2 ** 3 ** 2` ist `2 ** (3 ** 2)` = 512.
   Es bindet staerker als `*`, `/` und `%` und SCHWAECHER als die unaeren
   Operatoren: `-2 ** 2` ist `(-2) ** 2` = 4.

   Der Exponent ist IMMER ganzzahlig; fuer einen reellen Exponenten gibt es
   PowF64 in std/math.lyx. Die Basis darf ganzzahlig oder f64 sein.
   `0 ** 0` ist 1. Ein NEGATIVER Exponent hat auf einer ganzzahligen Basis
   kein ganzzahliges Ergebnis -- das Programm bricht mit Meldung ab, statt
   einen Ersatzwert zu liefern; bei einer f64-Basis ist er der Kehrwert.
   Gerechnet wird mit Quadrieren und Multiplizieren, also in O(log n). *)

UnaryExpr           = ( "+" | "-" | "!" | "not" | "~" ) UnaryExpr
                    | "@" PostfixExpr
                    | CastExpr ;
(* `@` bindet an einen PostfixExpr ohne `as`: `@s.f`, `@a[i]`, `@p^`;
   `(@x) as T` braucht die Klammer (#2813). Welche Operanden eine Adresse
   haben: Abschnitt 20.1, Zeile "Zeiger ^T".

   "@" Ident  = Adresse-von (address-of) eines Locals/Params/einer Modulvariable.
   Codegen: ELF lea rax,[rbp+off]; LyxOS IRO_LOAD_LOCAL_ADDR (PR #872).

   Was `@x` liefert, haengt vom TYP ab (#3358, Entscheidung zu #2939):

   - bei einem SKALAREN Local ist der Slot der Speicherort des Wertes, `@x`
     also die Adresse des Wertes;
   - bei einem WERT-STRUCT (Local, Parameter, Modulvariable) ist `@r` die
     Adresse des BLOCKS, also des ersten Feldes -- die Basisadresse, die man
     fuer `memcpy`, `poke` oder ein `packed struct` als Registerabbildung
     braucht. Auf x86-64, arm64 und riscv64 dasselbe. Bis 1.3.5H lieferte x86-64
     hier die Adresse des Zeigerslots (und der IR-Weg ebenfalls; nur ein
     zufaellig passender Rahmenaufbau liess `memcpy(@q, @p, n)` dort gehen).

   Gemessen an `type Reg = packed struct { status: int8; ctrl: int16; }` mit
   `r.status := 65` und `var skalar: int64 := 67`:

     peek8(@skalar)        = 67    <- beim Skalar IST der Slot der Wert
     peek8(@r)             = 65    <- status, der Block

   Eine KLASSE (Referenztyp) ist davon nicht betroffen: `@c` bleibt die
   Adresse des Slots, der die Referenz haelt. Eine eigene Form fuer die
   Slotadresse eines Wert-Structs gibt es nicht; kein Bestand brauchte sie.
   Die FELDzugriffe (`r.status`) sind unberuehrt.

   Bei einem ARRAY ist `@a` die Adresse des SLOTS, der den Verweis auf die
   Elemente haelt. `poke64(@a, 42)` ueberschreibt also den Verweis, und der
   naechste Zugriff `a[0]` bricht ab (SIGSEGV). Das bleibt gueltig; der
   Compiler gibt bei `poke*(@a, ..)` einen Hinweis (#4045). Elemente
   beschreibt man mit `a[i] := v` oder ueber `@a[0]`.

   `@r.status` ist die Adresse des FELDES (#2813). *)

CastExpr            = PostfixExpr [ ( "as" | "as" "?" | "is" ) Type ] ;

(* "is" prueft die Typzugehoerigkeit und liefert bool (#1094).
   Zielt der Test auf eine Klasse MIT Methoden, so wird zur Laufzeit ueber den
   Typzeiger geprueft, und zwar gegen die Zielklasse SAMT ihrer Nachfahren:
   `b is A` ist wahr, wenn B von A abstammt; `x is I` (Interface) siehe Abschnitt
   20.1. `null` ist nie ein T.
   In allen uebrigen Faellen steht die Antwort zur Uebersetzungszeit fest;
   der Empfaenger wird dennoch ausgewertet. Siehe Abschnitt 20.1.
   Auf einem Zeiger `p: ^T` (#2813): `p as? K` und `p is K` hinter einem
   `^Klasse` pruefen das OBJEKT wie bei einer Klasse (Ziel `K` oder `^K`);
   hinter `^Skalar`, `^^T`, `^T[N]` gilt nur `p as? ^T` / `p is ^T` (gleiches
   Ziel oder `^void`), alles andere meldet der Compiler. *)

PostfixExpr         = PrimaryExpr { PostfixSuffix } ;

PostfixSuffix       = IndexSuffix
                    | SliceSuffix
                    | SafeIndexSuffix
                    | FieldSuffix
                    | SafeFieldSuffix
                    | IndexCallSuffix
                    | ResultCallSuffix
                    | ErrorPropSuffix
                    | NonNullSuffix
                    | DerefSuffix ;

(* #2837: `p^` liest den Wert hinter einem Zeiger. `^` ist NUR dann dieses
   Suffix, wenn links syntaktisch ein Zeiger steht (Variable, Parameter, Feld,
   Element oder Aufruf einer freien Funktion vom Typ ^T, dieser Unit und vor der
   Stelle deklariert, im Rumpf einer Klasse auch `self.f` fuer deren eigene Felder;
   `x as ^T`; wieder `p^` bei ^^T); sonst bleibt es das XOR. Bei `^T[N]` folgt
   dem `^` zwingend `[i]`.
   #3878/#4032: In der Hauptdatei auch Zeiger aus einer ANDEREN Unit (Modulvariable,
   Ergebnis einer freien Funktion, Struct-/Klassenfeld, geerbtes Feld) mit
   benanntem Ziel oder `T[N]`, und Methodenergebnisse (auch derselben Datei),
   wenn dem `^` eines von `; ) , := . [ ] + * / % == != < <= > >= && ||` folgt
   (`-` bleibt XOR). `^[` ist immer diese Dereferenz. Nicht: `^^T` als Ziel aus
   einer anderen Unit (`f()^^`: erst an eine Variable binden) und Zugriffe im
   Rumpf einer importierten Unit auf Zeiger, deren Typ sie nicht nennt. *)
DerefSuffix         = "^" ;

IndexCallSuffix     = IndexSuffix "(" [ ArgList ] ")" ;   (* #1505 *)
ResultCallSuffix    = "(" [ ArgList ] ")" ;   (* #4100: nur unmittelbar hinter einem Aufruf: `gib()(2)` *)
(* #3539: Indexglieder je Ausdruck hoechstens 500 (siehe Block). *)

(* Ein Aufruf haengt am NAMEN, nicht an einem beliebigen Ausdruck: `f(a, b)`
   und `f<T>(a, b)` sind Primaerausdruecke. Ein Aufruf ueber einen indizierten
   Ausdruck -- `handlers[0](a, b)` -- ist seit #1505 ein Aufruf ueber den
   berechneten Zeiger (IndexCallSuffix). Gemeint ist ein Element vom
   Funktionszeigertyp; ein Element anderer Art ist eine Luecke (Abschnitt
   20.1, #3570). Der Methodenaufruf `obj.m(a, b)` steht bei FieldSuffix. *)

CallExpr            = Ident "(" [ ArgList ] ")" ;

GenericCallExpr     = Ident "<" TypeArgList ">" "(" [ ArgList ] ")" ;

IndexSuffix         = "[" Expr "]" ;

SliceSuffix         = "[" Expr ".." Expr "]" ;

(* Vorrang: `Expr` schliesst den Bereich `lo..hi` ein. Ist der Ausdruck in den
   Klammern ein geschlossener Bereich, gilt `SliceSuffix`, sonst `IndexSuffix`.

   `a[lo..hi]` (#3169) ist eine ANSICHT auf das Array `a`, keine Kopie. Die
   offenen Formen `a[lo..]` und `a[..hi]` gibt es nicht. Bis 1.3.4D nahm der
   Parser den Bereich als Index an: x86 las `a[8]`, arm64 und riscv stuerzten
   ab (#3168).

   Typ und Aufruf: die Unit muss `std.ansicht` importieren. Der Typ ist
   `Ansicht<T>`; der Name ist dafuer reserviert.

       var teil: Ansicht<int64> := data[2..8];   // Laenge 7
       fn verarbeite(d: Ansicht<int64>) { d[0] := 1; }
       verarbeite(data[2..8]);

   Regeln:
   - Die Grenzen sind EINSCHLIESSLICH, wie bei `case 0..9` und `int64 range`.
     `a[2..2]` hat ein Element.
   - Konstante Grenzen prueft der Compiler: untere Grenze negativ, obere unter
     der unteren, obere ausserhalb eines Arrays fester Groesse sind Fehler.
   - Unter `--runtime-checks` pruefen x86-64, arm64 und riscv64 die Erzeugung
     (`lo >= 0`, `hi >= lo`, `hi < len(a)`) UND den Zugriff `teil[i]` gegen die
     Laenge der Ansicht. Meldung "index out of bounds", rc 1. Ohne den Schalter
     wird nicht geprueft; eine verdrehte Grenze ergibt dann die Laenge 0.
     `@bounds_check` wirkt auf den Zugriff wie bei Arrays (seit #3526 auch auf
     arm64 und riscv64), auf die Erzeugung gar nicht.
   - Lesen und Schreiben wirken auf das Array. Aliasfreiheit ist NICHT
     zugesichert: zwei Ansichten duerfen sich ueberlappen.
   - Schrittweite ist 1 (Verallgemeinerung: std.ndarray, #2905).
   - Ein eigener Typ namens `Ansicht` ist ein Fehler; `?[`, `cap` und `dispose`
     gehen auf einer Ansicht nicht.
   - `a` ist eine benannte Array-Variable oder ein Array-Parameter; T ist eine
     Ganzzahl, f64, f32, bool, char, pchar oder eine Klasse mit Methoden
     (#3526). Nicht: Struct und methodenlose Klasse als T, pchar als Basis, Map,
     `parallel Array`, Felder, Ansicht einer Ansicht, globale Ansicht.
   - Ein Parameter `array` OHNE Elementtyp nimmt nur Ganzzahl-Elemente an. Ein
     Argument mit anderem oder nicht bestimmbarem Elementtyp wird abgewiesen;
     `array<T>` am Parameter angeben (#3599).
   Das gilt auch fuer Felder (`h.a`) und Aufrufergebnisse (`F()`): deren
     Elementtyp ist nicht sicher bestimmbar, also werden sie abgewiesen. Bewusst
     strikt (#3630); Test: tests/untyped_array_param_3630_test.sh.
   - Sprachregel (Entscheidung zu #3583): Ansichten ueber Elemente mit
     Struct-Typ oder ueber methodenlose Klassen bleiben abgewiesen, fuer `T[]`
     wie fuer `[N]T`. Dort waere die Schrittweite die Groesse von T (Struct-
     Elemente liegen inline, #3383), und `v[i].feld` braucht den Elementtyp auf
     allen drei Zielen. Das ist nicht im Umfang von #3526; die Abweisung kommt
     laut aus sema, auf allen Zielen gleich.
   - `var teil := a[lo..hi];` geht ohne Typangabe (#3526), wenn `a` vorher in
     der Unit als Variable oder Parameter mit Array-Typ deklariert ist.
   - Eine Ansicht wird nicht neu zugewiesen, nicht in Feld oder Element
     abgelegt und waechst nicht (`push`/`pop`).
   - `push`/`append` auf `a` NACH der Ansicht in deren Sichtbereich ist ein
     Fehler (#3526): das Array wird dabei neu angelegt.
   - Lebensdauer: `return` einer Ansicht auf ein lokales Array ist ein Fehler,
     auch ueber eine Variable oder einen Aufruf, der die Ansicht durchreicht.
     Ein Aufruf, der (auch ueber andere Funktionen) ein Array per `push`/`append`
     vergroessert, wird abgewiesen, wenn dafuer in der aufrufenden Funktion eine
     Ansicht auf dieses Argument lebt (#3582). Die Pruefung ist konservativ:
     ein push auf einen nicht lokal deklarierten Namen zaehlt. Weitere Wege
     (roher Zeiger `teil.daten`) prueft niemand. *)

SafeIndexSuffix     = "?[" Expr "]" ;

(* `a?[i]` (#2821) liefert das Element, wenn der Index im Bereich liegt, und
   sonst `null` -- aufzufangen mit `??`: `var v: int64 := a?[i] ?? -1;`.
   Geprueft wird IMMER, unabhaengig von --runtime-checks und @bounds_check:
   die Pruefung ist hier die Bedeutung des Operators und keine zusaetzliche
   Absicherung. Ein negativer Index gilt als ausserhalb.

   Die Basis muss eine LAENGE haben -- ein Array mit {cap,len}-Kopf oder fester
   Groesse. Ein pchar, ein roher Zeiger und ein `parallel Array<T>` werden
   GEMELDET, nicht stillschweigend anders gerechnet. Der Index muss ohne
   Seiteneffekt sein: er wird fuer die Pruefung und fuer den Zugriff
   ausgewertet. *)

FieldSuffix         = "." Ident ;

(* #3237: Feldzugriff auf `parallel Array<T>`. `.len` und `.length` sind die
   Elementzahl, dieselbe Zahl wie `len(a)` (bei ptr-8, kein Kopf). `.data` ist
   die Basis (Element 0). `.cap` gibt es NICHT: ein parallel Array hat keinen
   {cap,len}-Kopf, und ein `.cap`, das `.len` zurueckgibt, taeuschte den
   fehlenden Kopf vor. Sema weist `.cap` ab, jedes andere Feld ebenfalls. *)

(* #3525: `a?.m(x)` ruft `m` nur auf, wenn `a` nicht null ist; sonst werden
   auch die Argumente nicht ausgewertet und das Ergebnis ist null (bei einem
   Referenz-Ergebnis vom Typ T?). Die Nullpruefung und der Aufruf brauchen den
   Empfaenger zweimal; ist er kein Lesepfad (Name,
   Feldkette, Element `a[i]` mit Name oder Ganzzahl), wird er vorab in einen
   Hilfswert gesichert (#3596). `f()?.m(x)` ruft `f` also genau einmal auf. *)
SafeFieldSuffix     = "?." Ident [ "(" [ ArgList ] ")" ] ;

(* `e?` (#3167): ist der Wert ein Fehler, kehrt die umgebende Funktion mit
   genau diesem Ergebnis zurueck, sonst liefert der Ausdruck den value-Teil.
   Nur auf einem ResultInt64 in einer Funktion, die ResultInt64 zurueckgibt;
   alles andere wird laut abgewiesen. Der Suffix folgt einem vollstaendigen
   Ausdruck. `??`, `?.`, `?[` und `as?` sind eigene Token; ein `?` nach einem
   Typ (Nullable-Suffix) oder als Pipe-Platzhalter steht nie hinter einem
   Ausdruck und erreicht diese Regel nicht. *)
ErrorPropSuffix     = "?" ;

(* `x!` (#2830): Non-Null-Assertion, Bedeutung in §20.3. Der Suffix folgt
   einem Ausdruck, das praefix-unaere `!` steht davor -- beide Stellen
   schliessen sich aus. `!=` ist ein eigenes Token und wird zuerst erkannt
   (`x != y` ist der Vergleich); das Wort `not` ist kein Suffix. In ConstExpr
   gibt es `x!` nicht. *)
NonNullSuffix       = "!" ;

PrimaryExpr         = Literal
                    | SelfExpr
                    | SuperExpr
                    | CallExpr
                    | GenericCallExpr
                    | Ident
                    | ModulQualifier ( Ident | CallExpr | GenericCallExpr )
                    | MatchExpr
                    | BuiltinCall
                    | NewExpr
                    | DisposeExpr
                    | LambdaExpr
                    | TupleExpr
                    | StructLiteralExpr
                    | "(" Expr ")" ;

StructLiteralExpr   = Ident "{" [ FieldInit { "," FieldInit } [ "," ] ] "}" ;

FieldInit           = Ident ":" Expr ;

(* #2826 (bis 1.3.9B gab es die Form nur als Muster, `var p: P := P { t: 1 };`
   endete mit "expected expression").

   ABGRENZUNG: `Ident {` ist nur dann ein Literal, wenn `Ident ":"` folgt --
   ein Block beginnt nie so. Das leere `P {}` wird nur unmittelbar nach `:=`,
   `return`, `(`, `,` oder `[` als Literal gelesen; sonst ist `{}` ein Block.

   SEMANTIK: das Literal steht fuer `var L: P;` gefolgt von `L.f := e;` je Feld
   in SCHREIBREIHENFOLGE. Weggelassene Felder sind damit mit Null belegt, ein
   doppelt genanntes Feld ist ein Fehler, Feld- und Typpruefung sind die der
   Zuweisung: der Wert muss zum
   Feldtyp passen, wie bei `p.f := e` (#2826). Luecke: der Startwert einer
   MODULvariablen wird gar nicht typgeprueft. Ziele kopieren den Wert wie bei jedem struct-Ausdruck.
   Zulaessig sind `struct`, `flat struct` und `packed struct`; Klassen,
   unbekannte Namen und generische Typen mit Argumenten nicht. Als Startwert
   einer Modulvariablen (`var`) zulaessig, in `con` nicht. *)

LambdaExpr          = "fn" "(" [ ParamList ] ")" [ ":" Type ] Block ;

(* #4032: Ein erfasstes Wert-Struct bleibt derselbe Speicher: `s.f := x` und
   `s := p` im Rumpf wirken auf die aeussere Variable (alle Ziele). *)

(* Bis 1.0.16I fehlte diese Produktion, obwohl der Parser die Form seit jeher
   annimmt und die Doku sie an 35 Stellen nennt.

   EINFANGEN: was der Rumpf aus der umgebenden Funktion liest, wird BEIM
   ANLEGEN kopiert (by value). Eine spaetere Zuweisung an die aeussere Variable
   wirkt nicht mehr -- `var f := fn(x: int64): int64 { return x + n; };` mit
   anschliessendem `n := 1` rechnet weiter mit dem alten `n`.

   DARSTELLUNG: ein Lambda OHNE Einfangen ist eine gewoehnliche Funktion -- der
   Wert ist ihre Adresse, und es passt damit in einen `fn(...)`-Typ, als
   Variable wie als Parameter. Faengt es etwas ein, ist der Wert ein Satz aus
   Adresse und Umgebung; ein `fn(...)`-Typ traegt davon nur die Adresse, und
   der Uebergang wird deshalb GEMELDET. Bis 1.0.16I entschied die Aufrufstelle
   ihre Aufrufkonvention allein nach dem deklarierten Typ, waehrend der Wert
   stets ein Satz war: `var f: fn(int64): int64 := fn(x: int64): int64 {…}`
   sprang mitten in diesen Satz -- SIGSEGV ohne jede Meldung (#1249). *)

SelfExpr            = "self" | "Self" ;

SuperExpr           = "super" ;

TupleExpr           = "(" Expr "," Expr { "," Expr } ")" ;

(* Ein Tupel-AUSDRUCK ist dieselbe Ablage wie ein Array-Literal: `{cap,len}`-Kopf,
   dann die Elemente. `var u := (1, 2);` ist damit indizierbar (`u[0]`, `u[1]`)
   und traegt `len(u)` = 2; der Tupel-TYP einer Variablen wird nicht getrennt
   gefuehrt. Davon unabhaengig ist die Rueckgabe ZWEIER Werte in rax und rdx,
   entnommen mit `var a, b := f();` -- dort gilt die Zweierschranke aus
   TupleType. *)

ArgList             = Arg { "," Arg } ;

Arg                 = NamedArg
                    | Expr ;

NamedArg            = Ident ":" Expr ;

(* Benannte Argumente duerfen in beliebiger Reihenfolge stehen; ein
   POSITIONELLES Argument nach einem benannten wird gemeldet. Ein Parameter
   gilt als versorgt, wenn er positionell oder benannt belegt ist ODER einen
   Vorgabewert hat -- damit laesst sich ein hinterer Parameter einzeln setzen
   und ein mittlerer auf seinem Vorgabewert lassen (`G(1, c: 9)`). Bis 1.0.16I
   schaltete jedes benannte Argument die Vorgabewerte ab: sobald eines im
   Aufruf stand, verlangte die Pruefung jeden Parameter (#1252). Ebenfalls bis
   1.0.16I setzte der Pfad fuer SIEBEN und mehr Argumente Vorgabewerte gar
   nicht ein -- die Werte lagen dann verschoben. *)

TypeArgList         = Type { "," Type } ;
```

## 15.1 Named Arguments and Default Parameters

```text
A NamedArg "name : Expr" in a call passes the argument by name.
The parser disambiguates NamedArg from a bare Expr by two-token lookahead:
if the current token is Ident and the next token is ":" (not ":="),
the sequence is treated as NamedArg.

A Param may carry an optional default value "= Expr".
Default values MUST be compile-time evaluable (constants or literals).
A call may omit trailing arguments that have defaults; the compiler
fills them in during code generation.
Named arguments may be used to pass a non-first parameter by name
when all omitted leading parameters have defaults.
```

## 15.2 Chained Postfix Access

```text
PostfixSuffix may be chained arbitrarily, enabling patterns such as

    self.arr[i].field       — array element then struct field
    obj.method()[j].prop    — call result indexed then field
    a[i][j]                 — multi-dimensional index

The grammar captures this through the { PostfixSuffix } repetition on
PostfixExpr; no additional production is needed.
LValue follows the same rule via the { LValueSuffix } repetition.
```

---

## 15.3 Operator Overloading

```text
Operator overloading adds NO syntax — the productions AdditiveExpr,
MultiplicativeExpr, EqualityExpr, RelationalExpr and the index PostfixSuffix
are used unchanged. It is a semantic (overload-resolution) rule, which by the
disclaimer in Section 19 is otherwise outside this EBNF; documented here for
discoverability.

When the left operand of an operator has a static type that is a `class`
defining the corresponding method, the operator desugars to a method call on
that operand:

    +  -> .Add(rhs)      -  -> .Sub(rhs)      *  -> .Mul(rhs)
    /  -> .Div(rhs)      %  -> .Mod(rhs)
    == -> .Eq(rhs)       != -> .Ne(rhs)   (falls back to !(.Eq(rhs)))
    <  -> .Lt(rhs)       <= -> .Le(rhs)   >  -> .Gt(rhs)   >= -> .Ge(rhs)
    a[i] -> a.Get(i)

Resolution rules:
  - The left operand must resolve to a class type: an identifier of class type,
    another arithmetic operator overload (its result class is the left
    operand's class), or a call to a free function with a class return type.
  - The class must define the operator's method (a defined ClassName_Method
    label) or inherit it from a base class; otherwise the operator keeps its
    normal built-in meaning. So int/f64/pchar operators and normal array/pchar
    indexing are unaffected. (Inherited operator methods: since 1.2.11G.)
  - `!=` additionally falls back to negating `.Eq` when no `.Ne` is defined.

A method call is also a valid left operand and a valid receiver: its class is
resolved through the receiver's class plus the declared return type, so
`a.M() + b`, `a.M() == b`, `a.M()[i]` and chains like `t.Trim().ByteLength()`
work. Chains resolve recursively, so the receiver may itself be a method call
or a free function returning a class.

An operand whose class cannot be determined statically keeps the operator's
built-in meaning; there is no runtime fallback. The call is bound statically,
to the method of the operand's static class.

The rule holds on every target. Until 1.2.11F it was implemented only on the
x86-64 fast path; on the IR targets (arm64, riscv, lyxos) every operator kept
its built-in meaning even on class operands.
```

---

## 15.3a f16/bf16 als Ablageformat (#2887)

```text
f16_to_f32(bits: int64): f32     bf16_to_f32(bits: int64): f32
f32_to_f16(x: f32): int64        f32_to_bf16(x: f32): int64
```

`bits` ist das 16-Bit-Muster in den unteren Bits; das Ergebnis der
`f32_to_*`-Formen ebenso. Ein f64-Argument wird erst auf f32 und dann auf 16 Bit
gerundet, beide Male zur naechsten geraden Zahl. NaN bleibt NaN mit seinem
Vorzeichen und wird still (quiet). Eine eigene Arithmetik in f16/bf16 gibt es
nicht. Ziele: x86-64, arm64, riscv64 und wasm32, dazu
die macOS-, Windows- und Android-Formen von x86-64 und arm64. Gemessen sind
Linux x86-64, win64 (wine), arm64 und riscv64 (qemu) und wasm32 (node); die
uebrigen Formen sind angenommen und nicht gemessen. Andere Ziele weisen ab. Auf x86-64 verwendet der Uebersetzer VCVTPH2PS und
VCVTPS2PH nur unter der Zusage `f16c` (`@cpu` oder `--target-cpu`), sonst
rechnet er ganzzahlig -- mit denselben Ergebnissen.

**Typ `f16` / `bf16` (#2887 Schritt 2).** `f16` (IEEE binary16) und `bf16`
(obere Haelfte eines f32) sind Typnamen fuer Variable, Parameter, Rueckgabe und
Struct-/Klassenfeld. Weiche Woerter: nur in Typposition; `f16` als Feld- oder
Variablenname bleibt gueltig. Der Typ ist ein *Ablageformat*:

- Im Register, in Locals, Parametern und Rueckgaben steht wie bei `f32` ein
  double (#1127); Arithmetik und Vergleiche rechnen darauf in f64. Ein Local
  rundet nicht von selbst.
- Gerundet wird beim **Ablegen in ein Feld** (zur naechsten geraden Zahl, ueber
  f32 wie die Builtins) und beim **Cast** `x as f16` / `x as bf16`. Das Lesen
  eines Feldes weitet auf double.
- Ein Feld belegt **zwei Byte** im Speicher (Zugriffsbreite 2, im `@packed`-Struct
  Abstand 2); ausserhalb von `@packed` liegt es wie jedes schmale Feld in einem
  8-Byte-Platz. `sizeof(f16)` ist 2.
- Zuweisbar wie `f64`/`f32` (Gleitkommaklasse); `f16` und `bf16` gehen
  ineinander ohne Cast, der Wert wird beim Ablegen auf das Ziel gerundet.
  Ein `f32_to_f16`-Ergebnis ist ein *Muster* (int64) und kein f16-Wert.
- **`^f16` / `^bf16`** (#3859): `p^` liest zwei Byte und weitet auf double,
  `p^ := v` rundet wie beim Feld und schreibt zwei Byte. `@x` auf ein f16-Local
  bleibt abgewiesen (dessen Platz ist ein 8-Byte-double).
- **`T[]`, `[N]T`, `array<T>`** (#3859) als Variable, Parameter, Rueckgabe und
  dynamisches Feld: zwei Byte je Element, gerundet beim Ablegen, geweitet beim
  Lesen. `f16[]`, `bf16[]` und `int16[]` mischen sich nicht. Auch in Units.
- **Abgewiesen** (gemessen): f16/bf16 als Element von `Array<T>`, Map, Set,
  RingBuffer, `Ansicht<T>`, `^T[N]`, als festes Array-FELD (`[N]f16` im Struct
  oder in der Klasse) und in einer `extern`-Signatur. `Inspect` eines
  f16-Arrays gibt es nur auf x86-64.
  Als Typargument einer generischen Funktion (`id<f16>(x)`) uebersetzt es und
  verhaelt sich wie ein Local (double); das ist nicht einzeln gemessen.
- Gemessen: x86-64 nativ, arm64 und riscv64 unter qemu, wasm32 unter node
  (`tests/f16_bf16_typ_2887_test.sh`). win64, lyxos und die uebrigen Ziele sind
  fuer den Typ nicht gemessen.

---

## 15.4 Builtin Names and User Definitions (#2082)

```text
A call by a bare name resolves in this order:
  1. a nested function in scope (#2044),
  2. a function WITH BODY declared at the top level of the CURRENT unit,
  3. a builtin of that name.
A function of the current unit therefore shadows a builtin of the same
name completely -- on every target, regardless of the argument count.
An `extern fn` declaration has no body and does not shadow a builtin.

Struct-Werte an einer `extern fn` (#3551): Auf x86-64 (SysV), win64, arm64 und
riscv64 geht ein Struct NACH WERT -- als Parameter `p: T` oder als Rueckgabe `: T`
-- nach der C-ABI des Ziels an C: SysV je Achtbyte in GP- oder SSE-Register (ueber
16 Byte oder unausgerichtet: Stapel bzw. verdeckter Zeiger), win64 bei 1/2/4/8
Byte im Register, sonst als Zeiger auf eine Kopie, arm64 und riscv64 nach AAPCS64
bzw. LP64D. `^T` bleibt die Zeigerform. Laut abgewiesen werden: Struct mit
Methoden oder Vererbung, ein Layout, das nicht das C-Layout ist (`struct T {..}`
mit schmalen Feldern), ein verschachteltes Struct, das als Zeiger liegt, ein
Struct-Name ueber einen Typalias und mehr als 24 Parameter. Ein `bool`-Feld ist
8 Byte breit (C: `long long`). Alle anderen Ziele weisen ein Struct nach Wert ab;
dort `^T` verwenden. Dieselbe Klassifikation gilt fuer Callbacks (#3553): ein
Lyx-Funktionsname an einem `fn(...)`-Parameter darf Structs nach Wert nehmen und
liefern, auch aus einer importierten Unit (#3793). Eine Funktions-Variable oder ein
Feld traegt keinen C-ABI-Eintrag: unter win64 werden sie dort immer abgewiesen,
sonst, wenn der deklarierte `fn(...)`-Typ Gleitkomma oder ein Struct nennt.
Exporte (`@export`, `--shared`) tragen Structs nach Wert auf x86-64, arm64 und
riscv64 nach derselben Klassifikation (#3802).
```

Bis 1.2.13D galt das je Ziel verschieden: x86 nahm immer den Builtin,
arm64/riscv nahmen fuer einen Teil der Namen die eigene Definition
(`fn StrLen` ergab 3 bzw. 99), fuer `sqrt`, `Print*`, `Inspect` und
`profile_*` dagegen den Builtin.

**Funktionen IMPORTIERTER Units** mit Builtin-Namen (§20.1) verdecken den
Builtin nicht: der Aufruf geht an den Builtin -- seit 1.2.15A auf x86, arm64
und riscv gleich (#2103). Ausnahme #1311: StrSplit, StrFind, StrTrim,
FloatToStr, FileSize, ArgvGetStr mit einer anderen Argumentzahl als die
Builtin-Form meinen die Unit-Funktion. Ausnahme lyxos: dort ersetzen die
std-Fassungen Builtins, die das Backend nicht kennt (#1388) -- die
importierte Funktion gewinnt. Bis 1.2.14C nahm der IR-Weg fuer einen Teil
der Namen (peek8, StrLen, ...) die Unit-Funktion.

# 16. Built-in and Special Expressions

```ebnf
BuiltinCall         = PanicExpr
                    | AssertExpr ;

(* #1234: Hier standen zusaetzlich CheckExpr (`check(...)`) und
   VerifyIntegrityCall (`VerifyIntegrity()`). Beide gibt es nicht -- der
   Compiler meldet "undefined function 'check'" bzw.
   "undefined function 'VerifyIntegrity'". `panic` und `assert` sind dagegen
   vorhanden und verhalten sich wie unten beschrieben. *)

PanicExpr           = "panic" "(" [ Expr ] ")" ;
(* panic ist KEIN Ausnahmemechanismus: die Meldung geht nach stderr, dann
   endet der Prozess mit 1. Ein umschliessendes `try` faengt ihn NICHT, und
   `finally` laeuft nicht mehr an — der Abbruch ist die Zusicherung des
   Konstrukts. Bis 1.0.15A sprang er in einen installierten Handler und war
   damit fangbar; das Programm lief mit gebrochener Invariante weiter (#1149).
   Dasselbe gilt fuer `assert`, die Bereichs- und die Grenzpruefung. Fangbar
   ist allein `throw`. *)

AssertExpr          = "assert" "(" Expr ")" ;

NewExpr             = "new" Type "(" [ ArgList ] ")"
                    | "new" Type "[" Expr "]" ;

(* Die zweite Form belegt ein Array, dessen Laenge erst zur LAUFZEIT feststeht:
   `16 + n*8` Byte, also `{cap,len}`-Kopf und n Slots, wie ein `[N]T`. `len(a)`
   liest denselben Kopf, und die dynamische Bereichspruefung haelt den Index
   dagegen. Eine Laenge <= 0 bricht mit `panic` ab. Bis 1.0.16G gab es die Form
   nicht -- eine gerechnete Groesse zwang zu alloc/poke64 (#1255).

   Der belegte Speicher ist GENULLT, beide Formen. Ein Feld, das der
   Konstruktor nicht setzt, liest sich also als 0, und `new T[n]` beginnt mit
   n Nullen. Bis 1.1.12H galt das nur zufaellig: alle Ziele ausser lyxos
   bekommen frische Seiten vom Betriebssystem, und die sind genullt (Linux
   anonymes mmap, Windows VirtualAlloc). LyxOS nullt nicht, dieselbe Quelle
   verhielt sich dort also anders -- still, denn unter Linux besteht jedes
   vergessene Feld die Pruefung auf 0. #1848 macht die Zusicherung
   verbindlich; der lyxos-Zweig nullt seither selbst.

   Ausnahme (#3476/#3528): ist `T` eine Klasse (mit oder ohne Methoden), traegt
   bei `new T[n]` jeder Slot ein frisches, genulltes Objekt ohne `Create`, wie bei
   `[N]T`; eine methodenlose Klasse ueber 8 Byte liegt auf x86-64 wie ein Struct
   inline. Gehen die Objekte mit einem lokalen Array zurueck (nur `a[i].f` im
   Rumpf, nur skalare Felder, keine Basisklasse auf arm64/riscv64), ist das von
   aussen nicht sichtbar (#3527).

   Auf freistehenden Zielen (arm-cm…, esp32…) gibt es `new` NICHT: kein
   Betriebssystem, kein Allokator, keine Quelle fuer Speicher, der den Aufruf
   ueberlebt. Der Uebersetzer meldet das (#1783 fuer arm-cm, #1848 fuer
   xtensa); bis dahin lieferte er dort still einen Nullzeiger. *)

DisposeExpr         = "dispose" Expr ;
```

---

# 17. Constant Expression Grammar

Constant expressions use the same precedence model as runtime expressions, but with a restricted primary set.

```ebnf
ConstExpr                 = ConstNullCoalesceExpr ;

(* #1232: Hier standen ConstPipeExpr, ConstPipeTarget und ConstPipeArgList.
   Der Pipe-Operator ist im Konstantenausdruck nicht umgesetzt und wird
   ausdruecklich abgewiesen ("pipe-forward not allowed in const expression").
   Das ist auch stimmig: `|>` reicht einen Wert an eine FUNKTION weiter, und
   ein Funktionsaufruf steht zur Uebersetzungszeit nicht zur Verfuegung --
   dieselbe Grenze, an der auch WP-1.2 Aufrufe im Konstantenausdruck sperrt.
   Zur Laufzeit gibt es den Operator unveraendert. *)

ConstNullCoalesceExpr     = ConstLogicalOrExpr
                            { "??" ConstLogicalOrExpr } ;

ConstLogicalOrExpr        = ConstLogicalAndExpr
                            { "||" ConstLogicalAndExpr } ;

ConstLogicalAndExpr       = ConstBitwiseOrExpr
                            { "&&" ConstBitwiseOrExpr } ;

ConstBitwiseOrExpr        = ConstBitwiseXorExpr
                            { ( "|" | "|~" ) ConstBitwiseXorExpr } ;

ConstBitwiseXorExpr       = ConstBitwiseAndExpr
                            { "^" ConstBitwiseAndExpr } ;

ConstBitwiseAndExpr       = ConstEqualityExpr
                            { "&" ConstEqualityExpr } ;

ConstEqualityExpr         = ConstRelationalExpr
                            { ( "==" | "!=" ) ConstRelationalExpr } ;

ConstRelationalExpr       = ConstShiftExpr
                            { ( "<" | "<=" | ">" | ">=" | "in" ) ConstShiftExpr
                            | "between" ConstShiftExpr "and" ConstShiftExpr
                            | "overlaps" ConstShiftExpr } ;

ConstShiftExpr            = ConstAdditiveExpr
                            { ( "<<" | ">>" | "<<<" | ">>>" ) ConstAdditiveExpr } ;

ConstAdditiveExpr         = ConstMultiplicativeExpr
                            { ( "+" | "-" | "+|" | "-|" ) ConstMultiplicativeExpr } ;

ConstMultiplicativeExpr   = ConstPowerExpr
                            { ( "*" | "/" | "%" | "*|" ) ConstPowerExpr } ;

ConstPowerExpr            = ConstUnaryExpr [ "**" ConstPowerExpr ] ;

(* `in`, `between` und `overlaps` gelten in ConstExpr ueber einem Bereich und
   ueber einer Wertemenge mit konstanten Elementen (#2810 MF-07, #2811 KF-01):
   `con OK: bool := (200 in {HTTP_OK, HTTP_CREATED});` rechnet zur
   Uebersetzungszeit. Bis T1 fiel beides durch den Catch-all der
   Konstantenfaltung und wurde still 0, also IMMER false. Die Rechnung steht
   jetzt an einer Stelle (LyxRotL/LyxRotR/LyxSatt*/LyxPotenz in
   src/parser.lyx) und wird von allen vier Faltungen gelesen -- cg_foldConst,
   cg_evalConExpr, sema._evalConstExpr und ir_lower._constWert. Ein `**` mit
   negativem Exponenten wird in ConstExpr GEMELDET. *)

ConstUnaryExpr            = ( "+" | "-" | "!" | "~" ) ConstUnaryExpr
                          | ConstCastExpr ;

ConstCastExpr             = ConstPostfixExpr [ "as" Type ] ;

ConstPostfixExpr          = ConstPrimaryExpr { ConstPostfixSuffix } ;

ConstPostfixSuffix        = ConstCallSuffix
                          | ConstIndexSuffix
                          | ConstFieldSuffix
                          | ConstSafeFieldSuffix ;

ConstCallSuffix           = "(" [ ConstArgList ] ")" ;

ConstIndexSuffix          = "[" ConstExpr "]" ;

ConstFieldSuffix          = "." Ident ;

ConstSafeFieldSuffix      = "?." Ident ;

ConstPrimaryExpr          = Literal
                          | Ident
                          | ConstTupleExpr
                          | ConstArrayExpr
                          | "(" ConstExpr ")" ;

ConstArrayExpr            = "[" ConstExpr { "," ConstExpr } "]" ;

ConstTupleExpr            = "(" ConstExpr "," ConstExpr { "," ConstExpr } ")" ;

ConstArgList              = ConstArg { "," ConstArg } ;

ConstArg                  = Ident ":" ConstExpr
                          | ConstExpr ;
```

## 17.1 Constant Expression Parsing Rule

```text
ConstExpr SHALL be parsed with the same precedence and associativity rules as Expr.

Parenthesized constant expressions SHALL restart parsing at ConstExpr.

Therefore, the following expression is syntactically valid:

    (5 + 3)

The grammar defines syntax only.
Whether a construct is compile-time evaluable is a semantic decision.
```

---

# 18. Operator Precedence

| Level | Operators                                                  | Associativity |
| ----: | ---------------------------------------------------------- | ------------- |
|     1 | `\|>`                                                      | Left          |
|     2 | `??`                                                       | Left          |
|     3 | `\|\|`, `or`                                               | Left          |
|     4 | `&&`, `and`                                                | Left          |
|     5 | `\|`, `\|~`                                                | Left          |
|     6 | `^`                                                        | Left          |
|     7 | `&`                                                        | Left          |
|     8 | `==`, `!=`                                                 | Left          |
|     9 | `<`, `<=`, `>`, `>=`, `in`, `between … and …`, `overlaps`  | Left          |
|    10 | `<<`, `>>`, `<<<`, `>>>`                                   | Left          |
|    11 | `+`, `-`, `+\|`, `-\|`                                     | Left          |
|    12 | `*`, `/`, `%`, `*\|`                                        | Left          |
|    13 | `**`                                                       | Right         |
|    14 | unary `+`, unary `-`, `!`, `not`, `~`                      | Right         |
|    15 | `as`, `is`                                                 | Left          |
|    16 | call, generic call, index, safe index, field access, safe field access, postfix `?`, postfix `!` | Left |

`**` steht zwischen `*` und den unaeren Operatoren: `2 * 3 ** 2` ist `2 * 9`,
`-2 ** 2` dagegen `(-2) ** 2` = 4. Die zweite Festlegung ist die, die der
Parser ohnehin trifft (die unaeren Operatoren werden vor dem Infix-Durchlauf
gelesen); sie steht hier, weil sie sich von Sprachen mit `-2 ** 2 == -4`
unterscheidet.

---

# 19. Parser Requirements

```text
The grammar SHALL be free of left recursion.

The grammar SHALL be compatible with recursive descent parsing.

Expression parsing SHOULD be implemented using a Pratt parser or an equivalent precedence parser.

ConstExpr parsing SHOULD use the same precedence parser infrastructure as Expr with a restricted primary-expression set.

Every referenced nonterminal SHALL be defined exactly once.

The lexer SHALL apply longest-match tokenization.

Syntax and semantics SHALL remain separated.

Semantic restrictions such as type compatibility, name resolution, overload resolution, visibility, constness, ownership, lifetime, range checks, and ABI behavior are not part of this EBNF.

Soft keywords SHALL require contextual parsing predicates.
```

---

# 20. Known Semantic Decisions Not Defined by EBNF

```text
switch fallthrough behavior
pattern matching exhaustiveness
generic specialization rules
method dispatch rules
self/Self/super binding rules
ownership and disposal semantics
runtime behavior of defer
ABI layout rules
packed and flat struct memory layout
range-type runtime checking
unit-type conversion semantics
overflow behavior (festgelegt in 20.3)
nullability type rules (Vorgabe in 20.3)
visibility and module export rules
default parameter value evaluation order and scoping
named argument resolution when callee is an imported or builtin function
```

## 20.0 Rueckgabepfad (#3415, #3484)

Betroffen sind Funktionen, Methoden und Lambdas mit einem Rueckgabetyp ungleich
`void`, auch mit einem generischen `T`. Kann der Rumpf sein Ende **sicher**
erreichen, meldet der Compiler einen Fehler. Erreicht der Rumpf sein Ende nie,
ist hinter dieser Stelle kein `return` noetig.

In diesen Faellen ist der Pfad unklar:

- Er fuehrt durch einen `asm`-Block.
- Er fuehrt durch eine Schleife mit nicht konstanter Bedingung, die `return`
  oder `throw` enthaelt.
- Er fuehrt durch ein `match` ohne `case _`, dessen Zweige alle enden.
- Er fuehrt hinter den Aufruf einer Funktion derselben Unit, die nie normal
  zurueckkehrt.

Ein unklarer Pfad ist nur bei einem generischen Rueckgabetyp `T` und bei
Lambdas eine Warnung (W010, auch ohne `--lint`).

Bei allen anderen Rueckgabetypen bleibt die Regel von #3415. Schleifen und
Aufrufe gelten dort als fortlaufend, das ist also ein Fehler. Ein Rumpf ganz
ohne Ausgang (`return`, `throw`, `panic`, `exit`) ist ebenfalls ein Fehler.
Ein `asm`-Block oder ein `match` ohne `case _` mit `return` wird nicht
abgewiesen; `--lint` meldet dort W010.

## 20.1 Bekannte Abweichungen zwischen Grammatik und Compiler

Stellen, an denen der Parser mehr annimmt, als der Rest der Werkzeugkette
tragen kann. Sie sind hier festgehalten, damit die Grammatik nicht mehr
verspricht, als eingeloest wird.

Der Stand ist aus der Testinventur zu Issue #1004 hervorgegangen; die
Einzelbefunde sind dort verlinkt.

| Konstrukt | Abschnitt | Verhalten |
|---|---|---|
| `num`, `@accuracy`, `@numeric` | 2.2, 4 | Umgesetzt fuer Programme auf x86-64, arm64, riscv64 und lyxos; auch in importierten Units (#3660); andere Ziele, .lyu und unvertraegliche Attribute sind NUM005. Ein importierter Typ namens `num` wird nicht vom kontextabhaengigen `num` unterschieden. (#3653-#3659, Epic #3646) |
| `;` nach `UnitDecl`, `ExternFnDecl` | 3, 6 | **Erledigt** mit #3575: Das `;` ist optional (#3514). Der Unitname und der Linkstring beenden die Deklaration; der Parser liest danach keinen Code mehr ueber. Vor #3575 schluckte der Scan alles bis zum naechsten `;` -- eine `con` nach `unit m1` ohne `;` verschwand still. Gemessen in tests/unit_extern_semikolon_test.sh. |
| `Set<T>` | 7 | Seit #2825 benutzbar (§7). `T` nur ganzzahlig, `bool`, `char`, Enum; keine Iteration, keine Mengenoperationen. |
| `in {…}` mit pchar / in ConstExpr | 15, 17 | **Erledigt** mit T1 (#2811): Ein Mengenliteral mit Zeichenketten wurde beim ANLEGEN ueber den Inhalt gehasht, bei der ABFRAGE aber ueber die Adresse verglichen -- `land in {"DE","AT"}` war fuer `land = "DE"` falsch, ohne Meldung. Und in einem `con`-Anfangswert fiel `in` durch den Catch-all der Konstantenfaltung und wurde still 0, also immer `false`. Beides ist jetzt auf x86 UND auf dem IR-Weg gemessen; der binaere Catch-all meldet seitdem, statt 0 zu liefern. |
| `**` mit reellem Exponenten | 15 | `2.0 ** 0.5` gibt es NICHT: der Exponent von `**` ist immer ganzzahlig (#2822). Fuer einen reellen Exponenten steht `PowF64` in std/math.lyx. Die Grenze ist gemeldet, nicht still: ein f64-Exponent bricht die Uebersetzung ab. |
| `?[…]` auf pchar oder `parallel Array` | 15 | `a?[i]` (#2821) verlangt eine Basis mit Laenge -- Array mit `{cap,len}`-Kopf oder feste Groesse. Auf einem pchar, einem rohen Zeiger oder einem `parallel Array<T>` wird es GEMELDET: dort gibt es keinen Bereich, den der Operator pruefen koennte. Ebenso ein Index mit Seiteneffekt, der fuer Pruefung und Zugriff zweimal liefe. |
| Rotation auf schmalen Typen | 15 | `<<<` und `>>>` (#2820) rotieren auf 64 Bit, auch wenn der Operand als `uint8` deklariert ist -- schmalere Typen liegen in Lyx in einem 64-Bit-Slot, und `<<`/`>>` halten es genauso. Eine Rotation in der DEKLARIERTEN Breite gibt es nicht. |
| `Map<K,V>` | 14 | Benutzbar seit 1.0.15A (#1152/#1205): Literal, `m[k]` lesen und schreiben, `k in m`, `len(m)`, Deklaration ohne Initialisierung. Schluessel nur ganzzahlig — ein `pchar`-Schluessel wuerde ueber die Adresse verglichen und wird abgewiesen (#1291). Ein fehlender Schluessel liefert 0. `delete m[k]` und `for k, v in m` seit #2831 (§12). Auf einem Map-FELD eines Structs/einer Klasse gehen `m[k]` (lesen, schreiben) `k in m` und `len(m)` seit #3839; ein nie zugewiesenes Feld (`obj.m := {};` fehlt) bricht mit "Map-Feld nicht initialisiert" ab. `delete obj.m[k]` und `for k, v in obj.m` gehen nur ueber eine Variable. |
| `new T[n]` (Heap-Array) | 15 | **Erledigt** -- die Produktion ist nachgezogen: `NewExpr` fuehrt seit 1.0.16G beide Formen. Die Zeile stand hier, solange der Parser mehr konnte als die Grammatik nannte (nachgemessen mit 1.1.6E: `new uint8[n]` und `new int64[4]` belegen Speicher, auch mit zur Laufzeit bestimmter Groesse). Sie bleibt als Standvermerk stehen; eine Abweichung ist es nicht mehr. |
| `&x` (Adress-Operator) | 15 | Gibt es nicht. Ein Ausgabeparameter wird als Zelle uebergeben (`alloc(8)`, danach `peek64`). (#1061) |
| Builtin-Name in einer IMPORTIERTEN Unit | 15.4 | **Erledigt** seit 1.2.15A: auf x86, arm64 und riscv gewinnt der Builtin (Ausnahmen #1311 und lyxos, siehe 15.4). Bis 1.2.14C nahm der IR-Weg fuer einen Teil der Namen die Unit-Funktion. (#2082, #2103) |
| Aufruf ueber indizierten Ausdruck | 15 | `tabelle[i](a)` ist seit #1505 ein Aufruf ueber den berechneten Zeiger (IndexCallSuffix) und fuer Arrays von Funktionszeigern gedacht. Ist der Elementtyp aus der Deklaration bestimmbar (Variable, Parameter oder Feld mit `[N]T` bzw. `T[]`) und KEIN Funktionstyp -- Ganzzahl, Gleitkomma, bool, pchar, char, Array, eigener Struct-, Enum- oder Klassentyp --, weist sema den Aufruf mit Zeile ab (#3570, tests/indexed_call_elem_3570_test.sh). Ein Alias auf `fn(...)` und die Inline-Form gelten als Funktionstyp. Unbestimmt bleibt der Fall, wenn das Element aus einer importierten Unit stammt oder die Basis keine Deklaration hat; dort laeuft der Aufruf wie bisher, und das ist die verbleibende Luecke. (#1053, #1505) |
| Nullable-Suffix, Reichweite der Pruefung | 7 | **Umgesetzt** mit #2830 (Regeln in 20.3); bis 1.3.7B pruefte `T?` nichts. Grenzen: Felder und Methoden IMPORTIERTER Klassen (aus Sicht der rufenden Unit), Aliase, Funktionszeiger-Typen und Builtin-Argumente gelten als unbestimmt (keine Meldung). Eine Verengung eines Feldpfads oder einer Modulvariablen hebt nur eine sichtbare Zuweisung auf, kein Aufruf und kein Alias unter anderem Feldnamen. (#1092, #2830) |
| Attribute ohne Nachweis | 4 | `@critical` wird geparst, in seiner Argumentform geprueft und am Knoten vermerkt -- der Compiler weist die Zusicherung aber **nicht** nach. `@dal` ist seit 1.3.3C (#2918) NICHT mehr darunter: die Stufe steht am Knoten, und die Aufrufkette wird dagegen gehalten (Stufe A und B verlangen einen durchgaengig eingestuften Pfad; kein Ziel darf weniger streng eingestuft sein als sein Aufrufer). Seit #4123 gilt das auch fuer den Aufruf einer importierten freien Funktion (auch `alias.f()`): ihre Stufe wird aus dem Quelltext der Unit gelesen; aus einer `.lyu` geladene Funktionen gelten als uneingestuft. Geprueft wird nur der direkte Aufruf, nicht die Kette innerhalb der Unit; Methoden und Aufrufe ueber Funktionszeiger sind nicht erfasst. Nicht geprueft wird die RICHTIGKEIT der Einstufung -- die kommt aus der System-Sicherheitsbewertung (ARP4754A/ARP4761), nicht aus dem Code. Keine TMR-Verifikation. `@stack_limit` (seit 1.0.14K, #1138), `@wcet` (seit 1.0.14L, #1139), `@flight_crit` (seit 1.0.14M, #1140) und `@integrity` (seit 1.1.15A, #1878) sind NICHT mehr darunter. Sie sind seit #1099 nicht mehr stumm: jedes Vorkommen meldet den fehlenden Nachweis. Wer die Annotation setzt, bekommt sie also als Vermerk, nicht als Beweis. Unbekannte Attributnamen und falsche Argumentformen werden abgewiesen. |
| Typtest `is`, Reichweite | 15 | Zur LAUFZEIT geprueft wird gegen eine Klasse mit Typzeiger: Klassen mit Methoden und seit #3475 jede Klasse einer Vererbungskette, sobald das Programm ein `as` auf eine Klasse dieser Art enthaelt (sonst bleibt das Layout unveraendert). Eine Klasse OHNE Methode und ausserhalb davon bekommt struct-Layout und damit keine VMT; dort ist die Antwort der statisch bekannte Vererbungsweg (plus `null`-Probe), und ein zur Laufzeit eingelagerter anderer Typ waere nicht zu sehen. Wo der statische Typ des Empfaengers nicht bestimmbar ist oder der genannte Typ weder Klasse noch eingebauter Typ ist (Alias, Generik), MELDET der Compiler das, statt `false` zu liefern. (#1094) |
| Cast `as` auf eine Klasse | 15 | `x as K`, wobei K eine Klasse mit Typzeiger ist (Methoden oder Vererbungskette; methodenlose Kettenklassen behalten ihr Verhalten ohne `new` und bekommen nur die Kennung) und x eine Klasse oder ein Interface, das nicht selbst schon K oder ein Nachfahre ist, wird zur LAUFZEIT geprueft (immer, ohne Schalter): ist das Objekt kein K, bricht das Programm mit `invalid cast` und rc 1 ab. `null` bleibt `null`. Ein Interface als Ziel (`x as I`) wird ebenfalls zur Laufzeit geprueft: erfuellt ist I, wenn die Klasse des Objekts oder eine Vorfahrin `implements I` zusagt; ein Interface als Quelle zaehlt ueber sein Objekt (#3639). NICHT geprueft: Quellen ohne Klassentyp (`int64`, `pchar`). Auf den Zielplattformen xtensa/arm-cm bricht ein `as` auf ein Interface beim Uebersetzen laut ab, weil dort keine Pruefung existiert. Ein Ziel ohne Typzeiger (Klasse ohne Kette, ohne virtuelle Methode, ohne `implements`) bricht bei jedem Nicht-null-Objekt ab, das nicht genau K ist; eine Quelle ohne Typzeiger ist genau ihre Klasse und ist daher ebenso zu pruefen (#3609). Vorher schrieb der falsche Downcast still in ein fremdes Objekt (#3475). `x as? K` liefert beim Fehltyp null und hat den Typ K. Ein eingebautes Ziel wandelt bei `x as? T` genau wie bei `x as T` (kein Durchreichen der Bits), und der Ergebnistyp ist T (#3608). |
| Startwerte globaler Variablen | 5 | Ein Startwert, der erst zur Laufzeit feststeht (Aufruf, andere Variable, `new`), wird VOR `main` berechnet: Variablen importierter Units zuerst, danach die eigenen in Deklarationsreihenfolge. Ein Vorwaertsbezug auf eine noch nicht berechnete Variable liest deren 0 (`var x := y + 1; var y := h();` ergibt `x` = 1); ein konstanter Startwert steht von Anfang an da. Gemessen auf x86-64, arm64 und riscv64 (tests/global_startwert_4079_test.sh). (#1164, #4079) |
| `pop` auf leerem Array | 15 | `pop(a)` bzw. `a.pop()` auf einem leeren oder nie angelegten dynamischen Array bricht immer (ohne Schalter) mit `pop from empty array` und rc 1 ab; bis 1.3.7B lieferte es still 0. Ausgenommen die Ziele xtensa/arm-cm (dort weiter 0) (#3478). |
| Doppelte Mitglieder | 9 | Seit 1.1.3G (#1668): zwei gleichnamige Mitglieder in DERSELBEN Klasse werden abgewiesen — zwei Methoden, zwei Felder, oder ein Feld und eine Methode. Lyx kennt keine Ueberladung, es koennte also nur eines gelten. Die Meldung nennt beide Zeilen. In verschiedenen Klassen ist derselbe Name erlaubt, ebenso `override` in einer Ableitung. Fuer freie Funktionen auf Modulebene gilt dasselbe seit #1135. |
| `ClassName()` | 15 | Seit 1.1.3D (#1670): `obj.ClassName()` liefert den Klassennamen als `pchar`. Bei einer Klasse MIT Methoden dynamisch ueber den Typzeiger — eine als Basisklasse deklarierte Variable meldet die tatsaechliche Klasse. Eine Klasse OHNE Methoden traegt keinen Typzeiger; dort ist es der statische Name. Ein Empfaenger ohne bestimmbaren Klassentyp wird gemeldet. Weitergehende Typinformation zur Laufzeit (Feld- und Methodennamen) gibt es NICHT. |
| `static` an Feldern | 9 | `static fn` gibt es (Aufruf ueber den Typnamen, `self` darin abgewiesen). `static` an einem FELD wird abgewiesen: der Zugriff hiesse `A.v`, und diese Schreibweise bezeichnet in Lyx bereits den Byte-OFFSET des Feldes -- std/string.lyx nutzt sie so (`StringBuilder.capacity`). Welche Bedeutung gelten soll, ist eine Sprachentscheidung. Eine Klassenkonstante wird als `con` auf Modulebene geschrieben. (#1090) |
| Default-Werte, Auswertung | 15.1 | Ein weggelassenes Argument wird durch den Default ersetzt, solange die uebersprungenen Parameter am ENDE stehen. Steht hinter einem Default noch ein Parameter OHNE, laesst sich der Default nicht ueberspringen. Der Ausdruck muss zur Uebersetzungszeit feststehen -- er wird an jeder Aufrufstelle eingesetzt, ein nicht-konstanter liefe sonst je Aufruf erneut. Die Kombination aus benannten Argumenten und uebersprungenen Defaults gibt es nicht. (#1089) |
| Tupel-Entpacken, geklammerte Form | 12 | `var (q, r) := f();` gibt es nicht -- §12 (TupleUnpackStmt) schreibt die Form OHNE Klammern vor: `var q, r := f();`. Die DokuWiki fuehrt faelschlich die geklammerte. (#1088) |
| Tupel, Stelligkeit und Elementtypen | 7 | Ein Tupel hat GENAU ZWEI Elemente -- die Aufrufkonvention traegt zwei Rueckgabewerte (`rax`, `rdx`). Mehr wird beim Parsen abgewiesen; die Grammatik in §7 nannte bis 1.0.13P faelschlich `{ "," Type }`. Als Element sind auch Struct- und Klassentypen zugelassen: der Slot haelt den ZEIGER, wie bei jeder Struct-Variablen sonst. Bis 1.0.13P trug der entpackte Name keinen Typ -- der Zeiger kam an, aber `a.v` fand kein Feld und lieferte still `0` (#1122). Der Typ wird jetzt aus dem deklarierten Rueckgabetyp des Aufgerufenen uebernommen, bei freien Funktionen wie bei Methoden (auch geerbten). Ist der Aufgerufene dem Codegen unbekannt (importiert, Builtin), bleibt der Name typlos wie bisher. |
| Rechtsshift, Vorzeichen | 15 | `>>` zieht auf einem vorzeichenBEHAFTETEN Typ das Vorzeichenbit nach (arithmetisch, `SAR`) und fuellt auf einem vorzeichenLOSEN mit Nullen auf (`SHR`) -- massgeblich ist der LINKE Operand. Erkannt wird der Typ, wo er ohne Aufwand feststeht: eine Variable mit deklariertem Typ (lokal oder global), ein Strukturfeld, ein Arrayelement, ein Aufrufergebnis (seit #3836) und der `as`-Cast; ein Rechenausdruck wie `(u + 0) >> 1` gilt als vorzeichenbehaftet. `(x as uint64) >> n` ist damit der ausdrueckliche Weg zum logischen Shift, den Rotationen und Konstante-Zeit-Idiome brauchen. Bis 1.0.13R fuellte `>>` IMMER mit Nullen auf: `-8 >> 1` ergab 9223372036854775804 statt -4, und weil das Ergebnis riesig positiv ist, folgte meist ein Speicher- oder Indexfehler statt einer Meldung (#1125). Der Shift-BETRAG wird wie in der Hardware auf 6 Bit maskiert -- `1 << 64` ergibt `1`, nicht `0`. |
| `in` als Operator | 15 | `x in a..b` prueft die Zugehoerigkeit zu einem Bereich, Grenzen EINSCHLIESSLICH wie beim Bereichsmuster in `match` und beim Bereichstyp; ein offenes Ende (`a..`) ist nach oben unbeschraenkt. Steht rechts kein Bereich, gilt weiterhin die Woerterbuch-Zugehoerigkeit (`schluessel in map`). Bis 1.0.13S lief JEDES `in` in den Woerterbuch-Zweig: `_lyx_map_has` bekam als "Map" das, was der Bereichsknoten hinterliess -- kein Zeiger, sondern die obere Grenze, waehrend die untere unbalanciert auf dem Stack blieb. Der Ausdruck uebersetzte und stuerzte zur Laufzeit ab (#1129). |
| for-Laufvariable, Sichtbarkeit | 9 | Die Laufvariable einer for-Schleife ist BLOCKWEISE, in allen vier Formen (`for i in a..b`, `for i := a to b` / `downto`, die C-artige `for i := a; bed; schritt` und `for i in range(n)`). Sie gilt nur im Rumpf; nach der Schleife ist der Name wieder das, was er davor war -- eine gleichnamige AEUSSERE Variable behaelt ihren Wert (`var i := 40; for i in 0..3 { }` laesst `i` auf 40). Gibt es keine aeussere Variable, ist der Name nach der Schleife unbekannt und sema weist ihn ab. Bis 1.2.21D traf das nur die IR-Ziele: der x86-Codegen liess den Eintrag der Laufvariable in der Lokalenliste stehen, sodass sie die aeussere Variable fuer den REST der Funktion verdeckte -- derselbe Quelltext gab je nach Ziel 4 oder 40 aus (#2277). Die Bereichsgrenzen unterscheiden sich dabei: `a..b` ist einschliesslich, `range(n)` laeuft bis `n-1`. |
| Enum-Werte | 10 | Ein Mitglied ohne eigenen Wert zaehlt vom vorigen weiter, beginnend bei 0; ein ausdruecklicher Wert setzt den Zaehler neu (`A = 5, B, C` ergibt 5, 6, 7 — wie in C). Der Wert muss zur UEBERSETZUNGSZEIT feststehen (Literal, `con`, konstanter Ausdruck) und im Bereich 0..4294967295 liegen: Wert und Nutzlastgroesse teilen sich intern eine int64 (Wert unten, Groesse oben), ein negativer oder groesserer Wert liefe in die obere Haelfte. Beides wird gemeldet. Bis 1.0.14A wurde der angegebene Wert VERWORFEN: der Wertausdruck haengt am Mitglied als Kind und wurde als Nutzlast gezaehlt, womit `E.A` bei `A = 10` den Wert 2^32 + 0 lieferte -- auch dann, wenn der angegebene Wert der impliziten Zaehlung entsprach (#1131, #1157). Fuer Enums mit Nutzlast siehe Abschnitt 10 (#3164). |
| Speicherklassen, Schreibschutz | 11 | Eine Zuweisung an `let`, `co`, einen `con`-PARAMETER und seit 1.0.14C auch an eine `con`-Deklaration wird abgewiesen -- in jeder Form (`:=`, `+=`, `++`, `--`) und in beiden Geltungsbereichen. Bis 1.0.14B fiel die con-Deklaration durch, und das Ergebnis hing vom Ort ab: eine LOKALE `con` liess sich tatsaechlich aendern, bei einer GLOBALEN verpuffte die Zuweisung, weil der Wert als Immediate im Code steht. Derselbe Quelltext tat also je nach Geltungsbereich etwas anderes, gemeldet wurde nichts (#1132). |
| Modul::Name | 10 | Nach `import a.m;` (ohne Alias) bezeichnen `m::x` und `a::m::x` das `pub`-Symbol x dieser Unit: Funktion, `con`, `pub var`, Typ, Enum -- in Ausdruck, Typ, Zuweisungsziel, `new` und Muster. Nach `import a.m as k;` gilt NUR `k::x` (gleich `k.x`; `con`, `pub var` und Enum sind seit #3843 ueber den Alias erreichbar, ein nicht-`pub`-Name nicht). `::` benennt immer ein Modul; eine Variable oder ein Typ namens `m` steht dem nicht im Weg, Enum-Varianten bleiben `E.B`. Abgewiesen werden: unbekannter Modulname, ein Name, den die Unit nicht `pub` exportiert, zwei Importe mit gleichem letzten Segment (voller Pfad oder Alias noetig), und eine Datei, die den qualifiziert verlangten Namen selbst deklariert (dateiweit, auch in anderen Funktionen und als Methodenname). Zwei Units mit gleichem Exportnamen bleiben ohne Alias abgewiesen (#1028) -- `::` loest diesen Konflikt nicht. Ausnahme (#4090): importiert das Hauptprogramm genau eine der beiden Units selbst, gewinnt deren Funktion -- im Hauptprogramm, in ihr selbst und in jeder Unit, die sie selbst importiert; alle anderen behalten die durchgereichte. Gilt nur fuer nicht generische Funktionen mit gleicher Signatur aus Quelltext (keine `.lyu` im Programm). Speicher, der ueber diese Grenze wandert (`src.std.alloc` neben `std.alloc`), muss mit dem passenden `free` zurueckgehen. Ein Wildcard-Import (`a.*`) ist kein Modulname. Die Aufloesung liegt vor dem Codegen, sie gilt daher auf jedem Ziel. |
| Interfaces, Dispatch | 9 | Ein Aufruf ueber eine Variable vom Interface-Typ laeuft ueber die VMT und trifft die Methode der WIRKLICHEN Klasse; die implementierende Methode braucht kein `virtual`. Umgesetzt ueber Selektoren: die Namen aller in Interfaces deklarierten Methoden bekommen je einen festen Slot, den JEDE Klasse an derselben Stelle fuehrt -- nur so trifft der Aufruf, der bloss das Interface kennt, dieselbe Stelle. Mehrere Interfaces an einer Klasse, Vererbung und die Mischung mit `virtual`/`override` sind damit abgedeckt. Bis 1.0.14C wurde das Interface als gewoehnliche Klasse registriert und fuer jede seiner Methoden ein LEERER Rumpf erzeugt, der 0 zurueckgab -- genau den rief der Aufruf ueber die Schnittstelle (#1133). Default-Methoden (#2834): Eine Klasse mit `implements I`, die eine Methode mit Rumpf weder selbst noch ueber eine Elternklasse hat, bekommt eine Kopie des Rumpfs als eigene Methode; `self` ist die konkrete Klasse, Aufruf, `override` und `@wcet` wirken wie bei einer selbst geschriebenen Methode (an einer Default-Methode ist `@wcet(N)` erlaubt, jede Kopie traegt und erfuellt die Schranke; an einer Signatur ohne Rumpf ist es ein Fehler). `@wcet` (FA-8): ein Methodenaufruf -- auch ueber ein Interface -- zaehlt die GROESSTE Schranke aller gleichnamigen Methoden der Unit; traegt eine keine, oder deklariert eine importierte Unit eine Methode des Namens, ist er nicht nachweisbar. `x is I` enthaelt keine Schleife und kostet 0. Default-Methoden eines `pub`-Interface einer direkt importierten oder per `pub import` weitergereichten Unit werden genauso geerbt (Wurzel- und importierte Unit); liegen Basisklasse und Interface in verschiedenen importierten Units oder ist die Kette sonst nicht lesbar, wird abgewiesen; ihr Rumpf bindet in der Unit der Klasse, deshalb abgewiesen: er nennt eine nicht-`pub` Deklaration seiner Unit, oder einen Namen, den die Unit der Klasse selbst deklariert. Abgewiesen ausserdem: zwei Interfaces mit gleichnamiger Default-Methode ohne eigene; Default-Methode eines eigenen Interface in einer Klasse mit importierter Elternklasse (und umgekehrt); ein Interface, das nur ueber einen nicht-`pub` Import einer importierten Unit, `import x.*` oder eine `.lyu` ankommt, wenn die Klasse die Methode nicht selbst definiert. Eine fehlende abstrakte Methode eines importierten oder eigenen Interface ist ein Fehler, wenn sie in der ganzen Elternkette fehlt (lokale Eltern am Knoten, importierte ueber die abgeschriebene Methodenliste); liefert ein Vorfahr sie, genuegt das. Ist die Kette nicht aufloesbar, bleibt es fuer das importierte Interface still, fuer das eigene bei der Meldung. `@wcet` ueber Unit-Grenzen (#3858): jede Unit aus Quelltext wird geprueft (auch als Import und bei `--compile-unit`), gegen alle Units des Laufs; ein Aufruf zaehlt die groesste Schranke aller fremden Fassungen (freie `pub fn` bzw. gleichnamige Methoden), traegt eine keine, ist er nicht nachweisbar. Eine `.lyu` traegt nur GESCHLOSSENE Schranken: der Rumpf und die gerufenen freien Funktionen derselben Unit enthalten keinen Methodenaufruf und keinen fremden Aufruf ausser den schrittfreien Builtins; sonst steht dort keine. Ein Rumpf ohne implementierende Klasse wird nicht geprueft. `x is I` (#2834) ist wahr, wenn die Klasse des Objekts oder eine Vorfahrin `implements I` zusagt (wie `as I`); `null` ist nie ein I; eine Quelle ohne Klassen- oder Interface-Typ ist ein Fehler. Felder in Interfaces gibt es nicht. Bindung (#2834, auf allen Zielen gleich): ohne `virtual` bindet ein Aufruf ueber einen KLASSEN-Ausdruck (auch `self.M()`) statisch an die Fassung der statischen Klasse; nur der Aufruf ueber den Interface-Typ trifft die wirkliche Klasse. Ueberschreibt `F extends A` die Methode `Basis` ohne `virtual`, so liefert `i.Basis()` die Fassung von F, die von A geerbte Methode `Doppelt` mit `self.Basis()` aber die von A. Wer in der geerbten Methode die Ueberschreibung will, schreibt `virtual`/`override`. Bis 1.3.9C band x86-64 jeden Namen, den irgendein Interface fuehrt, spaet. |
| Statische Pruefungen, Reichweite | 20 | Geprueft werden Namen, Stelligkeit und -- seit 1.0.14F/G -- Typen bei Initialisierung, Zuweisung, `return` und Argumenten, dazu die fehlende Rueckgabe, der doppelt vergebene Name im selben Block und die doppelt deklarierte Funktion im selben Modul. Die Typableitung kennt Literale, Variablen mit deklariertem Typ, den `as`-Cast und den Rueckgabetyp einer im selben Lauf deklarierten Funktion; alles andere (Builtins, Importiertes, Feld- und Indexzugriffe, Methodenaufrufe) gilt als unbestimmt und wird NICHT gemeldet. Zwei Muster bleiben ausdruecklich zugelassen: der `as`-Cast (er IST die Umwandlung) und die Null in einem `pchar`-Ziel (Nullzeiger). Eine Zeichenkette in einem GANZZAHL-Ziel war bis 1.0.14H ebenfalls zugelassen, weil `int64` in der stdlib durchgehend als Zeigertyp diente; das ist mit #1221 aufgeraeumt (470 Stellen in 16 Dateien tragen jetzt `pchar`), und seit 1.0.14I wird auch diese Richtung gemeldet. Arithmetik auf `pchar` bleibt ebenfalls zulaessig: `pchar` IST ein Zeiger, `peek8(src + i)` ist die uebliche zeichenweise Iteration. Die return-Pruefung ist KEINE Flussanalyse -- sie meldet nur, wenn im Rumpf gar kein Ausgang (`return`, `throw`, `panic`, `exit`) vorkommt. (#1135) |
| `@stack_limit`, Nachweis | 4 | Die Schranke wird in BYTES angegeben und in zwei Teilen geprueft: der Codegen haelt die RAHMENGROESSE der Funktion dagegen (er kennt sie, wenn er `sub rsp, imm32` patcht), und eine Funktion mit dem Attribut darf nicht rekursiv sein -- ohne nachweisbare Aufruftiefe ist der Gesamtverbrauch unbeschraenkt. Der Aufrufgraph erkennt auch INDIREKTE Zyklen. Beides sind harte Fehler. Die Summe entlang der laengsten Aufrufkette wird seit #2919 gebildet und mit der Schranke verglichen; je Aufruf zaehlen `sub rsp`, Ruecksprungadresse, gesichertes `rbp` (#3820) und die groesste `push`-Tiefe des Rumpfs (Zwischenwerte, Argumente ab dem siebten; #3893), gemessen am fertigen Code ueber den Kontrollfluss; ist sie nicht bestimmbar, wird abgewiesen. Die Summe braucht jedes Ziel der Kette in DIESER Unit: ein Aufruf in eine andere Unit (auch `alias.f()`), ueber einen Funktionszeiger oder auf eine Methode ist nicht nachweisbar und wird abgewiesen (#3768; bis 1.3.14B zaehlten die ersten drei still 0 Byte). **Ziele** (#4087): x86-64 samt macOS/Windows, arm64 (auch macOS, Windows, Android), riscv64 und lyxos. Auf den IR-Zielen wird der Rahmen aus dem fertigen Code gelesen (Prolog, `sub sp`, Stapelargumente, Zwischenablagen) und dieselbe Summe gebildet; die Zahlen sind je Ziel verschieden. Jedes andere Ziel, der IR-Weg fuer x86-64 und `--emit=lbf` weisen das Attribut ab. Nicht erfasst: Stapel der Laufzeithelfer, dynamisch angeforderter Speicher sowie Signal- und Interrupt-Rahmen. Zu beachten: ein lokales `[N]T` mit Skalar-Elementen und hoechstens 256 Elementen (2048 Byte; jedes Element belegt 8 Byte, auch `int8` oder `bool`, #4123), das die Funktion nicht verlassen kann (nur `v[i]`, `len(v)`, `dispose v`; kein Argument, keine Rueckgabe, keine Zuweisung, kein `@`, kein Lambda), liegt nach 1.3.5G (#3202) im Rahmen und zaehlt hier mit. Jedes andere Array (gross, `array<T>`, entkommend, mehrdimensional, Struct-Elemente) bekommt weiterhin einen Heap-Block; der Slot haelt den Zeiger, der Rahmen waechst nur um 8 Byte je Variable. Der Heap-Block geht mit `dispose v;` zurueck (munmap, nicht auf win64) und seit #3387 auch OHNE `dispose` am Ende des Blocks, wenn das Array den Rahmen nicht verlaesst (zusaetzlich zu den obigen Formen sind `push(v, x)` und `pop(v)` erlaubt). Auf arm64/riscv64 darf dabei seit #4106 auch `@v[i]` (Skalar-Elemente) direkt an eine freie, nicht generische Funktion desselben Moduls gehen, deren Parameter nur als Adresse in `peek*`/`poke*` steht oder ebenso gepruefte Parameter erreicht. Bis 1.0.14J war das Attribut ein blosser Vermerk (#1099, #1138). |
| `@wcet`, Nachweis | 4 | Die Schranke zaehlt ITERATIONEN, nicht Zyklen: eine Zyklenzahl braeuchte ein Mikroarchitekturmodell, jede Zahl in einer Kostentabelle waere erfunden und damit ein Beweisanschein. Gezaehlt wird kumulativ -- eine Schleife mit Schranke B, in deren Rumpf I Iterationen stecken, traegt B * (1 + I) bei; zwei geschachtelte Zehnerschleifen ergeben 110. Abzaehlbar sind `for ... to`/`downto` und `for i in a..b` mit literalen Grenzen, `for i in range(A, B)`, jede Schleife mit `limit(N)` (§12; gezaehlt N * (1 + I) + E, E = Iterationen im `exhausted`-Block, #3201) und `while (i < C)` mit literalem Startwert des Zaehlers, konstanter Grenze und GENAU EINER Fortschaltung `i := i + K`, K > 0. Alles andere ist in einer `@wcet`-Funktion ein harter FEHLER, kein stiller Durchlass: `asm`-Bloecke (#3731), ohne `limit`: berechnete Schleifengrenzen, `repeat/until`, das C-artige `for`; ausserdem Rekursion (auch indirekt, ueber den Aufrufgraphen) und der Aufruf einer Funktion ohne eigene Schranke. Traegt der Gerufene selbst ein `@wcet`, geht dessen N in die Summe ein. Kostenfrei sind allein die Speicher-Builtins `peek8/16/32/64`, `poke8/16/32/64` und `exit` -- sie erzeugen geradlinigen Code; die Liste steht in `src/frontend/wcet.lyx`. Importierte Funktionen liegen nicht vor und sind damit nicht nachweisbar, `PrintLn` eingeschlossen. **Erzeugte Allokationen** zaehlen wie `alloc`/`free` von Hand (#4089): `new`, `dispose`, Map-/Set-Literal, Closure, `pchar + pchar` und jedes Feld ausserhalb des Rahmens sind abgewiesen; im Rahmen liegt allein ein `[N]T` mit Skalar-Elementen und N <= 256 (der Codegen rechnet je Element 8 Byte), das nur als `v[i]`, `len(v)` und `dispose v` vorkommt. Gilt auch fuer METHODEN. Bis 1.0.14K war das Attribut ein blosser Vermerk (#1099, #1139). |
| `@flight_crit`, Wirkung | 4 | Schaltet die SSE-Ausnahmen fuer *invalid* (MXCSR-Bit 7) und *divide-by-zero* (Bit 9) frei: der Prolog der annotierten Funktion sichert MXCSR und loescht die beiden Masken, der Epilog schreibt den alten Wert zurueck. Eine entstehende NaN und eine Division durch Null loesen damit SIGFPE aus statt still weiterzulaufen; eine Inf aus einem UEBERLAUF dagegen NICHT -- sie setzt Bit 10, und das bleibt maskiert (#2929: bis 1.3.3B sagte dieser Satz "NaN oder Inf" zu und widersprach damit dem Nachsatz im selben Absatz; gemessen gab `1.0e300 * 1.0e300` unter dem Attribut `inf` und Exit 0, waehrend `1.0 / 0.0` mit 134 endete); der Compiler gibt den passenden Handler mit (`__lyx_fc_handler`, eingehaengt in `main`), der `panic: FPU-Ausnahme (NaN/Inf oder Division durch 0) unter @flight_crit in \`NAME\`` meldet und mit 134 endet. Steht beim Eintritt KEINE `@flight_crit`-Funktion auf dem Stapel (der Handler haengt an `main` und faengt jeden SIGFPE des Programms), lautet die Meldung ohne Attributnennung `panic: FPU-Ausnahme (NaN/Inf oder Division durch 0)` -- bis 1.3.3B nannte sie `@flight_crit` mit leerem Namen (#2929). **Reichweite: dynamisch.** MXCSR ist THREAD-Zustand -- ab dem Eintritt gilt der Trap auch fuer alles, was die Funktion RUFT, bis sie zurueckkehrt; ein Maskieren vor jedem Aufruf wuerde die Zusage an der ersten Funktionsgrenze enden lassen. Gilt auch fuer METHODEN. Nicht erfasst: Ueberlauf (Bit 10), Unterlauf (Bit 11) und Ungenauigkeit (Bit 12) bleiben maskiert -- zugesagt sind NaN und Inf, nicht jede IEEE-Ausnahme. Ganzzahlige Division durch 0 (#DE) loest denselben SIGFPE aus und wird vom Handler mitgemeldet; deshalb nennt der Text beide Anlaesse. Bis 1.0.14L war das Attribut ein blosser Vermerk (#1099, #1140). |
| `@redundant`, Reichweite und Pruefung | 4 | Die Variable wird DREIFACH abgelegt (TMR): drei Zellen hintereinander, Lesen ueber die Mehrheitsentscheidung, Schreiben in alle drei. Der Voter HEILT dabei die Minderheit -- eine verfaelschte Kopie wird ueberstimmt und korrigiert. Gilt seit 1.0.15A auch fuer GLOBALE Variablen (auf arm64/riscv64 seit #4042; drei Datenzellen im Abstand 4096 Byte, Anfangswert in allen dreien; #2916); bis dahin wirkte das Attribut auf Modulebene gar nicht: acht Byte, kein Voter, kein Hinweis (#1141). Die Adresse-von-Form `@x` liefert die Adresse EINER Kopie und umgeht damit den Voter; ein Schreibzugriff darueber geht beim naechsten Mehrheitsentscheid verloren. Das wird gemeldet -- unter `--verify-tmr` als Fehler, sonst als Warnung. `--verify-tmr` druckt ausserdem die Bilanz (Variablen, gevotete Lesezugriffe, dreifache Schreibzugriffe, Umgehungen) und schlaegt mit Exit 1 fehl, sobald ein Zugriff am Voter vorbeigeht; eine Bilanz ohne Fehlschlag waere nur ein Bericht. Ausdruecklich NICHT zugesagt (#2916): Lokale Kopien liegen im Rahmen weiterhin direkt hintereinander (rbp-16, rbp-8, rbp+0); ein Speicherdefekt, der zwei benachbarte Bytes trifft, kann dort zwei Kopien zugleich verfaelschen. Eine Trennung wuerde die Rahmengroesse aendern, die `@stack_limit` zusagt. `is_tmr(x)` (#2909): eine Konstante zur Uebersetzungszeit, 1 fuer eine @redundant-Variable, sonst 0; x muss ein Bezeichner sein, ein Ausdruck wird laut abgelehnt. `tmr_upgrade(x);` (#2909) macht eine lokale skalare Variable nachtraeglich zu @redundant: eine Anweisung auf Oberebene des Funktionsrumpfs, nur x86-64, nicht in Schleife oder Zweig, nicht bei `@x` auf die Variable. Ab dieser Stelle liegen drei Kopien im Rahmen, der alte Platz ist durch den Namen nicht mehr erreichbar. Sprachregel (#3487): `tmr_upgrade` wirkt nur auf lokale Variablen. Eine globale Variable ist fuer alle Funktionen von Anfang an sichtbar; sie wird deshalb mit `@redundant` deklariert, sonst wird der Aufruf abgelehnt. Die Pruefung ungeschuetzter Weitergabe ist unter `--verify-tmr` umgesetzt (#2909 Abnahme 3, ohne Typattribut): `return k;` und jeder Aufruf mit dem blossen Namen als Argument sind ein Fehler mit Quellzeile (Exit 1); `is_tmr` und `tmr_upgrade` sind ausgenommen. Ohne den Schalter wird nichts davon geprueft. `TmrGekippt()` (#2911): Anzahl der globalen @redundant-Variablen mit abweichenden Kopien, nur lesend (keine Heilung, kein Zaehler); nur x86, auf arm64/riscv laut abgelehnt. |
| Binaere Operatoren, Typen | 15 | Die Operanden von `+ - * / %` und `^ & \| << >>` werden auf ihre Typen geprueft: `bool` ist dort keine Ganzzahl (`true + 1` ergab 2) und `pchar` kein Rechenwert (`"abc" * 2`). Die Meldung nennt den Operator und beide Typen. ZUGELASSEN bleibt, was die Sprache umgesetzt hat: die VERKETTUNG `pchar + pchar` (der Codegen emittiert dafuer StrConcat), die ZEIGERARITHMETIK `pchar + int64` und `pchar - int64` (auch `int64 + pchar`; `peek8(src + i)` steht im Bestand an 807 Stellen) und die BOOLESCHE ALGEBRA `^`, `&`, `\|` auf zwei Wahrheitswerten. Geurteilt wird nur, wenn BEIDE Typen bestimmt sind. Vergleiche bleiben unberuehrt. (#1143) |
| `Print`/`PrintLn`, Typbestimmung | 15 | Der Drucker waehlt die Ausgaberoutine zur UEBERSETZUNGSZEIT (`cg_inferPrintType`): Zeichenkette, Gleitkomma, Wahrheitswert, sonst Ganzzahl. Eine VERKETTUNG als Argument fiel bis 1.0.15A durch und wurde als Zahl ausgegeben -- `PrintLn("Wert: " + IntToStr(7))` druckte die Adresse. Die Verkettung selbst war dabei immer richtig; nur ihre Einstufung fehlte (#1143). Ein Aufruf wird seit #1058 ueber den deklarierten Rueckgabetyp beziehungsweise die Liste der Zeichenketten-Builtins eingestuft. |
| `PrintBool` / `EPrintBool` | 15 | `PrintBool(b)` schreibt `true` oder `false` MIT Zeilenumbruch auf die Standardausgabe, `EPrintBool(b)` schreibt dasselbe, ebenfalls MIT Zeilenumbruch, auf die Fehlerausgabe. So auf x86-64 und auf den IR-Zielen (#3894). Bis 1.3.11E schrieb `EPrintBool` ohne Zeilenumbruch. |
| Benannte Argumente, Auswertungsreihenfolge | 15.1 | `F(b: 2, a: 1)` ordnet richtig zu, wertet die Argumente aber in PARAMETERREIHENFOLGE aus, nicht in der geschriebenen. Bei Seiteneffekten in den Argumenten ist das sichtbar. Wo die Deklaration nicht herangezogen werden kann (freie importierte Funktion, extern, variadisch, generisch, Builtin, Interface einer anderen Unit), werden benannte Argumente ABGEWIESEN statt stillschweigend positionell genommen. Methoden und Konstruktoren -- auch importierter Klassen -- ordnen sie zu, ebenso die Ruempfe importierter Units auf allen Zielen; ein uebersprungener Vorgabewert VOR einem belegten Parameter wird dort eingesetzt (an Methoden importierter Klassen auf x86 nur Zahl- und Zeichenkettenliterale -- andere Vorgaben scheitern laut; liegt die Unit nur als `.lyu` ohne Quelle vor, werden benannte Argumente an Methoden abgewiesen, ebenso weggelassene, wo die `.lyu` die Vorgabe nicht traegt, etwa eine Zeichenkette). Die Typen der Argumente werden dabei nach dem NAMEN verglichen, auch an Methoden derselben Datei. (#1087, #4018, #4039) |
| Einheitentypen, Semantik | 11 | `utype N: Dim = Faktor` wirkt: bei Zuweisung zwischen Einheiten DERSELBEN Dimension rechnet der Compiler mit dem Faktorverhaeltnis um. utype-Werte liegen als f64 (#1955): `2500 M` nach `Km` ist `2.5`. `type K2 = Km` ist dieselbe Einheit (#4042). Die DIMENSION wird geprueft: Zuweisung ueber Dimensionsgrenzen, Addition zweier Dimensionen und das Verrechnen mit einer dimensionslosen Zahl werden abgewiesen. Erlaubt bleiben ein Literal als Wert (`var a: Km := 2`), die Skalierung mit einer Zahl (`a * 3` behaelt die Einheit) und der `as`-Cast als bewusster Fluchtweg. `range LO..HI` bricht ausserhalb mit `panic` ab, `wraps LO..HI` rechnet in den Bereich zurueck, `saturates LO..HI` klemmt auf die Grenze (#2898, nur x86-64). Auf allen Zielen weist sema ein `var` ohne Typ ab, dessen Startwert eine Einheit hat, auch aus Element, Feld oder Ergebnis (#4042). Die IR-Ziele (arm64, riscv64, wasm32, lyxos) rechnen um und setzen `range`/`wraps` durch (#3894), an Variable, Konstante, Feld, `as`, `+`, `-`, Vergleich und seit #4042 auch an Parameter, Rueckgabe (auch Methode, Konstruktor, Interface), Array-Element, Tupelelement, Typargument einer generischen Funktion dieser Datei und `fn`-Typ (seit #4113 an denselben Stellen wie auf x86-64, siehe unten; wasm32 kennt keine Funktionswerte). Laut abgewiesen bleiben dort: gleichnamige Funktionen oder Methoden mit verschiedenen Einheiten, sofern an der Aufrufstelle die Deklaration unbekannt ist oder ihre Rueckgabe gelesen wird; eine Funktion oder Methode mit Einheit als Wert ausser an einen `fn`-Typ mit genau denselben Einheiten; Wert unbekannter Art (Aufruf ueber einen Funktionswert ohne Einheit) an ein Ziel mit Einheit. Seit #4113 gehen `match`-Werte (alle Faelle dieselbe Einheit) und oeffentliche Modulvariablen/Konstanten mit utype aus importierten Units. arm-cm und xtensa weisen Faktoren und Grenzen ab. x86-64 rechnet seit #4011 auch an Parameter, Rueckgabe, Tupel, Array-Element, unaerem Minus, `match`, `p^` auf `^Km`, `fAbs`/`fFloor`/`fCeil`/`fRound`, Zuweisung an eine Modulvariable und Konstanten um, seit #4042 auch am Typargument einer generischen Funktion derselben Datei (`id<Km>(m)`: Argument in `Km`, Ergebnis `Km`; sema prueft den Rumpf je Instanz mit ersetztem Typparameter); stehen mehrere Faktoren im Programm und ist die Einheit eines Ausdrucks nicht bestimmbar (etwa durch ein Builtin), oder steht ein utype mit Faktor oder Grenzen als Typargument einer importierten generischen Funktion, weist x86-64 ab. Einheiten duerfen seit #4042 auch in einem fn-Typ stehen (`fn(Km): M`, auch als Alias) -- als Typ eines Locals, einer Modulvariable, eines Felds, eines Arrays fester Groesse, als Rueckgabetyp und als Parameter einer freien Funktion oder Methode der Hauptdatei sowie an Lambda-Parametern und am Konstruktor (#4113); ein Alias darf auch aus einer importierten Unit stammen, und `var f := <Lambda oder Ausdruck mit fn-Typ>` ohne Typangabe uebernimmt dessen Signatur. Gleich auf x86-64, arm64 und riscv64 (#4113): der Aufruf ueber den Wert wandelt Argumente und Ergebnis, und ein Funktionswert passt nur in einen fn-Typ mit je Platz derselben utype. Dynamische Arrays, der Methodenwert `obj.M` einer Methode mit solchem Parameter, geschachtelte fn-Typen und eine exportierte Deklaration mit solchem fn-Typ in einer importierten Unit (Parameter oder Rueckgabe einer `pub fn`, `pub var`, Felder und Methoden eines Typs, generische Funktion) weisen ab; innerhalb der Unit gelten dieselben Regeln wie in der Hauptdatei (#4125). Ein Methodenwert `obj.M` passt in einen fn-Typ mit denselben Einheiten, sofern die Klasse in derselben Unit steht und jede Ueberschreibung in einer Ableitung dieselben Einheiten traegt, ebenso ein blanker Funktionsname ohne Typangabe (`var f := d`); Grenzen einschliesslich, konstante Werte meldet der Compiler sofort. Bis 1.0.13D war `utype` ein Typalias mit dekorativem Faktor, und `range`/`wraps` parsten gar nicht (#1110). Abgeleitete Dimensionen (`dim Speed = Meter / Second`) werden gerechnet (#1962): `laenge / zeit` passt nur an eine Einheit dieser Dimension. `^M` und `^Km` sind verschiedene Zeigerziele (#4042). Arrays zweier Einheiten einer Dimension duerfen nebeneinander stehen; Elemente rechnen um, das Array als Ganzes geht dann nur an ein Ziel derselben Einheit (#4042, x86-64). Arrays verschiedener Dimension lassen sich nie zuweisen. |
| Array als Funktionsparameter | 6 | `fn F(a: int64[4])` uebergibt den ZEIGER auf die Ablage: der Callee liest und schreibt denselben Speicher, eine Zuweisung darin ist beim Aufrufer sichtbar. Die deklarierte Groesse wird mitgenommen, `len(a)` liefert sie, und die Bereichspruefung unter `--runtime-checks` (#1156) greift auch hier. Gilt fuer alle Uebergabewege: Register, Stack (ab dem siebten Argument) und Methodenparameter. Bis 1.0.13F fehlte im Callee die Merkung "das ist ein Array" — der Indexzugriff fiel in den Zweig fuer einen rohen Zeiger, lieferte lesend eine Adresse und schrieb ins Leere (#1115). Die Schreibweise `array[T]` gilt seit #3172 wie `array<T>`, auch als Parametertyp. |
| Array mit Struct-/Klassen-Elementtyp | 7 | `T[N]` haelt ZEIGER-Slots: `arr[i] := s` KOPIERT den Inhalt von `s` in das Objekt des Slots (x86 seit #1612, IR-Ziele seit #3272), und `arr[i].feld := x` wirkt danach nur auf das Element, nicht auf `s`. Die Slots werden bei der Deklaration mit frischen Objekten belegt — ein `arr[0].v := 42` braucht also kein vorheriges `new`, genau wie ein `var s: S;` seit WP-10d angelegt wird. Belegt werden `16 + N*8` Byte: die 16 sind der `{cap,len}`-Kopf, den der Indexzugriff ueberspringt. Bis 1.0.13C wurde der Elementtyp am Local nicht vermerkt, `arr[0].v` bekam Feldoffset -1 und lieferte still `0`; ausserdem wurden nur `N*8` Byte angefordert, die Zugriffe lagen also um einen Kopf verschoben dahinter (#1109). Als Parameter sind die feste Form (`T[N]`) und die dynamische (`T[]`, `array<T>`) mit Struct-Elementen nicht austauschbar: die Elemente liegen verschieden, sema weist die gemischte Uebergabe ab (#3796). Ein Struct-/Klassenfeld vom Typ `array<T>`/`T[]` geht als Array-Argument durch; ein Feld fester Laenge (`T[N]`, T = int64, uint64, f64, pchar; N bis 512) geht an einen Parameter `T[N]` einer freien (auch generischen) Funktion, einer Methode (nicht virtuell, `super.M`, oder virtuell im Programm -- nicht in einer Unit --, dann muss jede Ueberschreibung dieselben Regeln erfuellen) oder einer Methode eines Interface dieser Datei (nicht in einer Unit; jeder gleichnamige Methodenrumpf der Datei samt Default-Methode muss die Regeln erfuellen, #4046) derselben Uebersetzung als Kopie mit Rueckschreiben nach dem Aufruf, wenn die Funktion den Parameter nur als `p[i]`/`len(p)` nutzt oder so weiterreicht (auch `var q: ^T := @p[i]` / `g(@p[i])`, solange nur `q^` benutzt wird, und `var g := fn .. p[i] ..`, solange `g` nur direkt und nicht aus einem weiteren Lambda gerufen wird; jedes andere Vorkommen gilt als Entweichen und wird abgewiesen, #4046), das Objekt ein Local, Parameter oder `self` (auch `x[i].a` mit Zahl oder Local als `i`; oder eine Modulvariable, die die Funktion samt gerufener Funktionen nicht nennt) ist und weder im Empfaenger noch in einem weiteren Argument steht; alles andere wird abgewiesen (#3810). Bei einer Methode eines IMPORTIERTEN Interface oder einer importierten Klasse (und bei einem eigenen Interface, dessen Methodennamen auch eine importierte Klasse fuehrt) werden alle Methodenruempfe dieses Namens mit Array-Parameter an derselben Stelle geprueft, in allen Units (auch private) und in der Programmdatei: jeder muss die Kopie vertragen und dieselbe Form `T[N]` haben. Weist einer `p[i]` zu, gelten fuer alle die Verbote schreibender Funktionen. Der Weg geht nur in einer Programmuebersetzung (nicht mit `--compile-unit`, nicht in einer importierten Unit), nicht wenn eine Unit nur als `.lyu` vorliegt, und als Empfaenger bei einem Aufrufergebnis nur fuer eine freie Funktion (#4046). An eine IMPORTIERTE freie Funktion (nicht generisch, ohne Namensraum) geht die Uebergabe, wenn ihr Rumpf die Kopie vertraegt (dieselben Regeln; schreibt sie `p[i]`, darf sie und jede gerufene Funktion kein Feld `X.f[i]` zuweisen, nicht werfen, nicht ueber Zeiger zugreifen und nichts Unbekanntes rufen) und das Objekt lokal ist. Die Angabe steht in der `.lyu` (Parameter-Flagbyte Bit 4 lesbar, Bit 5 schreibt; #4046). Abgewiesen ist auch die Uebergabe ueber ein ungeprueftes Aufrufziel (Funktionswert, `f[i](..)`, `new`, importierte generische Funktion, Namensraum) und an eine Funktion, die `p[i]` zuweist und werfen kann -- `throw` selbst oder ueber eine gerufene Funktion, oder ein Aufruf, dessen Rumpf hier unbekannt ist (Methode, Funktionswert, Import) --, weil der Wurf am Rueckschreiben vorbeispringt (#4032). Zurueckkopiert wird nur, wenn die Funktion `p[i]` zuweist. Weist bei virtuellen oder Interface-Aufrufen EINE Fassung `p[i]` zu, gelten die Verbote fuer schreibende Funktionen fuer ALLE Fassungen (#4046). Ein zweiter Weg auf dasselbe Objekt (Alias, Modulvariable) sieht waehrend des Aufrufs den alten Stand; weist die Funktion `p[i]` zu und auf anderem Weg auch ein gleichnamiges Feld (`X.a[i] :=`), wird abgewiesen. Weist die Funktion `p[i]` zu, wird sie auch abgewiesen, wenn sie selbst oder eine gerufene Funktion ueber einen Zeiger zugreift (`p^`, `poke*`) -- er koennte in das Feld zeigen (#4046). Die Zuweisung des ganzen Objekts erkennt die Pruefung nicht; sie geht beim Zurueckkopieren verloren. In importierten Units geht die Uebergabe nur fuer `self.f`. Zuweisung aus einem Element (#3798), gemessen mit 1.3.9A: Bei einem Struct-Element kopieren `var z: S := arr[i]` und `z := arr[i]`. Eine methodenlose Klasse ueber 8 Byte im dynamischen Array kopiert nur die Deklaration `var z: K := arr[i]`. Die Zuweisung `z := arr[i]` an eine Variable oder ein Feld weist sema ab: sie band an die Stelle im Array, die ein `push` freigeben kann. Als Argument (`f(arr[i])`) wirkt der Parameter auf das Element; legt die Funktion ihn ab (`return`, Feld, Modulvariable, Lambda, auch ueber eine weitere Funktion), weist sema den Aufruf ab (#3812; ohne Urteil: Funktionszeiger, `new`, rumpflose Funktionen). `new S[n]` geht am Blockende zurueck, wenn das Array und kein Element als Wert den Block verlaesst. Bei Structs zaehlt als Entweichen auch ein als Wert benutztes Feld, das kein eingebauter Grundtyp ist (`return a[i].inner`, `g := a[i].arr`; weiter projiziert wie `a[i].inner.x` nicht); dann bleibt der Block (#3812). Das gilt fuer die FESTE Form `T[N]` auf allen Zielen (x86, arm64, riscv; auf den IR-Zielen seit #3272). Ein DYNAMISCHES `T[]`/`Array<T>` mit Struct-Elementen haelt die Elemente dagegen INLINE (Schrittweite = Structgroesse, mindestens 8 Byte; ein Struct bis 8 Byte belegt einen Slot): `new T[n]` belegt n*Schritt, `a[i] := s` und `a.push(s)` kopieren den Inhalt (auch bei `struct` mit Methoden und im Array-Literal, #3528), `a[i]` ist die Elementadresse (#3272; `push` und Structs bis 8 Byte seit #3383; ein Struct-Element ueber 8 KiB ist fuer `push` auf ein leer angelegtes Array nicht vorgesehen). Ein mehrdimensionales `[N][M]T` als lokale oder globale Variable uebersetzen x86-64, arm64 und riscv64 (auch mit Struct-Elementen: N*M Objekte, `g[i][j] := s` kopiert). Ein `[N][M]T`-Feld in einem Struct oder einer Klasse haelt die Elemente inline, auch mit Wert-Struct-Elementen (#3797); Klassen-Elemente sind nicht umgesetzt und werden beim Feldzugriff abgewiesen; Structs mit Methoden weist x86-64 dort ab. Bis #3530 wiesen die IR-Ziele es ab (#3383). Ein `array[T]`, `Array<T>` oder `T[]` OHNE Initialisierung wird seit 1.0.13H ebenfalls belegt: leer, mit `{cap,len}`-Kopf (`len` = 0). `len(a)` liefert damit 0 statt auf eine Null zu treffen, und ein Schreibzugriff kommt an; `push` findet den Zeiger gesetzt vor und legt nicht erneut an. Bis 1.0.13G war die Variable null, und nur `push` legte an — beim ERSTEN Aufruf (#1177). |
| Aggregate auf Modulebene | 10 | Ein globales `[N]T` oder ein globales Struct passt nicht in den 8-Byte-Slot der Variablen. Es bekommt seit 1.0.16G einen eigenen Block im Datenbereich -- `{cap,len}`-Kopf plus `N*8` Byte beim Array, die Feldgroesse beim Struct --, der Slot traegt einen ZEIGER darauf; das ist dieselbe Form, die ein Local zur Laufzeit per mmap anlegt, nur schon zur Uebersetzungszeit. Damit wirken `q[0] := 3`, `s.x := 3`, `len(q)` und ein Array-Literal als Startwert auch auf Modulebene, und der Typ darf UNTER der Variablen deklariert stehen (das Layout wird vorgezogen). Bis 1.0.16G blieb der Slot 0: `q[0] := 3` schrieb nach Adresse 16 und stuerzte ab, `s.x := 3` verpuffte still, und ein Array-Literal als Startwert fiel ersatzlos weg -- der zugehoerige Test druckte 0/0/0 und galt trotzdem als gruen (#1256, #1299). Struct-Elemente in einem globalen `[N]S` gehen nach 1.3.5G (#3355): die N Objekte liegen zusammenhaengend im Datenbereich, jeder Slot zeigt auf eins (bis dahin gemeldet, #1256). Nicht umgesetzt und deshalb GEMELDET: `@redundant` auf einem Aggregat und eine Elementzahl, die keine Konstante zwischen 1 und 33554431 ist. |
| Capability-Argumente, Wirkung | 22 | Der Capability-NAME wird geprueft, der ARGUMENTNAME seit 1.0.13C ebenfalls: ein unbekannter Schluessel (`fs.read(pfad: …)`) und ein Argument an einer Capability, die keine nimmt, werden abgewiesen. Gueltige Schluessel: `path` (fs.*, process.exec), `host`/`port` (network.*), `bus` (i2c/spi), `cs` (spi), `vendor`/`product` (usb). Der WERT wirkt seit #3890 auf x86-64 Linux bei `path` (fs.* ausser `fs.perm`, `process.exec` mit absolutem Pfad), `port` und `host` (`network.tcp.connect`, `network.tcp.bind`, `network.udp.bind`, seit #4023 auch `network.udp.connect`, wenn weder `udp.bind` noch `unix` noch `raw` deklariert ist; `host` als IPv4- oder IPv6-Literal bzw. -Netz), `bus` und `cs`. `pin` und ein Rechnername als `host` werden seit #4116 abgewiesen (auch in `grant` und `restrict`). Jede andere Angabe (`vendor`, `product`, `unix`, `raw`, `extern fn`, Methoden, andere Ziele) meldet der Compiler; die Capability wirkt dort als Ja/Nein (#1108). Die Grenzen stehen in `docs/cdc-registry.md`. Die PortSpec-Bereichsform (`"host":8000-9000`) parst seit 1.0.13C und wird auf Start <= Ende geprueft. |
| Ganzzahl an f64 ueber einen Funktionswert | 7 | Ein Aufruf ueber einen `fn`- oder `method`-Wert nimmt fuer einen `f64`-Parameter keine Ganzzahl: auf x86-64 wird er wie der direkte Aufruf abgewiesen (#4038, `tests/methodenref_4038_test.sh`). Offen auf arm64/riscv64: bei `var f := d` oder importiertem `fn`-Typ geht eine Ganzzahl-Variable ohne Typangabe als Bitmuster durch (#4042). |
| Gleitkomma nach Ganzzahl | 7 | `f as T` und `fToInt(f)` saettigen (#3565). `f as T` saettigt auf den ZIELTYP `T`: ein Wert ueber dem Bereich ergibt die groesste, einer darunter die kleinste Zahl von `T`; `NaN` ergibt `0`. Das gilt fuer `int8`, `uint8`, `int16`, `uint16`, `int32`, `uint32`, `int64` und `uint64` und fuer f64- und f32-Quellen. `uint64` saettigt nach oben auf 2^64-1, nicht auf 2^63-1; ein negativer Wert ergibt 0. `fToInt(f)` saettigt auf `int64`. Gemessen mit `tests/f2i_schmal_3565_test.sh` auf x86-64 nativ, arm64 und riscv64 unter qemu und wasm32 unter node, jeweils in der Laufzeit und in der Konstantenfaltung (`con K := x as T`), gegen ein Referenzmodell. lyxos (#3800): die Laufzeitwandlung laeuft im selben Test ueber den lokalen LBF-Lader unter Linux; auf dem Geraet und in der Konstantenfaltung ist lyxos nicht gemessen. xtensa und arm-cm haben kein Gleitkommabackend und weisen die Wandlung zwischen Gleitkomma und Ganzzahl beim Uebersetzen laut ab (#4026; vorher reichten sie den Wert unveraendert durch, #2160). Bis zu dieser Fassung wurde der 64-Bit-Wert zuerst gesaettigt und danach auf die Breite gekuerzt: `1e36 as int8` ergab -1 statt 127, und `uint64` saettigte auf 2^63-1. Bis 1.3.8B lieferte x86-64 fuer NaN, +1e36, -1e36 und +inf jeweils -2^63, riscv64 NaN als 2^63-1. Der Cast `x as f32` (auch ueber einen Alias) rundet auf die f32-Genauigkeit, zur Laufzeit und in Konstanten (#3786, `tests/f32_rundung_3786_test.sh`): `16777217.0 as f32` ergibt 16777216. `f32`, `f16` und `bf16` haben an jeder Speicherstelle ihre Breite, wie die schmalen Ganzzahltypen (#4082): Local (Startwert, Zuweisung), Modulvariable, Parameter (auch Lambda und Methode), Rueckgabe (auch Tupel), Konstante, erfasste Variable, Struct-Feld (auch ueber einen Alias) und Array-Element runden beim Speichern wie `x as f32` / `as f16` / `as bf16`; die Wandlung einer Ganzzahl liegt davor. Gerechnet wird weiter in f64, der Slot bleibt acht Byte (#1127). `f16`/`bf16` gelten auch ueber einen Alias. Das gilt auch fuer Array-Elemente eines IMPORTIERTEN Alias; sie liegen in acht Byte, ein Array davon ist deshalb nicht mit `f32[]` austauschbar (#3811). Seit #4112 runden bzw. kuerzen auch Map-Werte (Literal und `m[k] := v`), und ein Alias auf einen schmalen Ganzzahltyp (`type B = int8`, auch importiert) kuerzt an denselben Speicherstellen wie `int8` selbst. Gemessen mit `tests/f32_speichern_4082_test.sh` auf x86-64, arm64 und riscv64. xtensa und arm-cm weisen ein Speichern in `f32` beim Uebersetzen ab (#3806). Auf lyxos ist die Rundung ueber den lokalen LBF-Lader unter Linux gemessen, nicht auf dem Geraet. xtensa und arm-cm haben kein Gleitkomma und weisen `as f32` laut ab (#3806). |
| Schmale Ganzzahltypen, Breite | 7 | `intN`/`uintN` mit N < 64 belegen einen vollen 64-Bit-Slot; gekuerzt wird beim SPEICHERN, vorzeichenbehaftet bei `intN`, vorzeichenlos bei `uintN`. Erfasst sind Initialisierung, Zuweisung, Parameter, Rueckgabe, globale Variablen und der `as`-Cast; Strukturfelder liegen ohnehin in ihrer eigenen Breite. Bis 1.0.11D fand die Kuerzung an KEINER dieser Stellen statt (`var a: int8 := 130` ergab 130 statt -126), und `as int8`/`as int16` kuerzten nur in der kurzen Schreibweise (`as i8`) -- #1151. Ein konstanter Wert, der nicht in die Breite passt, wird gekuerzt und seit #3399 mit einer Warnung gemeldet (Bitmuster der Breite wie `int8 := 0xFF` und `uint32 := 0 - 1` bleiben still); nur Konstanten ueber `_constIntOf` (Literal, `con`, `+ - * <<`), nicht 64 Bit. Eine globale Variable mit BERECHNETER Initialisierung wird berechnet und beim Speichern gekuerzt (siehe "Startwerte globaler Variablen"). Seit #3436 melden auch typisierte `con` (`con X: uint8 := 300;`) und Elemente fester Arrays (`a[1] := 300` bei `var a: uint8[4]`) dieselbe Warnung; Argumente an Methoden und an importierte Funktionen sind noch nicht erfasst (Rest). |
| Wahrheitswert und Ganzzahl, Umwandlung | 7 | `bool` und `int64` sind in der Typklasse eins und mischen sich. Seit #3224 meldet der Uebersetzer bei Initialisierung, Zuweisung, Argument und Rueckgabe eine Warnung, wenn der Wert ein Bezeichner oder ein Literal ist (`var c: bool := n;`, `var k: int64 := c;`, `var b: bool := 1;`). Gemessen in src/, std/ und tests/ (1804 Dateien): 0 Fundstellen dieser Art. Die BEDINGUNG `if (n)` / `while (n)` mit einer Ganzzahl bleibt ungemeldet: ~6400 Stellen im Bestand, Entscheidung gegen eine Warnung. Ein Ausdruck (Vergleich, Aufruf ohne sicheren Typ) bleibt ebenfalls still; sichere Typbestimmung fehlt dort. Mit `as` ist die Umwandlung ausdruecklich geschrieben und schweigt. Festgelegt (#3567): `x as bool` ist `x != 0` fuer jede Ganzzahlbreite und auf allen Zielen -- `2 as bool` und `256 as bool` ergeben `true`, `(0 as bool) as int64` ergibt 0. Bis #3567 ergab `2 as bool` in einer Rueckgabe den Wert 2, und `256 as bool` ergab 0. Aus einer Gleitkommazahl gilt `x as bool` ist `x != 0.0` (#3631): NaN ergibt `true`, `-0.0` ergibt `false`, auf allen Zielen, fuer Laufzeit- und Konstantenoperand. |
| Indexzugriff, Bereichspruefung | 15 | Ein konstanter Index auf eine Variable mit fester Groesse (`int64[N]` oder ein Array-Literal als Initialisierung) wird zur UEBERSETZUNGSZEIT geprueft und ausserhalb der Grenzen abgewiesen -- ohne Schalter. Berechnete Indizes prueft der erzeugte Code nur unter `--runtime-checks`; dann bricht ein Zugriff ausserhalb mit `panic` ab ("index out of bounds"). Der Vergleich ist vorzeichenLOS, ein negativer Index faellt also in denselben Zweig. `@bounds_check(true)` fordert sie umgekehrt AN und wirkt damit auch OHNE `--runtime-checks`; `@bounds_check(false)` schaltet sie im Geltungsbereich ab, auch WENN die Option gesetzt ist -- die Direktive steht naeher am Code. Bis 1.0.13Q war die Direktive nur in der Richtung `false` wirksam: der Vorgabewert stand auf "an", "angefordert" und "nicht gesetzt" waren nicht zu unterscheiden, und `@bounds_check(true)` erzeugte dieselbe Binary wie gar keine Angabe (#1124). NICHT geprueft wird, wo es keine Laenge gibt: roher Zeiger, `pchar`, Array-Parameter. Inline liegende Felder `[N]T` eines Objekts werden seit #3470 geprueft. Bis 1.0.11D emittierte `--runtime-checks` fuer Indizes gar nichts -- der Zugriff las still den Speicher dahinter (#1156). Die Pruefung erzeugen x86-64 und seit #3470 arm64, riscv64, lyxos und wasm32 (Reichweite: 20.3). Die Pruefungen an einer `Ansicht<T>` (Zugriff und Erzeugung, #3169) stehen beim Abschnitt `SliceSuffix`. |
| Indexzugriff, Elementtyp | 15 | `s[i]` auf einem `pchar` liest bzw. schreibt das BYTE i (Schrittweite 1, Wert 0..255) -- auf allen Zielen und fuer jede Herkunft des pchar: Variable, Parameter, Modulvariable, Konstante, Feld, Literal, `x as pchar`, Aufruf mit pchar-Rueckgabe. Ein Index auf einen SKALAR (`int64`, `bool`, `char`, `f64` ...) hat keine Bedeutung und wird abgewiesen; ein Byte ist `peek8(p + i)` oder `(p as pchar)[i]`, ein Maschinenwort `peek64(p + i * 8)`. Bis 1.2.15A lief der IR-Weg (arm64, riscv, lyxos) fuer pchar mit 8-Byte-Schrittweite, x86 kannte pchar nur als Bezeichner, und `p[i]` mit `p: int64` lieferte auf x86 den Zeiger selbst, im IR-Weg 8 Byte ab p+8i (#2131). |
| `--runtime-checks`, Reichweite | 4 | Der Schalter prueft die **Sprachkonstrukte**: die Feldgrenze beim berechneten Indexzugriff (Zeile oben), den Nullzeiger und die Division durch Null. Er prueft NICHT die Grenze eines **Rohzugriffs** ueber `peek8/16/32/64` bzw. `poke8/16/32/64`, und er kann es nicht: eine rohe Adresse traegt keine Grenze mit sich. Gemessen mit 1.2.62E und `--runtime-checks`: `feld[i]` mit `i = 9` auf `int64[4]` bricht mit "index out of bounds" ab (rc 1), `peek64(@feld + 9 * 8)` liefert einen Wert aus dem Speicher dahinter, `poke64(@feld + 9 * 8, 4711)` schreibt still daneben, und erst `peek64(0)` bricht ab ("null pointer") -- die NULLpruefung greift bei `peek` also, die BEREICHSpruefung gibt es dort nicht. Das ist fuer systemnahen Lyx die Regel und nicht die Ausnahme: im Compilerkern selbst stehen **10 795** solche Rohzugriffe (`find src -name '*.lyx'`, 146 Dateien, 152 936 Zeilen -- einer je 14 Zeilen), gegenueber 5 `asm`-Bloecken. Deshalb traegt die Selbstbau-Fixpunktpruefung (gen2 == gen3, `make singularity`) hier so viel Gewicht: sie ist das Mittel, das diese Zugriffsform ueberhaupt erfasst, und zwar vollstaendig und bytegenau. Eine pruefbare Form, die Basis und Laenge zusammen fuehrt, gab es bis 1.3.7B nicht (#2956); seit #3169 ist das fuer Ausschnitte eines Arrays die `Ansicht<T>` (siehe `SliceSuffix`). Fuer rohe Adressen gibt es sie weiterhin nicht. |
| Bereichstyp, Pruefzeitpunkt | 7 | `type X = int64 range LO..HI;` wird geprueft, wo ein Wert den Typ ANNIMMT: Initialisierung, Zuweisung (lokal wie global), Parameter, Rueckgabe, Strukturfeld und Arrayelement (Indexzuweisung, Literal, `push`/`append`; #4122) -- bei Funktionen wie bei Methoden. Steht der Wert zur UEBERSETZUNGSZEIT fest (Literal, `con`, konstanter Ausdruck), meldet der Compiler ihn dort (#1082); sonst prueft der erzeugte Code zur Laufzeit und bricht mit `panic` ab (#1097). Die Laufzeitpruefung haengt NICHT an `--runtime-checks`: der Bereich ist der einzige Inhalt dieses Typs. Grenzen sind einschliesslich, der Vergleich vorzeichenbehaftet. Nicht erfasst: ein Wert, der ueber einen `as`-Cast oder einen Zeiger am Typ vorbei geschrieben wird. Ein Alias `type Q = R;` auf einen Bereichstyp ist derselbe Bereichstyp. |
| Zeiger ^T (#2813, #2837) | 7 | `^T` ist ein Maschinenwort mit eigenem statischem Typ; `^void` ist der ungetypte Zeiger. Zuweisbar (Init, Zuweisung, Feld, Argument, `return`, `p^ := v`) sind nur ein Zeiger gleichen Ziels, `^void`, eine Adresse passenden Typs (`@`), `null` und `0`; alles andere braucht `as ^T`, und ein Zeiger geht ohne `as` in kein Ganzzahl- oder `pchar`-Ziel. Ein Cast zwischen `^T` und `f32`/`f64`/`bool` ist ein Fehler. `^T` darf `null` sein (`^T?` gibt es nicht); `p^` auf `null` bricht unter `--runtime-checks` ab. **`@`** nimmt einen Namen (wie bisher: die Adresse des Slots, bei einem Wert-Struct die des Blocks), ein Feld (`@s.f`, `@p^.f`), ein Element eines Array-Namens mit Elementen `int64`, `uint64`, `f64`, `pchar` oder `^T` (`@a[i]`, unter `@bounds_check` geprueft) oder `p^` (`@p^` ist `p`). Kein `^T` sind `@x` auf einen schmalen Skalar (`int8`..`uint32`, `bool`, `f32`; der Slot ist 8 Byte breit, gewollt: `(@x) as ^T`) und `@o` auf eine Klassenvariable (Adresse des Verweises; `o as ^Klasse`). `@ ... as T` braucht Klammern: `(@x) as T`. Die Adresse eines Locals oder eines Arrays gilt nur, solange dieses lebt; ein `push` kann das Array verschieben. `p^` liest und schreibt die Breite von T vorzeichenrichtig, auch `^f32`/`^f64`; `^Km` (utype) liegt als f64, `p^ := v` rechnet um und prueft Grenzen (#4042; nur in der Hauptdatei, im Rumpf einer importierten Unit gemeldet); `^void` ist nicht dereferenzierbar. Auf Struct/Klasse gibt es nur `p^.feld` (keine Kopie des ganzen Structs). **Abgelehnt, Nutzerentscheidung 2026-12-22, und gemeldet:** `p.feld` (der verkuerzte Feldzugriff; es bleibt `p^.feld`), `p[i]` und jede Zeigerarithmetik `p + n`, `p - n`, `<`, ... (Adressrechnung bleibt `(p as int64 + n * 8) as ^T` oder `peek`/`poke`); erlaubt sind nur `==` und `!=`. Auch `p^ += x` gibt es nicht. **`^T[N]`** (Nutzerentscheidung 2026-12-22): Zeiger auf ein Feld fester Laenge, gebildet nur aus `@name` eines Array-Namens (Local, Parameter, Modulvariable) gleicher Elementart und Groesse, `null`, `0` oder einem `^T[N]`/`^void`; er haelt wie `@a` die Adresse des SLOTS, der den Feldverweis traegt. `p^[i]` laedt den Verweis und indiziert wie `a[i]`, mit denselben Grenzregeln (`--runtime-checks`, `@bounds_check`; gegen N aus dem Typ, Meldung `index out of bounds`); `p^` allein (Kopie des Felds) gibt es nicht. Elemente: Ganzzahlen, `bool`, `f32`, `f64`, `pchar`, `^T` (f64 und schmale Ganzzahlen seit #3878; sie liegen und verhalten sich wie im Array selbst: Umrechnung bzw. Kuerzen auf die Breite); Verbunde, mehrdimensionale Felder und `@s.feld` (ein Feld-Array liegt inline im Struct, ohne Verweis) werden gemeldet. Wie bei `@a` gilt die Adresse nur, solange das Array lebt. **`as?` und `is` auf `^T`** (Nutzerentscheidung 2026-12-22): ein Zeiger traegt zur Laufzeit keinen Typ, geprueft wird nur, was das Ziel hergibt. Hinter `^Klasse` (der Zeiger IST der Objektverweis, `o as ^Klasse`) gilt `p is K`/`p is ^K` und `p as? K`/`p as? ^K` wie bei der Klasse (VMT-Pruefung samt Nachfahren; `as?` liefert beim Fehltyp `null`, `is` auf `null` ist falsch). Hinter `^Skalar`, `^^T` und `^T[N]` bleibt nur das gleiche Ziel: `p as? ^T` ist `p`, `p is ^T` ist `p != null`, mit `^void` als Ziel ebenso; ein anderes Ziel (immer "nein"), ein `^void`-Zeiger als Quelle (nichts zu pruefen), ein `^Struct`/`^Alias` (kein Typzeiger im Objekt) und eine Nicht-Klasse als Ziel hinter `^Klasse` werden gemeldet. Der Typ der Quelle muss an der Stelle sichtbar sein wie bei `p^`; sonst meldet der Compiler und verlangt das Binden an eine `^T`-Variable. Sichtbar ist im Rumpf einer Klasse auch `self.f` fuer deren EIGENE `^T`-Felder (auch unter der Methode deklariert); geerbte Felder nur, wenn die Elternklasse in derselben Datei steht (#3878). **Pruefmodi:** `p^` und `@` sind je eine Operation ohne Schleife und unter `@wcet` erlaubt; sie verlangen keine Capability; `@overflow_check` betrifft sie nicht (keine Rechnung auf Zeigern), `@bounds_check` nur `@a[i]`; `@x` auf eine `@redundant`-Variable ist eine WARNUNG (unter `--verify-tmr` ein Fehler: `Adresse-von umgeht die TMR-Mehrheitsentscheidung`), und ein Schreiben ueber den Zeiger trifft nur eine Kopie, die der naechste Mehrheitsentscheid zurueckstellt (gemessen: `p^ := 3` auf `@y` laesst `y` bei 1; tests/zeiger_z6_2813_test.sh). `f()^^` (und `f()^^.feld`) geht auch, wenn `f` mit Ergebnis `^^T` in einer anderen Unit steht (#4046; eine Stufe, nicht `^^^`). **Unit-Grenze:** `.lyu` tragen `^T` in Signaturen (auch `^T[N]`). Die Signaturtabelle fuehrt je `^T`-Parameter und je `^T`-Rueckgabe eine Kennzahl des ZIELS (Typkennung bzw. Namenstext, Feldlaenge, Zeigerstufe; `^void` passt zu jedem Ziel): ein Argument mit anderem Ziel (`^int32` fuer `^int64`, `@b` mit `int64[5]` fuer `^int64[4]`, `@y` auf einen schmalen Skalar) und ein Rueckgabewert anderen Ziels werden gemeldet (`Zeigertyp passt nicht zur importierten Signatur`). Ein Wert, dessen Ziel an der Stelle nicht bestimmbar ist, und die Methoden importierter Klassen bleiben ohne Urteil. Importierte Funktionen und Variablen vor `p^` an eine `^T`-Variable binden (der Parser kennt nur die Deklarationen DIESER Unit; `p^` auf einem importierten Zeiger wird gemeldet). **Modulvariable:** ein Startwert `var p: ^T := e` wird seit #2813 wie bei einem Local geprueft (vorher lief `var p: ^int64 := 5;` still durch; `@g` darf eine weiter unten stehende Variable nennen). `(@f) as ^f32`/`^f16` auf eine f32-/f16-Variable wird abgewiesen, weil sie ihren Wert als f64 haelt (#4032). Das gilt auch fuer `bf16`, Modulvariablen und Parameter. Die Variable haelt dabei die volle f64-Genauigkeit (`var f: f32 := 0.1` ist gleich der f64 0.1); ein schmaler Slot aenderte also Werte und ist eine offene Sprachentscheidung (#4046). |

Behoben seit der letzten Fassung dieses Abschnitts und daher hier entfallen:
Fallrumpf als Block und qualifizierte Enum-Muster (#1024), `fn f<T>(...)`
(#1009), `range(N)` (#1007), `defer` im inneren Block (#1006) samt
Argument-Zeitpunkt (#1030).

Nicht mehr betroffen: die Bindung von Methodenzeigern (`feld := obj.Method`)
war bis PR #1005 abgewiesen, weil die Existenzpruefung fuer Feldnamen nur die
Felder einer Klasse durchsuchte und nicht ihre Methoden. Sie funktioniert
wieder und ist durch `tests/method_ptr_test.sh` abgedeckt.

Ebenfalls nicht mehr betroffen: der Ziffern-Trenner im Float-Literal
(`3.14_159`, `1_000.5`). Bis 1.0.11B kuerzten die Literal-Umwandlungen den Wert
stillschweigend am ersten `_`; seither ueberspringen sie ihn in allen
Ziffernschleifen. Abgedeckt durch `tests/lexer_float_dot_test.lyx`. (#1011)

Ebenfalls nicht mehr betroffen: der inline geschriebene Funktionszeigertyp
(`var f: fn(int64): int64 := g;`) als lokale Variable und als Parameter. Der
Aufrufpfad erkannte einen fn-Zeiger bis 1.0.11B nur am Namen eines Typalias;
inline geschrieben lief der Aufruf ueber den Closure-Pfad und stuerzte ab.
Abgedeckt durch `tests/inline_fnptr_test.sh`. (#1003)

---

## 20.2 Nicht-Eigenschaften der Safety-Mittel

Was ein Werkzeug mit `@dal`, `@flight_crit` und `@redundant` NICHT zusagt,
gehoert aufgeschrieben: Schweigen liest sich an dieser Stelle wie eine Zusage
(#2920).

| Nicht-Eigenschaft | Lage |
|---|---|
| **Partitionierung** | Es gibt keinen Partitionsbegriff, keine MPU-/MMU-Unterstuetzung und keine Zeitpartitionierung. Funktionen verschiedener Kritikalitaet auf demselben Prozessor sind damit **nicht** nachweisbar voneinander entkoppelt; "Freedom from Interference" (DO-178C §2.4) ist mit den Mitteln dieser Werkzeugkette nicht zu zeigen. Ein ARINC-653-artiges Modell existiert nicht, auch nicht teilweise. |
| **WCET in Zyklen** | `@wcet` zaehlt ITERATIONEN (siehe 20.1) und ist **keine Laufzeitschranke**. Eine Zyklenzahl braeuchte ein Mikroarchitekturmodell; jede Zahl in einer Kostentabelle waere erfunden und damit ein Beweisanschein. Eine WCET-Analyse muss extern kommen und `@wcet` als Iterationsschranke, nicht als Zeit, verwenden. Dazu gehoert ein Posten, den `@wcet` nicht sieht: der TMR-Voter kostet rund 64 Byte Code und drei Speicherzugriffe **je Lesezugriff**, inline an jeder Lesestelle. |
| **`.meta_safe` beantwortet SEU-Erkennung, nicht Authentizitaet** | Die Seitenhashes in `.meta_safe` (Datei und Speicher) und der Sweep von `@integrity(mode: scrubbed)` rechnen **CRC32 (IEEE 802.3, `0xEDB88320`)**. Fuer die Erkennung zufaelliger Bitkipper ist das angemessen: alle 1- und 2-Bit-Fehler sowie Bursts bis 32 Bit werden zuverlaessig erkannt, die Nichterkennungswahrscheinlichkeit je verfaelschter Seite liegt bei 2^-32 — eine Zahl fuer die Sicherheitsargumentation, keine Null. Gegen **Manipulation** ist CRC32 wertlos (trivial faelschbar); dafuer braeuchte es SHA-256 (im Baum vorhanden) samt Signatur. Zum Vergleich die uebrigen Verfahren im Sicherheitspfad: LBF-Container und -Volumes CRC32C (Castagnoli), LBF-Quellhash im Genesis-Block SHA-256, Selbstbau-Fixpunkt (gen2 == gen3) SHA-256. |
| **Unabhaengigkeit der Verifikation** | DO-178C fordert ab DAL C punktuell und ab DAL B/A breit Unabhaengigkeit zwischen Erstellung und Verifikation (Tabellen A-3..A-7, Spalte "with independence"). Im heutigen Arbeitsablauf dieses Baums ist sie nicht gegeben. Das ist keine Code-Frage, aber der Punkt, der eine Zertifizierung zuerst stoppt. |

Die Anforderungen, gegen die sich die Safety-Mittel einzeln pruefen lassen,
stehen in `docs/anforderungen-safety.md` (#2921).

## 20.3 Verhalten bei Null-, Grenz- und Randfaellen (#3460)

Die Tabelle gilt für x86-64, arm64 und riscv64 unter Linux. Für die anderen
Ziele legt sie nichts fest. Die Laufzeitprüfungen erzeugt der Compiler auch für lyxos und
wasm32. lyxos und wasm32 sind nicht Teil des Differenztests. wasm32 bricht mit
`unreachable` ab, der Meldungstext erscheint dort nicht. Für xtensa, arm-cm und
die 32-Bit-Linux-Ziele warnt der Compiler, dass er die Prüfungen nicht erzeugt.
Ein nie angelegtes dynamisches Feld ist leer: Ein Indexzugriff darauf meldet
`index out of bounds`, nicht `null pointer`.

„definiert" bedeutet: Jedes der drei Ziele zeigt dieses Verhalten, mit `-O0`
und mit `-O2`. „undefiniert" bedeutet: Ein Programm darf sich nicht darauf
verlassen. „Ist" nennt Abweichungen; das Issue dazu steht dabei.

Die Meldungen der Laufzeitprüfungen gehen nach stderr.

| Fall | Verhalten | x86-64 | arm64 | riscv64 |
|---|---|---|---|---|
| Feld lesen oder schreiben über `null`, ohne Schalter | definiert: SIGSEGV, rc 139 | ja | ja | ja |
| Methode auf `null`, die `self` liest oder `virtual` ist, ohne Schalter | definiert: SIGSEGV, rc 139 | ja | ja | ja |
| Nichtvirtuelle Methode auf `null`, die `self` nicht anfasst | undefiniert (läuft heute auf allen drei Zielen) | - | - | - |
| `pchar`-Index über `null`, ohne Schalter | definiert: SIGSEGV, rc 139 | ja | ja | ja |
| `x!` mit `x` gleich `null` (#2830) | definiert: `null assertion failed`, rc 1 | ja | ja | ja |
| Null-Dereferenzierung (Feld, Methode mit `self`, Index) mit `--runtime-checks` | definiert: `null pointer`, rc 1 | ja | ja | ja |
| `peek*`/`poke*` auf Adresse 0 mit `--runtime-checks` | definiert: `null pointer`, rc 1 | ja | ja | ja |
| Index außerhalb des Feldes mit `--runtime-checks` oder `@bounds_check(true)` | definiert: `index out of bounds`, rc 1 | ja | ja | ja |
| Index außerhalb des Feldes ohne Prüfung | undefiniert | - | - | - |
| Ganzzahlige Division oder Modulo durch 0, ohne `--runtime-checks` | definiert: SIGFPE, rc 136 | ja | ja | ja |
| `MIN / -1` und `MIN % -1` (64 Bit), ohne `--runtime-checks` | definiert: SIGFPE, rc 136 | ja | ja | ja |
| Division oder Modulo durch 0 mit `--runtime-checks` | definiert: `division by zero`, rc 1 | ja | ja | ja |
| `MIN / -1` mit `--runtime-checks` | definiert: `lyxc: division overflow`, rc 1 | ja | ja | ja |
| Division durch 0 und `MIN / -1` in einem Konstantenwert (`con`) | definiert: Übersetzungsfehler | ja | ja | ja |
| `@overflow_check(true)`: Reichweite (#4088) | definiert: Abbruch bei `+`, `-`, `*`, unaerem Minus und bei einer impliziten Verengung, vor der #3405 warnt, sowie bei `>>` in ein schmales Ziel (#4123), wenn der Wert nicht passt; das gilt auch fuer Argumente an schmale Parameter im Rumpf importierter Units; `as` schneidet ohne Pruefung ab | ja | ja | ja |
| Überlauf von `+`, `-`, `*` ohne `@overflow_check` | definiert: Zweierkomplement-Umlauf | ja | ja | ja |
| Schiebeweite < 0 oder >= 64 | definiert: Weite modulo 64 | ja | ja | ja |
| Variable ohne Startwert (lokal, global, Objektfeld) | definiert: 0, `false`, `null`; lokal: `struct` und methodenlose Klasse belegen ein genulltes Objekt (#3880) | ja | ja | ja |
| Auswertungsreihenfolge: Operanden, Aufrufargumente (`self` zuerst) | definiert: links nach rechts | ja | ja | ja |
| Auswertungsreihenfolge bei `a[i] := v` | definiert: erst `v`, dann `i` | ja | ja | ja |
| Rohzugriff `peek*`/`poke*` | undefiniert bei ungültiger Adresse; ohne Prüfung. Prüfbare Form: #3169 | - | - | - |

Regeln für den Optimierer:

- Er entfernt keinen Zugriff, der abbrechen würde, auch wenn niemand das
  Ergebnis liest (#3461).
- Er entfernt und faltet keine Division, die abbrechen würde.

Regeln für `T` und `T?` (#2830):

- `T?` ist an Referenztypen zulässig (Klasse, `pchar`, Array, Alias eines
  Funktionstyps). An `bool`, Ganzzahl, Gleitkomma, `char`, Enum und
  Wert-Struct ist es ein Übersetzungsfehler: dort gibt es kein `null`. In
  `fn(): R?` gehört das `?` zu `R`; ein nullbarer Funktionswert braucht den
  Alias (`type Cb = fn(): R; var f: Cb?`).
- `null` und ein `T?`-Wert in einen Typ `T` sind Übersetzungsfehler
  (Deklaration, Zuweisung, Rückgabe, Argument, Vorgabewert).
  `e as T` ist der ausdrückliche Weg ohne Prüfung.
- Feldzugriff, Index und Methodenaufruf auf `T?` sind Übersetzungsfehler.
  Erlaubt sind `?.` (nur Felder), `??`, `x!` und die Verengung.
- `a?.f` auf ein Referenz-Feld hat den Typ `FeldTyp?`, `a?[i]` auf
  Referenz-Elemente ebenso.
- `x!` behauptet, dass `x` nicht `null` ist. Ist er `null`, bricht das
  Programm mit `null assertion failed` und rc 1 ab (x86-64, arm64, riscv64,
  lyxos), unabhängig von `--runtime-checks`; auf wasm32 ist es `unreachable`
  (die Laufzeit wirft, keine Meldung, wie bei `panic`). Für `@wcet` zählt `x!` wie jeder
  Ausdruck ohne Schleife.
- Verengung gilt für eine Variable, einen Parameter oder einen Feldpfad
  (`a.b`): im then-Zweig von `x != null`, rechts von `&&`, im Rumpf von
  `while x != null`, und nach `if x == null { return }` (ebenso `throw`,
  `break`, `continue`, `panic`, `exit`). `||` wirkt entsprechend für die
  falsche Seite. `match` verengt nicht.
- Eine Zuweisung eines möglicherweise `null`en Werts hebt die Verengung auf,
  in einer Schleife ab deren Kopf. Ein nachweislich vorhandener Wert verengt.

# 21. Grammar Completeness Checklist

```text
All referenced lexical nonterminals are defined.

All referenced declaration nonterminals are defined.

All referenced type nonterminals are defined.

All referenced statement nonterminals are defined.

All referenced expression nonterminals are defined.

All referenced constant-expression nonterminals are defined.

All referenced attribute and directive nonterminals are defined.

The grammar contains no direct left recursion.

ModulQualifier (#2833) is not left recursive and does not overlap with enum
member access, which stays Enum.Variant.

DefaultMethod (#2834) differs from MethodSignature only by its Block and adds
no recursion.

The expression grammar is precedence ordered.

The constant-expression grammar mirrors runtime expression precedence.

The nullable type suffix is limited to one "?".

The postfix non-null assertion "!" (#2830) follows an expression, the prefix
"!" precedes one; "!=" is matched first. ConstExpr has no postfix "!".

The lexer disambiguates ".", "..", "...", "?", "??", "?.", "?[", "|", "|>", "|~",
"*", "**", "*|", "+", "+|", "-", "-|", "<<", "<<<", ">>", and ">>>".

The IfStmt grammar requires a Block for the then-branch, avoiding the classic dangling-else ambiguity.

Param supports an optional default value "= Expr" (WP-MEM-05).

ArgList entries may be positional Expr or named Ident ":" Expr (WP-MEM-05).

NamedArg disambiguation: Ident ":" is a NamedArg only when the next token is ":" (not ":=").

Chained PostfixSuffix enables struct-array element field access: arr[i].field (WP-POKE-09).

The relational level carries "between … and …" and "overlaps" (#2810, #2812);
both are mapped onto existing nodes by the parser, so no backend defines them
twice.

The shift level carries the rotations "<<<" and ">>>" (#2820), the additive and
multiplicative levels the saturating "+|", "-|" and "*|" (#2817).

"**" (#2822) forms its own right-associative level between multiplication and
the unary operators; the exponent is always an integer.

PostfixSuffix carries the safe index "?[" Expr "]" (#2821), which yields null
outside the bounds.

ForStmt carries a direction ("to" | "downto") and an optional "step" with a
CONSTANT stride, in both the ":=" form and the "in" form (#2832).

The collection forms `for x in S`, `for k, v in m` and the statement
`delete m[k]` are rewritten by the parser into existing nodes (#3172, #2831).
PrimaryType includes SetType (#2825); it introduces no recursion beyond Type.
```

End of canonical grammar.

---

# 22. LCBS Capability Grammar (WP-L1 … WP-T15)

> Vollständige Dokumentation: [capabilities.md](capabilities.md)

```ebnf
(* Capability annotation for functions, modules and classes *)
CapabilityAttr    = "@capabilities" "(" ( "[" CapabilityList "]" | "dynamic" ) ")" ;

(* #3667: Verbote gelten programmweit; alle Dateien und Units zusammen.
   Keine Argumente, kein "@fastpath", leere Liste und unbekannter Name: CDC005. *)
ForbidAttr        = "@forbid" "(" "[" CapabilityList "]" ")" ;

UsesCallerCap     = "@uses_caller_cap" "(" "[" CapabilityList "]" ")" ;

(* Je Deklaration hoechstens eine CapabilityAttr, eine UsesCallerCap und ein
   "@cap"; eine zweite Angabe ist der Fehler CDC005. *)

CapabilityList    = CapabilityDecl { "," CapabilityDecl } ;

CapabilityDecl    = CapabilityPath
                    [ "(" CapabilityArgList ")" ]
                    [ "@fastpath" ] ;

CapabilityPath    = CapSegment { "." CapSegment } ;

(* Gruppen: die Pfade "network" und "fs.mutate" stehen fuer feste Listen von
   Rechten (docs/capabilities.md). Sie nehmen weder CapabilityArgList noch
   "@fastpath" (CDC005). *)

(* Ein Segment ist ein NAME, keine Ausdrucksform: auch reservierte Woerter
   sind zulaessig. `process.signal` ist der gaengige Fall — `signal` ist ein
   Schluesselwort und war bis 1.0.17F nicht schreibbar, obwohl die Capability
   in der Registry steht (#1198, #1347). Der Parser prueft die Schreibweise
   des Tokens, nicht seine Art. *)
CapSegment        = Ident | Keyword ;

(* #1653: `Keyword` wurde hier seit jeher benutzt, aber nirgends definiert —
   damit liess sich nicht nachschlagen, welche Namen als Bezeichner
   ausscheiden; man erfuhr es erst beim Uebersetzen. Die folgende Liste ist
   aus der Tabelle des Lexers (`_lexLookupKw`) gewonnen und Wort fuer Wort
   nachgemessen: jedes davon wurde als Parametername abgewiesen. *)
Keyword           = "abstract" | "and" | "array" | "as" | "assert" | "break"
                  | "case" | "catch" | "class" | "co" | "con" | "continue"
                  | "default" | "dim" | "dispose" | "do" | "downto" | "else"
                  | "enum" | "extends" | "extern" | "false" | "finally" | "fn"
                  | "for" | "if" | "implements" | "import" | "in" | "interface"
                  | "is" | "let" | "match" | "new" | "not"
                  | "null" | "or" | "override" | "panic" | "parallel" | "pool"
                  | "private" | "protected" | "pub" | "public" | "repeat" | "return"
                  | "signal" | "static" | "struct" | "super" | "switch" | "throw"
                  | "to" | "true" | "try" | "type" | "unit" | "until"
                  | "utype" | "var" | "virtual" | "while" ;

(* WEICHE Schluesselwoerter stehen vollstaendig und mit ihrer Bedingung in
   Abschnitt 2.2 — eine Liste, nicht zwei. Hier stand bis 1.2.62D eine zweite
   mit zwanzig Woertern und der Begruendung "der Lexer kennt sie"; von den
   zwanzig stand genau eines in der Lexertabelle und zehn kommen im Quellbaum
   gar nicht vor (#2951). *)

CapabilityArgList = CapabilityArg { "," CapabilityArg } ;

CapabilityArg     = Ident ":" CapabilityArgValue ;

CapabilityArgValue = StringLiteral
                   | IntLiteral
                   | Ident
                   | NetworkTarget
                   | "dynamic" ;

(* Network address with optional CIDR and port *)
NetworkTarget     = StringLiteral ":" PortSpec ;

PortSpec          = "*"
                  | IntLiteral
                  | IntLiteral "-" IntLiteral ;
```

(* Gueltige Argumentnamen je Capability: `path` fuer `fs.*` und
   `process.exec`; `host` und `port` fuer `network.*`; `pin` fuer
   `hardware.gpio` (seit #4116 immer abgewiesen); `bus` fuer `hardware.i2c` und `hardware.spi`; `cs` fuer
   `hardware.spi`; `vendor` und `product` fuer `hardware.usb`. Alle uebrigen
   Capabilities nehmen keine Argumente. Ein anderer Name wird abgewiesen.

   Ob der WERT durchgesetzt wird, haengt an Name und Ziel — siehe 20.1.

   `hardware.block` (#1755) nimmt keine Argumente und meint den Rohzugriff auf
   Blockgeraete; im LBF-Ziel setzt es 0x40. `hardware.i2c`, `hardware.usb`,
   `hardware.gpio` und `hardware.spi` teilen sich 0x100 fuer den direkten
   Geraetezugriff (#1759) — ein gemeinsames Bit, weil der Kernel dafuer genau
   eine Klasse kennt. Welche Capability welches Bit setzt und welche im
   LBF-Ziel wirkungslos bleibt, steht in capabilities.md; der Compiler warnt
   beim Uebersetzen auf die wirkungslosen. *)

## 22.1 ImportItem with grant/restrict (amended from Section 3)

`grant` and `restrict` are soft keywords (tokenised as identifiers, interpreted contextually).

```text
Effective capabilities rule:
  Without grant:  C(M) = C(M_declared) ∩ C(parent)
  With grant:     C(M) = grant_set ∩ C(parent)
  With restrict:  C(M) = C(M_declared) ∩ C(parent) ∩ restrict_set
  Invariant:      C(M) ⊆ C(parent)
```

## 22.1b ExternFnDecl mit @cap (WP-L5)

`ExternFnDecl` ist in **Abschnitt 6** definiert und traegt dort beide
Attributkoepfe: `@cap("pfad")` fuer eine einzelne Capability und
`CapabilityAttr` (`@capabilities([...])`) fuer eine Liste. Hier stand bis
1.2.61F eine zweite Fassung, die nur `@cap` kannte -- zwei Definitionen
derselben Regel, die sich im erlaubten Kopf unterschieden (#2934). Die
Grammatik steht also nur an einer Stelle; dieser Abschnitt beschreibt allein
die Bedeutung:

`@cap(p)` verlangt vom Aufrufer die Capability `p`; ohne Attributkopf erbt die
externe Funktion die Capabilities ihres Moduls.

## 22.1c UsesCallerCap (WP-L7)

`UsesCallerCap` ist oben in diesem Abschnitt definiert (bei `CapabilityAttr`);
bis 1.2.61F stand die Regel hier wortgleich ein zweites Mal (#2934). Sie steht
vor einer Funktionsdeklaration (verkettet über `next`-Zeiger im AST).

Der Compiler prüft an jedem Aufruf-Site, ob `C(Aufrufer) ⊇ uses_caller_cap_set`.

## 22.1d Implizite Capabilities

Folgende Capabilities sind immer aktiv und erscheinen im Audit-Output:

```text
system.exit         → exit_group (ID 0)
system.memory.heap  → brk, mmap(MAP_ANON), munmap (ID 1)
system.memory.stack → mmap(MAP_STACK) (ID 2)
```

## 22.1e CLI-Flags (WP-T13/T14/T15)

| Flag | Beschreibung |
|------|-------------|
| *(kein Flag)* | Audit-Report immer auf stderr; seccomp+Landlock wenn @capabilities vorhanden |
| `--migrate-capabilities` | Analysiert Programm; gibt @capabilities-Manifest auf stdout aus |
| `--capabilities=compat` | Kein seccomp/Landlock trotz @capabilities (für Migration) |
| `--self-test` | Führt LCBS-Integrationstest aus |

## 22.2 AST Node Mapping

| Syntax | AST Node | Fields |
|--------|----------|--------|
| `@capabilities([...])` | `NK_CAPABILITY_ATTR` | c0=first NK_CAPABILITY_DECL; iVal=0 |
| `@capabilities(dynamic)` | `NK_CAPABILITY_ATTR` | c0=-1; iVal=1 |
| `fs.read(path: "/etc")` | `NK_CAPABILITY_DECL` | sOff/sLen=path; c0=first NK_CAPABILITY_ARG; iVal: bit0=@fastpath |
| `path: "/etc"` | `NK_CAPABILITY_ARG` | sOff/sLen=key; c0=value node |
| `"192.168.1.0/24":5000` | `NK_NETWORK_TARGET` | sOff/sLen=addr; iVal=port (0=wildcard) |
| `grant [...]` on import | `NK_GRANT_CLAUSE` | c0=first NK_CAPABILITY_DECL |
| `restrict [...]` on import | `NK_RESTRICT_CLAUSE` | c0=first NK_CAPABILITY_DECL |
| `@uses_caller_cap([...])` | `NK_USES_CALLER_CAP` | c0=first NK_CAPABILITY_DECL |
| `NK_IMPORT` with grant | `NK_IMPORT` | sOff/sLen=path; c1=NK_GRANT_CLAUSE; c2=NK_RESTRICT_CLAUSE |
| `@cap(path) extern fn` | `NK_FUNC_DECL` (extern) | c2=NK_CAPABILITY_ATTR; c3=link-target |

