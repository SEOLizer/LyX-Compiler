#!/bin/bash
# #2791 — das StableHLO-Ziel: MLIR-Text fuer Graph-Beschleuniger.
#
# WAS HIER GEMESSEN WIRD, und warum gerade das.
#
# Dieses Ziel hat KEIN Erzeugnis, das sich ausfuehren laesst: es gibt kein
# TPU-Geraet und kein CPU-PJRT-Plugin in diesem Baum. Die eiserne Regel "nur
# Wirkung zaehlt" laesst sich hier also nicht am Geraet einloesen. Statt
# deshalb einen Invariantentest zu schreiben ("Datei entsteht", "Text enthaelt
# dot_general") — genau die Form, die in #1827/#1829 echte Defekte jahrelang
# verdeckt hat — wird gemessen:
#
#  1. Die FORMRECHNUNG, gegen eine ZWEITE, unabhaengige Umsetzung derselben
#     Spezifikation in Python (tests/lib/mlir_pruefen.py). Das Script liest
#     die Typen aus dem Text, rechnet jede Ergebnisform selbst nach und
#     vergleicht. Dass dieser Pruefer Zaehne hat, steht nicht als Behauptung
#     hier, sondern wird unten GEMESSEN: Abschnitt 3 verfaelscht erzeugte
#     Dateien und verlangt, dass er sie ablehnt.
#  2. Die SSA-Eigenschaft: jeder Name genau einmal definiert, jede Benutzung
#     nach der Definition. Die Rumpfregion von stablehlo.reduce ist nicht
#     IsolatedFromAbove — zwei Reduktionen mit demselben %ra waeren ein Text,
#     der gueltig aussieht und von keinem Leser angenommen wird.
#  3. Das LAUTE Scheitern jedes Falls, den dieses Ziel nicht traegt, samt der
#     Gegenprobe, dass dabei KEINE Datei entsteht: eine halb erzeugte .mlir
#     saehe wie ein Erzeugnis aus.
#  4. Dass ein Tensortyp auf einem CPU-Ziel abgewiesen wird und die Meldung
#     das ZIEL nennt, nicht den Typnamen.
#  5. Die SYNTAXABNAHME gegen einen echten MLIR/StableHLO-Leser (Abschnitt 1b,
#     #2808). Bis 1.3.2F stand hier, `stablehlo-opt --verify` gebe es nicht --
#     gemessen am 2026-12-14 stimmt das fuer das Kommandozeilenwerkzeug, nicht
#     fuer den Leser: das Binaerpaket `jaxlib` bringt den StableHLO-Dialekt als
#     `_stablehlo.so` mit, ohne Bazel- oder LLVM-Bau. Seitdem wird der Text
#     geparst UND verifiziert.
#
# NICHT gemessen und in #2791 als offen benannt: dass libtpu den Text annimmt.
# Ein Leser, der den Text annimmt, sagt nichts darueber, ob ein Geraet daraus
# dasselbe rechnet.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

if [ ! -x "$LYXC" ]; then
  echo "SKIP: kein lyxc gebaut."
  exit 0
fi
PRUEF="$ROOT/tests/lib/mlir_pruefen.py"
if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: kein python3 — ohne den unabhaengigen Pruefer belegt der Text nichts."
  exit 0
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS: $1"; P=$((P+1)); }
bad() { echo "FAIL: $1${2:+ — $2}"; F=$((F+1)); }

uebersetzen() {  # <quelle> <ausgabe>; Ausgabe von lyxc in $AUS, rc in $RC
  AUS=$("$LYXC" --std-path="$ROOT" --target=stablehlo "$1" -o "$2" 2>&1)
  RC=$?
}

