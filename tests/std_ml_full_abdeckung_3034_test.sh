#!/usr/bin/env bash
# tests/std_ml_full_abdeckung_3034_test.sh — #3034, #3030, #3032, #3033, #3046.
#
# std/ml_full.lyx (2151 Zeilen) hatte wie std/ml.lyx keinen urteilenden Test,
# nur druckende Programme unter examples/. Die Unit traegt eine ZWEITE Fassung
# derselben API, und genau das ist die Lage, in der ein Fix an einer Stelle
# die andere stehen laesst: die Defekte, die #2960 in std.ml gefunden hat,
# standen hier unveraendert weiter.
#
# Gemessen in dieser Suite:
#   #3030  115 Zugriffe lasen und schrieben 8 statt 64 Bit auf 8-Byte-Raster
#   #3032  KNNFindNeighbors verlor bei jedem Tausch den groesseren Abstand
#   #3033  der Stimmzettel hatte zehn Plaetze ohne Pruefung der Beschriftung
#   #3046  DTGiniImpurity zaehlte ohne Init in ein Feld der Laenge null
#
# Der Entscheidungsbaum ist seit #3031/#3056 gebaut und wird hier gemessen:
# Abstieg auf beiden Seiten des Schnitts, Tiefe, Blattzahl und die Verteilung
# im Blatt -- Groessen, die eine nicht gebaute Struktur nicht liefern kann.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.ml_full;

fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 4)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }

fn main(): int64 {
    // Sigmoid kommt hier aus std.math -- Wert und Monotonie trotzdem messen
    f("sig0"c, SigmoidF64(0.0));
    f("sig2"c, SigmoidF64(2.0));
    f("sig4"c, SigmoidF64(4.0));
    f("sigm4"c, SigmoidF64(0.0 - 4.0));

    // KNN auf zwei Merkmalen, zwei klar getrennte Haufen
    var feat: int64 := alloc(4*2*8);
    pokef64(feat,0.0);   pokef64(feat+8,0.0);
    pokef64(feat+16,1.0); pokef64(feat+24,0.0);
    pokef64(feat+32,9.0); pokef64(feat+40,9.0);
    pokef64(feat+48,10.0); pokef64(feat+56,9.0);
    var lab: int64 := alloc(4*8);
    poke64(lab,0); poke64(lab+8,0); poke64(lab+16,1); poke64(lab+24,1);
    KNNInit(3);
    z("knn-k"c, KNNGetK());
    KNNFit(feat, lab, 4, 2);
    z("knn-n"c, KNNGetNSamples());
    var q: int64 := alloc(2*8);
    pokef64(q, 9.5); pokef64(q+8, 9.0);
    z("knn-fern"c, KNNPredict(q));
    pokef64(q, 0.5); pokef64(q+8, 0.0);
    z("knn-nah"c, KNNPredict(q));
    f("knn-score"c, KNNScore(feat, lab, 4));
    f("knn-dist"c, KNNDistance(feat, feat+32, 2));
    f("knn-manh"c, KNNManhattanDistance(feat, feat+32, 2));

    // Stimmzettel: Beschriftung weit jenseits der zehn alten Plaetze
    var gf: int64 := alloc(3*8);
    pokef64(gf, 0.0); pokef64(gf+8, 1.0); pokef64(gf+16, 100.0);
    var gl: int64 := alloc(3*8);
    poke64(gl, 42); poke64(gl+8, 42); poke64(gl+16, 7);
    KNNFit(gf, gl, 3, 1);
    var gq: int64 := alloc(8);
    pokef64(gq, 0.5);
    z("knn-label42"c, KNNPredict(gq));
    var kl: int64 := alloc(3*8);
    poke64(kl, 1); poke64(kl+8, 1); poke64(kl+16, 0);
    KNNFit(gf, kl, 3, 1);
    z("knn-label1"c, KNNPredict(gq));

    // K-Means
    KMeansInit(2);
    z("km-k"c, KMeansGetK());
    KMeansFit(feat, 4, 2, 2);
    f("km-inertia"c, KMeansGetInertia());
    z("km-size0"c, KMeansGetClusterSize(0));
    z("km-size1"c, KMeansGetClusterSize(1));
    f("km-c00"c, KMeansGetCentroid(0,0));
    f("km-c10"c, KMeansGetCentroid(1,0));

    // Naive Bayes mit Zeigerfeld, wie die API es nimmt
    var d0: int64 := alloc(3*8); poke64(d0,0); poke64(d0+8,1); poke64(d0+16,0);
    var d1: int64 := alloc(3*8); poke64(d1,1); poke64(d1+8,0); poke64(d1+16,1);
    var d2: int64 := alloc(3*8); poke64(d2,2); poke64(d2+8,3); poke64(d2+16,2);
    var d3: int64 := alloc(3*8); poke64(d3,3); poke64(d3+8,2); poke64(d3+16,3);
    var docs: int64 := alloc(4*8);
    poke64(docs,d0); poke64(docs+8,d1); poke64(docs+16,d2); poke64(docs+24,d3);
    var dlen: int64 := alloc(4*8);
    poke64(dlen,3); poke64(dlen+8,3); poke64(dlen+16,3); poke64(dlen+24,3);
    var dlab: int64 := alloc(4*8);
    poke64(dlab,0); poke64(dlab+8,0); poke64(dlab+16,1); poke64(dlab+24,1);
    NaiveBayesInit(2, 4);
    NaiveBayesFit(docs, dlen, dlab, 4);
    z("nb-cc0"c, NaiveBayesGetClassCount(0));
    z("nb-pred-a"c, NaiveBayesPredict(d0, 3));
    z("nb-pred-b"c, NaiveBayesPredict(d2, 3));

    // Unreinheit
    f("gini-halb"c, DTGiniImpurity(lab, 4));
    var rein: int64 := alloc(4*8);
    poke64(rein,0); poke64(rein+8,0); poke64(rein+16,0); poke64(rein+24,0);
    f("gini-rein"c, DTGiniImpurity(rein, 4));

    var dtq: int64 := alloc(2*8);
    // #3031/#3056: Baum -- Aufbau, Abstieg, Tiefe, Blaetter, Verteilung
    DecisionTreeInit(5, DT_GINI);
    DecisionTreeFit(feat, lab, 4, 2, 2);
    pokef64(dtq, 0.0); pokef64(dtq+8, 0.0);
    z("dt-pred0"c, DecisionTreePredict(dtq));
    pokef64(dtq, 10.0); pokef64(dtq+8, 9.0);
    z("dt-pred1"c, DecisionTreePredict(dtq));
    pokef64(dtq, 0.5); pokef64(dtq+8, 0.0);
    z("dt-zwischen"c, DecisionTreePredict(dtq));
    pokef64(dtq, 100.0); pokef64(dtq+8, 100.0);
    z("dt-weit"c, DecisionTreePredict(dtq));
    f("dt-score"c, DecisionTreeScore(feat, lab, 4));
    z("dt-tiefe"c, DecisionTreeGetDepth());
    z("dt-blaetter"c, DecisionTreeGetNLeafs());
    pokef64(dtq, 0.0); pokef64(dtq+8, 0.0);
    var prb: int64 := DecisionTreePredictProba(dtq, 2);
    f("dt-proba0"c, peekf64(prb));
    f("dt-proba1"c, peekf64(prb+8));
    // drei Klassen auf einem Merkmal: zwei Schnitte, drei Blaetter
    var f3: int64 := alloc(6*8);
    pokef64(f3, 0.0); pokef64(f3+8, 5.0); pokef64(f3+16, 10.0);
    pokef64(f3+24, 0.0); pokef64(f3+32, 5.0); pokef64(f3+40, 10.0);
    var l3: int64 := alloc(6*8);
    poke64(l3,0); poke64(l3+8,1); poke64(l3+16,2);
    poke64(l3+24,0); poke64(l3+32,1); poke64(l3+40,2);
    DecisionTreeInit(8, DT_ENTROPY);
    DecisionTreeFit(f3, l3, 6, 1, 3);
    f("dt3-score"c, DecisionTreeScore(f3, l3, 6));
    z("dt3-tiefe"c, DecisionTreeGetDepth());
    z("dt3-blaetter"c, DecisionTreeGetNLeafs());
    var q1: int64 := alloc(8);
    pokef64(q1, 5.0);
    z("dt3-mitte"c, DecisionTreePredict(q1));
    pokef64(q1, 10.0);
    z("dt3-oben"c, DecisionTreePredict(q1));
    // unteilbare Daten: alle Merkmalswerte gleich -> ein Blatt
    var dtgl: int64 := alloc(4*8);
    pokef64(dtgl,5.0); pokef64(dtgl+8,5.0); pokef64(dtgl+16,5.0); pokef64(dtgl+24,5.0);
    DecisionTreeInit(5, DT_GINI);
    DecisionTreeFit(dtgl, lab, 4, 1, 2);
    z("dt-un-tiefe"c, DecisionTreeGetDepth());
    z("dt-un-blaetter"c, DecisionTreeGetNLeafs());
    f("dt-un-score"c, DecisionTreeScore(dtgl, lab, 4));
    // Naive-Bayes-Trefferquote als Metrik dieser Unit
    f("nb-score"c, NaiveBayesScore(docs, dlen, dlab, 4));
    return 0;
}
LYX