# ---------------------------------------------------------------------------
# 1. Gueltige Graphen: erzeugen, unabhaengig nachrechnen lassen.
# ---------------------------------------------------------------------------
cat > "$TMP/g1.lyx" <<'EOF'
pub fn main(x: Tensor[8,128,f32], w: Tensor[128,64,f32], b: Tensor[64,f32]): Tensor[8,64,f32] {
  var h: Tensor[8,64,f32] := Dot(x, w);
  var hb := h + Broadcast(b, [8,64]);
  return Maximum(hb, 0.0);
}
EOF
cat > "$TMP/g2.lyx" <<'EOF'
pub fn main(x: Tensor[4,6,bf16]): Tensor[6,f32] {
  var t := Transpose(x, [1,0]);
  var f := ConvertF32(t);
  var e := Exponential(f);
  var s := ReduceSum(e, 1);
  var r := Reshape(s, [6]);
  return r * 2.0;
}
EOF
cat > "$TMP/g3.lyx" <<'EOF'
pub fn main(x: Tensor[4,6,f32]): Tensor[4,f32] {
  var a := ReduceSum(x, 1);
  var b := ReduceMax(x, 1);
  return a + b;
}
EOF
cat > "$TMP/g4.lyx" <<'EOF'
pub fn main(a: Tensor[2,3,i32], b: Tensor[2,3,i32]): Tensor[2,3,f32] {
  var d := a - b;
  var n := Negate(d);
  var m := Abs(n) * 3;
  return ConvertF32(m);
}
EOF
cat > "$TMP/g5.lyx" <<'EOF'
pub fn main(q: Tensor[2,16,bf16], k: Tensor[16,2,bf16]): Tensor[2,2,bf16] {
  var s := Dot(q, k);
  var t := Tanh(s);
  var l := Logistic(t);
  var w := Minimum(l, 1.0);
  var r := Sqrt(Rsqrt(w)) / 2.0;
  return r;
}
EOF
cat > "$TMP/g6.lyx" <<'EOF'
pub fn main(x: Tensor[3,3,f32]): Tensor[3,3,f32] {
  var a := Maximum(x, -1.0);
  var b := 2.0 * a;
  var c := -b;
  return c / 4.0;
}
EOF
for g in g1 g2 g3 g4 g5 g6; do
  uebersetzen "$TMP/$g.lyx" "$TMP/$g.mlir"
  if [ "$RC" != "0" ]; then
    bad "#2791 $g uebersetzt" "rc=$RC: $AUS"
    continue
  fi
  if [ ! -s "$TMP/$g.mlir" ]; then
    bad "#2791 $g erzeugt Text" "Datei fehlt oder leer"
    continue
  fi
  PA=$(python3 -I "$PRUEF" "$TMP/$g.mlir" 2>&1)
  if [ $? -eq 0 ]; then
    ok "#2791 $g: Formrechnung und SSA von der zweiten Umsetzung bestaetigt"
  else
    bad "#2791 $g: unabhaengige Nachrechnung" "$PA"
  fi
done

# Das negierte Literal kommt mit seinem Vorzeichen im Erzeugnis an, und `-x`
# auf einem Tensor wird stablehlo.negate. Ohne den ersten Fall waere
# `Maximum(x, -1.0)` nicht schreibbar (im AST ist das kein Literal, sondern
# ein NK_UNOP darueber), ohne den zweiten waere `-b` eine Meldung.
if grep -q "dense<-1.0>" "$TMP/g6.mlir" && grep -q "stablehlo.negate" "$TMP/g6.mlir"; then
  ok "#2791 negiertes Literal und unaeres Minus auf einem Tensor"
else
  bad "#2791 negiertes Literal / unaeres Minus" "$(grep -E 'dense<|negate' "$TMP/g6.mlir" | tr '\n' ' ')"
fi

# Der Text traegt KEIN Versionsbanner. Eine Copyright-Zeile im Erzeugnis
# hat im Bestand bei jedem Bump Snapshot-Erwartungen verrotten lassen.
if grep -qiE "copyright|lyxc [0-9]" "$TMP/g1.mlir"; then
  bad "#2791 Erzeugnis ohne Versionsbanner" "$(grep -iE 'copyright|lyxc [0-9]' "$TMP/g1.mlir" | head -1)"
else
  ok "#2791 Erzeugnis traegt kein Versions- oder Copyright-Banner"
fi

# Reproduzierbar: zweimal uebersetzen gibt denselben Text. Ohne das waere
# jeder Vergleich zwischen zwei Staenden wertlos.
uebersetzen "$TMP/g1.lyx" "$TMP/g1b.mlir"
if cmp -s "$TMP/g1.mlir" "$TMP/g1b.mlir"; then
  ok "#2791 zwei Laeufe erzeugen bytegleichen Text"
else
  bad "#2791 Reproduzierbarkeit" "zwei Laeufe unterscheiden sich"
fi

# Die bf16-Kette traegt bf16 bis zum Ende: ein stiller Ersatz durch f32 waere
# eine Falschaussage ueber die Rechnung (und am Geraet der Unterschied
# zwischen MXU-Pfad und Umweg).
if grep -q "tensor<2x2xbf16>" "$TMP/g5.mlir" && ! grep -q "f32" "$TMP/g5.mlir"; then
  ok "#2791 bf16 bleibt bf16, ohne stillen Ersatz durch f32"
else
  bad "#2791 bf16-Kette" "f32 im Erzeugnis einer reinen bf16-Rechnung"
fi

# Jede Reduktion bringt eigene Regionsnamen mit.
if [ "$(grep -c '\^bb0' "$TMP/g3.mlir")" = "2" ] \
   && [ "$(grep -oE '%ra[0-9]+' "$TMP/g3.mlir" | sort -u | wc -l)" = "2" ]; then
  ok "#2791 zwei Reduktionen, zwei getrennte Regionsnamen"
else
  bad "#2791 Regionsnamen" "zwei Reduktionen teilen einen Namen"
fi

# ---------------------------------------------------------------------------
# 1b. EXTERNE SYNTAXABNAHME (#2808): derselbe Text, einem ECHTEN
#     MLIR/StableHLO-Leser vorgelegt.
#
#     Abschnitt 1 rechnet die Formen nach, Abschnitt 3 misst die Zaehne dieses
#     Nachrechners. Keiner von beiden beantwortet die Frage, ob ein Parser den
#     Text annimmt: Attributschreibweisen (`array<i64: ...>`,
#     `#stablehlo<precision DEFAULT>`, `dense<...>`), die generische
#     Operationsform und die `func.func`-Huelle stammen aus der Spezifikation.
#     Ein falsch geschriebenes Attribut waere hier oben gruen und erst beim
#     ersten echten Leser auffaellig.
#
#     Der Leser kommt aus dem Binaerpaket `jaxlib` (requirements-ci.txt), nicht
#     aus einem Quellbau. Fehlt er, meldet dieser Abschnitt SKIP MIT GRUND und
#     zaehlt NICHT als PASS -- ein uebersprungener Abschnitt, der als Gruen
#     durchgeht, ist schlimmer als keiner.
# ---------------------------------------------------------------------------
ABN="$ROOT/tests/lib/stablehlo_abnahme.py"
if [ ! -f "$ABN" ]; then
  bad "#2808 externe Syntaxabnahme" "tests/lib/stablehlo_abnahme.py fehlt"