( cd "$ROOT" && "$LYXC" "$TMP/p.lyx" --std-path=. -o "$TMP/p" ) >"$TMP/build.log" 2>&1
if [ ! -x "$TMP/p" ]; then
  no "Testprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/build.log" | head -2 | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; timeout 120 "$TMP/p" ) > "$TMP/p.out" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
  no "Testprogramm endet mit rc=$RC: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

# ── Sigmoid (kommt hier aus std.math, seit #1572) ─────────────────────────
pruef sig0  "0.5000" "std.ml_full sigmoid(0) = 0,5"
pruef sig2  "0.8808" "std.ml_full sigmoid(2) = 0,8808"
pruef sig4  "0.9820" "std.ml_full sigmoid(4) = 0,9820 -- steigt, anders als die eigene Fassung in std.ml vor #2960"
pruef sigm4 "0.0180" "std.ml_full sigmoid(-4) = 0,0180 = 1 - sigmoid(4)"

# ── KNN: der Fall, den #3032 beschreibt ──────────────────────────────────
pruef knn-k     "3" "std.ml_full KNNInit/KNNGetK merkt sich k"
pruef knn-n     "4" "std.ml_full KNNFit/KNNGetNSamples merkt sich die Zahl der Punkte"
pruef knn-fern  "1" "std.ml_full KNNPredict trifft neben zwei Punkten der Klasse 1 die Klasse 1 (2:1-Mehrheit) -- vorher 0"
pruef knn-nah   "0" "std.ml_full KNNPredict trifft neben zwei Punkten der Klasse 0 die Klasse 0 -- die Gegenseite"
pruef knn-score "1.0000" "std.ml_full KNNScore trifft alle vier Trainingspunkte -- vorher 0,75"
pruef knn-dist  "12.7279" "std.ml_full KNNDistance (0,0)->(9,9) = sqrt(162) = 12,7279"
pruef knn-manh  "18.0000" "std.ml_full KNNManhattanDistance derselben Punkte = 9+9 = 18 -- andere Metrik, anderer Wert"

# ── Stimmzettel: #3033, mit der Beschriftung, die vorher dahinter schrieb ─
pruef knn-label42 "42" "std.ml_full KNNMajorityVote zaehlt die Beschriftung 42 -- vorher schrieb sie 256 Byte hinter die Allokation"
pruef knn-label1  "1"  "std.ml_full dieselbe Lage mit kleinen Beschriftungen trifft weiter die Mehrheit"

# ── K-Means ──────────────────────────────────────────────────────────────
pruef km-k        "2" "std.ml_full KMeansInit/KMeansGetK merkt sich k"
pruef km-inertia  "1.0000" "std.ml_full Inertia = 4 * 0,5^2 = 1,0 -- gegengerechnet, nicht abgeschrieben"
pruef km-size0    "2" "std.ml_full Cluster 0 hat zwei Punkte"
pruef km-size1    "2" "std.ml_full Cluster 1 hat zwei Punkte -- die Summe deckt alle vier"
pruef km-c00      "9.5000" "std.ml_full Zentroid 0 liegt bei x = 9,5 (Mittel aus 9 und 10)"
pruef km-c10      "0.5000" "std.ml_full Zentroid 1 liegt bei x = 0,5 (Mittel aus 0 und 1)"