else
  ABN_AUS=$(python3 "$ABN" "$TMP/g1.mlir" "$TMP/g2.mlir" "$TMP/g3.mlir" \
                          "$TMP/g4.mlir" "$TMP/g5.mlir" "$TMP/g6.mlir" 2>&1)
  ABN_RC=$?
  case "$ABN_RC" in
    0)
      # Die Selbstpruefung des Scripts ist Teil der Messung: sie verlangt, dass
      # fuenf verfaelschte Module abgewiesen werden. Ihre Zeilen stehen mit im
      # Protokoll, damit sichtbar bleibt, WORAN gemessen wurde.
      printf '%s\n' "$ABN_AUS" | sed 's/^/    /'
      ok "#2808 echter StableHLO-Leser nimmt alle sechs Module an und verifiziert sie"
      ;;
    2)
      printf '%s\n' "$ABN_AUS" | sed 's/^/    /'
      echo "SKIP: #2808 externe Syntaxabnahme uebersprungen (siehe Grund oben)."
      ;;
    *)
      printf '%s\n' "$ABN_AUS" | sed 's/^/    /'
      bad "#2808 externe Syntaxabnahme" "rc=$ABN_RC"
      ;;
  esac
fi

# ---------------------------------------------------------------------------
# 1c. WERTE (#2805, #2806): auf der XLA-CPU aus jaxlib ausfuehren und gegen
#     numpy halten. SKIP zaehlt nicht als PASS.
# ---------------------------------------------------------------------------
W_AUS=$(python3 "$ROOT/tests/lib/stablehlo_werte.py" "$LYXC" "$ROOT" "$TMP" 2>&1); W_RC=$?
printf '%s\n' "$W_AUS" | grep -E '^(PASS|FAIL|SKIP)' | sed 's/^/    /'
case "$W_RC" in
  0) ok "#2805/#2806 alle Graphen rechnen auf XLA-CPU die numpy-Werte" ;;
  2) echo "SKIP: Wertnachweis uebersprungen (siehe Grund oben)." ;;
  *) bad "#2805/#2806 Wertnachweis" "rc=$W_RC: $(printf '%s' "$W_AUS" | grep -A3 '^FAIL' | head -20)" ;;
esac

# ---------------------------------------------------------------------------
# 2. Luecken sind LAUT, und ohne Datei.
# ---------------------------------------------------------------------------
fehlerfall() {  # <name> <erwarteter Textteil> <quelltext...>
  local name="$1"; local muster="$2"; shift 2
  printf '%s\n' "$@" > "$TMP/f.lyx"
  rm -f "$TMP/f.mlir"
  uebersetzen "$TMP/f.lyx" "$TMP/f.mlir"
  if [ "$RC" = "0" ]; then
    bad "#2791 $name" "uebersetzte stillschweigend"
    return
  fi
  if ! printf '%s' "$AUS" | grep -q "$muster"; then
    bad "#2791 $name" "Meldung nennt '$muster' nicht: $AUS"
    return
  fi
  if [ -e "$TMP/f.mlir" ]; then
    bad "#2791 $name" "trotz Fehler eine .mlir hinterlassen"
    return
  fi
  ok "#2791 $name meldet laut und hinterlaesst keine Datei"
}

fehlerfall "Formen passen nicht" "Formen eines elementweisen Operators" \
  'pub fn main(a: Tensor[4,4,f32], b: Tensor[4,5,f32]): Tensor[4,4,f32] { return a + b; }'
fehlerfall "unbekannter Name" "unbekannter Name" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a + c; }'
fehlerfall "unbekannter Aufruf" "unbekannter Tensoraufruf" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return Softmax(a); }'
fehlerfall "Schleife" "nicht enthalten" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] {' \
  '  var b := a;' \
  '  while (1 == 1) { }' \
  '  return b;' \
  '}'
fehlerfall "Dimension 0" "Dimension" \
  'pub fn main(a: Tensor[0,4,f32]): Tensor[0,4,f32] { return a; }'
fehlerfall "Elementtyp i64" "Elementtyp" \
  'pub fn main(a: Tensor[4,4,i64]): Tensor[4,4,i64] { return a; }'
# #2806: je neuer Operation der Fall, der sonst ungueltigen oder anderen Text
# ergaebe. M = Signatur mit zwei 2x3-Tensoren, B = mit i1-Maske.
M='pub fn main(a: Tensor[2,3,f32], b: Tensor[2,3,f32]): Tensor[2,3,f32] {'
fehlerfall "Rechnen auf i1" "keine Rechnung" "$M return (a > b) + (a < b); }"
fehlerfall "And auf f32" "nur auf i1" "$M return And(a, b); }"
fehlerfall "Select ohne i1" "kein i1-Tensor" "$M return Select(a, a, b); }"
fehlerfall "Literal neben i1" "neben einem i1" "$M return And(a > b, 1); }"
fehlerfall "Literal ausserhalb u8" "ausserhalb des Elementtyps" \
  'pub fn main(a: Tensor[2,u8]): Tensor[2,u8] { return a * 300; }'
fehlerfall "negatives Literal in u32" "ausserhalb des Elementtyps" \
  'pub fn main(a: Tensor[2,u32]): Tensor[2,u32] { return a + -1; }'
fehlerfall "Abs auf u8" "vorzeichenlos" 'pub fn main(a: Tensor[2,u8]): Tensor[2,u8] { return Abs(a); }'
fehlerfall "Slice ueber den Rand" "Slice:" "$M return Slice(a, [0,0], [2,4]); }"
fehlerfall "Concat ausserhalb der Achse" "Formen gleich" \
  'pub fn main(a: Tensor[2,3,f32], b: Tensor[3,3,f32]): Tensor[5,3,f32] { return Concat(a, b, 1); }'
fehlerfall "Pad: Fuellwert kein Literal" "Fuellwert" "$M return Pad(a, b, [0,0], [0,0]); }"
fehlerfall "Iota: Achse" "Iota:" "$M return ConvertF32(Iota([2,3], 2)); }"
fehlerfall "DynamicUpdateSlice ragt ueber" "ragt ueber" "$M return DynamicUpdateSlice(a, b, [1,0]); }"
fehlerfall "Stapel-Dot: Stapelachse" "Stapelachsen" \
  'pub fn main(a: Tensor[2,3,4,f32], b: Tensor[3,4,5,f32]): Tensor[2,3,5,f32] { return Dot(a, b); }'
fehlerfall "Conv: Kanaele" "Kanaele" \
  'pub fn main(a: Tensor[1,3,4,f32], k: Tensor[2,2,2,f32]): Tensor[1,2,3,f32] { return Conv(a, k); }'
fehlerfall "Conv: Kern zu gross" "groesser als die Eingabe" \
  'pub fn main(a: Tensor[1,1,2,f32], k: Tensor[1,1,3,f32]): Tensor[1,1,1,f32] { return Conv(a, k); }'
fehlerfall "Reduce: Achse doppelt" "doppelt" "$M return ReduceSum(a, [0,0]); }"
fehlerfall "ArgMax: Achse" "ArgMax:" "$M return ConvertF32(ArgMax(a, 2)); }"
fehlerfall "Funktion heisst nicht main" "muss .main. heissen" \
  'pub fn helfer(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "nie gerufene Funktion" "nie gerufen" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }' \
  'pub fn zwei(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "direkte Rekursion" "Rekursion" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return f(a); }' \
  'pub fn f(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return f(a); }'
fehlerfall "wechselseitige Rekursion" "Rekursion" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return f(a); }' \
  'pub fn f(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return g(a); }' \
  'pub fn g(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return f(a); }'