# ── Naive Bayes: ohne den Breitenfix faultete der Fit ────────────────────
pruef nb-cc0     "2" "std.ml_full NaiveBayes zaehlt zwei Dokumente in Klasse 0"
pruef nb-pred-a  "0" "std.ml_full NaiveBayesPredict ordnet ein Dokument aus Woertern 0,1 der Klasse 0 zu"
pruef nb-pred-b  "1" "std.ml_full NaiveBayesPredict ordnet ein Dokument aus Woertern 2,3 der Klasse 1 zu"
pruef nb-score   "1.0000" "std.ml_full NaiveBayesScore trifft alle vier Dokumente"

# ── Unreinheit OHNE vorangehenden Init -- genau die Lage aus #3046 ───────
pruef gini-halb "0.5000" "std.ml_full Gini bei 2:2 = 0,5, auch ohne DecisionTreeInit"
pruef gini-rein "0.0000" "std.ml_full Gini bei 4:0 = 0 -- vorher gab beide Faelle 1,0, der reine eingeschlossen"

# ── Entscheidungsbaum (#3031, #3056) ────────────────────────────────────
# Vorher: std.ml_full baute keinen Baum und sagte immer Klasse 0 (fuer eine der
# beiden Klassen zufaellig richtig), std.ml_full gab ein f64-Bitmuster als
# int64 zurueck (4662219572839972864). Gemessen wird jetzt der ABSTIEG, nicht
# nur ein Ergebnis: ein Vektor je Seite des Schnitts, dazu Tiefe und
# Blattzahl, die eine nicht gebaute Struktur nicht liefern kann.
pruef dt-pred0   "0" "std.ml_full Baum fuehrt (0|0) in das Blatt der Klasse 0"
pruef dt-pred1   "1" "std.ml_full Baum fuehrt (10|9) in das Blatt der Klasse 1 -- die andere Seite des Schnitts"
pruef dt-zwischen "0" "std.ml_full Baum fuehrt (0,5|0) nach links, also auf Klasse 0"
pruef dt-weit    "1" "std.ml_full Baum fuehrt (100|100) nach rechts, auch weit ausserhalb der Trainingsdaten"
pruef dt-score   "1.0000" "std.ml_full Baum trifft alle vier Trainingspunkte (vorher 0,5)"
pruef dt-tiefe   "2" "std.ml_full Baum ist zwei Ebenen tief: ein Schnitt, zwei Blaetter (vorher gab die Funktion den eingestellten Deckel zurueck)"
pruef dt-blaetter "2" "std.ml_full Baum hat zwei Blaetter (vorher ein festes 1)"
pruef dt-proba0  "1.0000" "std.ml_full Verteilung im Blatt von (0|0): Klasse 0 mit 1,0 (vorher ein Stub mit 0)"
pruef dt-proba1  "0.0000" "std.ml_full dasselbe Blatt gibt Klasse 1 die Wahrscheinlichkeit 0 -- die Gegenseite"
pruef dt3-score  "1.0000" "std.ml_full drei Klassen auf einem Merkmal werden alle getroffen"
pruef dt3-tiefe  "3" "std.ml_full drei Klassen brauchen zwei Schnitte, also drei Ebenen"
pruef dt3-blaetter "3" "std.ml_full drei Klassen ergeben drei Blaetter"
pruef dt3-mitte  "1" "std.ml_full der Vektor 5,0 landet in der mittleren Klasse -- ein Baum ohne Abstieg kann das nicht treffen"
pruef dt3-oben   "2" "std.ml_full der Vektor 10,0 landet in der oberen Klasse"
pruef dt-un-tiefe "1" "std.ml_full unteilbare Daten (alle Werte gleich) ergeben EIN Blatt, keinen Schnitt"
pruef dt-un-blaetter "1" "std.ml_full unteilbare Daten ergeben ein Blatt"
pruef dt-un-score "0.5000" "std.ml_full auf unteilbaren Daten trifft die Mehrheitsklasse die Haelfte -- der Baum erfindet keine Trennung"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