fehlerfall "Argumentform am Aufruf" "Argumentform" \
  'pub fn main(a: Tensor[4,5,f32]): Tensor[4,4,f32] { return f(a); }' \
  'pub fn f(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "Argumentzahl am Aufruf" "Argumentzahl" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return f(a, a); }' \
  'pub fn f(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "Funktionsname doppelt" "Funktionsname doppelt" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }' \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "Funktion verdeckt Aufruf" "ist ein Tensoraufruf" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return Abs(a); }' \
  'pub fn Abs(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "keine Permutation" "keine Permutation" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { var b := Transpose(a, [0,0]); return b; }'
fehlerfall "Reshape aendert Elementzahl" "Elementzahl" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[8,4,f32] { return Reshape(a, [8,4]); }'
fehlerfall "exp auf i32" "nur auf bf16" \
  'pub fn main(a: Tensor[4,4,i32]): Tensor[4,4,i32] { return Exponential(a); }'
fehlerfall "angeschriebener Typ falsch" "angeschriebener Typ" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { var b: Tensor[4,5,f32] := a; return b; }'
fehlerfall "ohne return" "ohne .return" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { var b := a; }'
fehlerfall "Rueckgabeform falsch" "Rueckgabeform" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,8,f32] { return a; }'
fehlerfall "Dot: innere Dimension" "innere Dimensionen" \
  'pub fn main(a: Tensor[4,5,f32], b: Tensor[4,5,f32]): Tensor[4,5,f32] { return Dot(a, b); }'
fehlerfall "Import in der Graph-Unit" "nur Graph-Funktionen" \
  'import std.io;' \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] { return a; }'
fehlerfall "int64 im Rumpf" "keine Form" \
  'pub fn main(a: Tensor[4,4,f32]): Tensor[4,4,f32] {' \
  '  var i: int64 := 3;' \
  '  return a;' \
  '}'
fehlerfall "Nicht-Tensor-Parameter" "nur Tensortypen" \
  'pub fn main(a: int64): Tensor[4,4,f32] { return a; }'
fehlerfall "Gleitkommaliteral im Ganzzahltensor" "Ganzzahltensor" \
  'pub fn main(a: Tensor[2,2,i32]): Tensor[2,2,i32] { return a * 1.5; }'
fehlerfall "zweimal derselbe Name" "schon gebunden" \
  'pub fn main(a: Tensor[2,2,f32]): Tensor[2,2,f32] {' \
  '  var b := a;' \
  '  var b := a + a;' \
  '  return b;' \
  '}'
fehlerfall "nicht pub" "muss .pub. sein" \
  'fn main(a: Tensor[2,2,f32]): Tensor[2,2,f32] { return a; }'

# ---------------------------------------------------------------------------
# 3. Hat der Pruefer Zaehne? Ein Pruefer, der nie ablehnt, macht jeden
#    Abschnitt 1 oben zu einer leeren Behauptung.
# ---------------------------------------------------------------------------
mutation() {  # <name> <sed-Ausdruck>
  sed "$2" "$TMP/g1.mlir" > "$TMP/mut.mlir"
  if cmp -s "$TMP/g1.mlir" "$TMP/mut.mlir"; then
    bad "#2791 Pruefer-Gegenprobe $1" "die Mutation hat nichts geaendert"
    return
  fi
  if python3 -I "$PRUEF" "$TMP/mut.mlir" >/dev/null 2>&1; then
    bad "#2791 Pruefer-Gegenprobe $1" "verfaelschter Text wurde angenommen"
  else
    ok "#2791 Pruefer lehnt verfaelschten Text ab: $1"
  fi
}
mutation "falsche Ergebnisform"      's/8x64xf32>$/8x65xf32>/'
mutation "falsche Broadcast-Achse"   's/array<i64: 1>/array<i64: 0>/'
mutation "Operand doppelt definiert" 's/%arg2/%arg1/'
mutation "unbekannte Operation"      's/stablehlo\.add/stablehlo.foo/'
mutation "SSA-Name doppelt"          's/%1 =/%0 =/'
mutation "contracting dims gedreht"  's/lhs_contracting_dimensions = \[1\]/lhs_contracting_dimensions = [0]/'

# #2805: dieselbe Gegenprobe an der Aufrufstelle. Ohne den Signaturvergleich
# des Pruefers waere jeder func.call unbesehen gruen.
printf '%s\n' 'pub fn main(a: Tensor[2,2,f32]): Tensor[2,2,f32] { return f(a); }' \
  'pub fn f(a: Tensor[2,2,f32]): Tensor[2,2,f32] { return a; }' > "$TMP/c.lyx"
uebersetzen "$TMP/c.lyx" "$TMP/c.mlir"
for M in 's/callee = @f/callee = @g/' '/func.call/s/-> tensor<2x2xf32>$/-> tensor<2x3xf32>/'; do
  sed "$M" "$TMP/c.mlir" > "$TMP/mut.mlir"
  if cmp -s "$TMP/c.mlir" "$TMP/mut.mlir" || python3 -I "$PRUEF" "$TMP/mut.mlir" >/dev/null 2>&1; then
    bad "#2805 Pruefer-Gegenprobe" "verfaelschter Aufruf angenommen oder nicht verfaelscht: $M"
  else
    ok "#2805 Pruefer lehnt verfaelschten Aufruf ab: $M"
  fi
done

# #2806: die neuen Zweige des Pruefers. Je Operation ein verfaelschter Posten
# in einem Graphen, den er unverfaelscht annimmt.
cat > "$TMP/n.lyx" <<'EOF'
pub fn main(a: Tensor[2,3,f32], k: Tensor[1,2,2,f32], x: Tensor[1,2,3,f32], y: Tensor[2,2,2,f32]): Tensor[2,3,f32] {
  var d := Dot(y, y);
  var m := a > 0.0;
  var s := Select(m, a, a);
  var t := Slice(s, [0,0], [2,2]);
  var c := Concat(t, t, 1);
  var p := Pad(c, 0.0, [0,0], [1,0]);
  var i := Iota([2,3], 1);
  var u := DynamicUpdateSlice(s, t, [0,1]);
  var f := Conv(x, k);
  var g := ArgMax(a, 1);
  return u + ConvertF32(i);
}
EOF
uebersetzen "$TMP/n.lyx" "$TMP/n.mlir"
if ! python3 -I "$PRUEF" "$TMP/n.mlir" >/dev/null 2>&1; then
  bad "#2806 Pruefer nimmt den unverfaelschten Graphen an" "$(python3 -I "$PRUEF" "$TMP/n.mlir" 2>&1 | head -3) $AUS"
else
  while IFS= read -r M; do
    sed "$M" "$TMP/n.mlir" > "$TMP/mut.mlir"
    if cmp -s "$TMP/n.mlir" "$TMP/mut.mlir" || python3 -I "$PRUEF" "$TMP/mut.mlir" >/dev/null 2>&1; then
      bad "#2806 Pruefer-Gegenprobe" "angenommen oder nicht verfaelscht: $M"
    else
      ok "#2806 Pruefer lehnt ab: $M"
    fi
  done <<'EOF'
s/comparison_direction GT/comparison_direction XX/
s/rhs_batching_dimensions = \[0\]/rhs_batching_dimensions = [1]/
/stablehlo.select/s/(tensor<2x3xi1>, /(tensor<2x3xf32>, /
s/limit_indices = array<i64: 2, 2>/limit_indices = array<i64: 2, 4>/
s/dimension = 1 : i64}/dimension = 0 : i64}/
s/edge_padding_high = array<i64: 1, 0>/edge_padding_high = array<i64: 2, 0>/
s/iota_dimension = 1 /iota_dimension = 1 /;/stablehlo.iota/s/-> tensor<2x3xi32>/-> tensor<2x3xf32>/
/dynamic_update_slice/s/-> tensor<2x3xf32>/-> tensor<2x2xf32>/
s/window_strides = array<i64: 1>/window_strides = array<i64: 2>/
/dimensions = array<i64: 1>} :/s/-> (tensor<2xf32>, tensor<2xi32>)/-> (tensor<2xf32>, tensor<3xi32>)/
EOF
fi

# Dieselbe externe Abnahme wie 1b, ueber die Graphen aus 1c, 2805 und 2806:
# Parser UND Verifier im strengen Kontext des Abnahmewerkzeugs.
NEUE=("$TMP/c.mlir" "$TMP/n.mlir")
for f in "$TMP"/w_*.mlir; do [ -f "$f" ] && NEUE+=("$f"); done
ABN_AUS=$(python3 "$ABN" "${NEUE[@]}" 2>&1); ABN_RC=$?
case "$ABN_RC" in
  0) ok "#2805/#2806 echter StableHLO-Leser nimmt alle ${#NEUE[@]} Module an und verifiziert sie" ;;
  2) echo "SKIP: #2805/#2806 externe Syntaxabnahme uebersprungen." ;;
  *) bad "#2805/#2806 externe Syntaxabnahme" "rc=$ABN_RC: $(printf '%s' "$ABN_AUS" | grep -A5 '^FAIL' | head -12)" ;;
esac

# ---------------------------------------------------------------------------
# 4. Tensortyp auf einem CPU-Ziel: abgewiesen, und die Meldung nennt das ZIEL.
#    Ohne diese Stelle meldete sema "unknown return type ''" und zeigte damit
#    auf einen Tippfehler im Typnamen statt auf das falsche Ziel.
# ---------------------------------------------------------------------------
for Z in linux arm64 wasm32 lyxos; do
  rm -f "$TMP/z.out"
  AUS=$("$LYXC" --std-path="$ROOT" --target=$Z "$TMP/g1.lyx" -o "$TMP/z.out" 2>&1); RC=$?
  if [ "$RC" = "0" ]; then
    bad "#2791 Tensortyp auf --target=$Z" "uebersetzte stillschweigend"
  elif printf '%s' "$AUS" | grep -q "nur mit --target=stablehlo"; then
    ok "#2791 Tensortyp auf --target=$Z wird abgewiesen, mit dem Ziel in der Meldung"
  else
    bad "#2791 Tensortyp auf --target=$Z" "Meldung nennt das Ziel nicht: $AUS"
  fi
done

# Schalter, die auf diesem Ziel nichts bewirken koennen, werden GEMELDET.
# Stillschweigend uebergangen bekaeme der Aufrufer eine .mlir und glaubte, ein
# Objekt in der Hand zu haben -- dieselbe Klasse wie jeder stille Default.
for SCH in --emit=obj --emit=lbf --emit-asm --shared --compile-unit; do
  rm -f "$TMP/s.out"
  AUS=$("$LYXC" --std-path="$ROOT" --target=stablehlo $SCH "$TMP/g1.lyx" -o "$TMP/s.out" 2>&1); RC=$?
  if [ "$RC" != "0" ] && printf '%s' "$AUS" | grep -q "keine Wirkung"; then
    ok "#2791 $SCH auf --target=stablehlo wird gemeldet"
  else
    bad "#2791 $SCH auf --target=stablehlo" "rc=$RC: $AUS"
  fi
done

# Umgekehrt: ein gewoehnliches Programm auf --target=stablehlo. Es hat keinen
# Tensor, also auch keinen Graphen — und muss das sagen, statt eine leere
# .mlir zu schreiben.
cat > "$TMP/cpu.lyx" <<'EOF'
import std.io;
fn main(): int64 { PrintStrLn("hallo"c); return 0; }
EOF
rm -f "$TMP/cpu.mlir"
uebersetzen "$TMP/cpu.lyx" "$TMP/cpu.mlir"
if [ "$RC" != "0" ] && [ ! -e "$TMP/cpu.mlir" ]; then
  ok "#2791 gewoehnliches Programm auf --target=stablehlo scheitert ohne Datei"
else
  bad "#2791 gewoehnliches Programm auf --target=stablehlo" "rc=$RC, Datei: $(ls "$TMP/cpu.mlir" 2>/dev/null)"
fi

echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" -eq 0 ] || exit 1
