#!/usr/bin/env bash
# tests/std_ml_abdeckung_2960_test.sh — #2960.
#
# std/ml.lyx ist mit 84 exportierten Funktionen die groesste Unit, die nie eine
# Testreferenz hatte. Der erste Griff hinein hat vier Defekte gefunden, alle
# still:
#
#   1. ExpF64 rechnete eine Taylorreihe vierter Ordnung auf dem ROHEN
#      Argument. exp(5) = 65,37 statt 148,41; exp(-4) = 5,0 statt 0,0183.
#   2. SigmoidF64 fiel darum ab z >= 2 WIEDER AB (0,75 bei 2, 0,167 bei 4,
#      0,009 bei 8) -- die Werte lagen brav in [0,1].
#   3. KNNFindNeighbors schrieb beim Tausch nur den kleineren Abstand nach
#      vorn, nicht den groesseren nach hinten: falsche Nachbarn, KNNScore 0,75
#      statt 1,0.
#   4. 39 Zugriffe lasen und schrieben 8 statt 64 Bit auf einem 8-Byte-Raster.
#      Unter 256 kam zufaellig das Richtige heraus; wo der Wert ein ZEIGER war,
#      faultete NaiveBayesFit (rc 139).
#
# Darum messen die Pruefungen hier WERTE gegen von Hand gerechnete
# Erwartungen, und bei jeder Abbildung mehrere Stellen: Monotonie und
# Zahlenwert, nicht "liegt im Bereich". Genau diese Invariantentests waren bei
# allen vier Defekten gruen.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/mathe.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.ml;

fn f(name: pchar, v: f64): void { Print(name); Print("="); PrintLn(FloatToStr(v, 6)); }

fn main(): int64 {
    f("exp0"c, ExpF64(0.0));
    f("exp1"c, ExpF64(1.0));
    f("exp2"c, ExpF64(2.0));
    f("exp5"c, ExpF64(5.0));
    f("expm1"c, ExpF64(0.0-1.0));
    f("expm4"c, ExpF64(0.0-4.0));
    f("expm8"c, ExpF64(0.0-8.0));
    f("sig0"c, SigmoidF64(0.0));
    f("sig1"c, SigmoidF64(1.0));
    f("sig2"c, SigmoidF64(2.0));
    f("sig4"c, SigmoidF64(4.0));
    f("sig6"c, SigmoidF64(6.0));
    f("sig8"c, SigmoidF64(8.0));
    f("sigm1"c, SigmoidF64(0.0-1.0));
    f("sigm4"c, SigmoidF64(0.0-4.0));
    f("log1"c, LogF64(1.0));
    f("loge"c, LogF64(2.718281828459045));
    f("log10"c, LogF64(10.0));
    f("log0"c, LogF64(0.0));
    f("log0368"c, LogF64(0.36787944117144233));
    f("sqrt9"c, SqrtF64(9.0));
    f("sqrt2"c, SqrtF64(2.0));
    f("sqrtm1"c, SqrtF64(0.0-1.0));
    f("abs"c, AbsF64(0.0-3.5));
    f("sq"c, SquareF64(3.0));
    f("nblog"c, NBLog(2.718281828459045));
    return 0;
}
LYX

cat > "$TMP/modelle.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.ml;
fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 4)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }
fn main(): int64 {
    // Dokumente: je ein Feld von Wortindizes, plus ein Feld von ZEIGERN darauf
    var d0: int64 := alloc(3*8); poke64(d0,0); poke64(d0+8,1); poke64(d0+16,0);
    var d1: int64 := alloc(3*8); poke64(d1,1); poke64(d1+8,0); poke64(d1+16,1);
    var d2: int64 := alloc(3*8); poke64(d2,2); poke64(d2+8,3); poke64(d2+16,2);
    var d3: int64 := alloc(3*8); poke64(d3,3); poke64(d3+8,2); poke64(d3+16,3);
    var docs: int64 := alloc(4*8);
    poke64(docs, d0); poke64(docs+8, d1); poke64(docs+16, d2); poke64(docs+24, d3);
    var dlen: int64 := alloc(4*8);
    poke64(dlen,3); poke64(dlen+8,3); poke64(dlen+16,3); poke64(dlen+24,3);
    var lab: int64 := alloc(4*8);
    poke64(lab,0); poke64(lab+8,0); poke64(lab+16,1); poke64(lab+24,1);
    NaiveBayesInit(2, 4);
    NaiveBayesFit(docs, dlen, lab, 4);
    z("nb-cc0"c, NaiveBayesGetClassCount(0));
    z("nb-cc1"c, NaiveBayesGetClassCount(1));
    f("nb-w00"c, NaiveBayesGetWordCount(0, 0));
    f("nb-w10"c, NaiveBayesGetWordCount(1, 0));
    f("nb-w12"c, NaiveBayesGetWordCount(1, 2));
    z("nb-pred-a"c, NaiveBayesPredict(d0, 3));
    z("nb-pred-b"c, NaiveBayesPredict(d2, 3));
    f("nb-score"c, NaiveBayesScore(docs, dlen, lab, 4));
    // Entscheidungsbaum: Unreinheit nach Fit
    var feat: int64 := alloc(4*2*8);
    pokef64(feat,0.0); pokef64(feat+8,0.0);
    pokef64(feat+16,1.0); pokef64(feat+24,0.0);
    pokef64(feat+32,9.0); pokef64(feat+40,9.0);
    pokef64(feat+48,10.0); pokef64(feat+56,9.0);
    var dl: int64 := alloc(4*8);
    poke64(dl,0); poke64(dl+8,0); poke64(dl+16,1); poke64(dl+24,1);
    DecisionTreeInit(3, 0);
    DecisionTreeFit(feat, dl, 4, 2, 2);
    f("gini-halb"c, DTGiniImpurity(dl, 4));
    f("entr-halb"c, DTEntropyImpurity(dl, 4));
    poke64(dl+16,0); poke64(dl+24,0);
    f("gini-rein"c, DTGiniImpurity(dl, 4));
    f("entr-rein"c, DTEntropyImpurity(dl, 4));
    poke64(dl+16,1); poke64(dl+24,1);
    var q: int64 := alloc(2*8);
    pokef64(q, 0.0); pokef64(q+8, 0.0);
    z("dt-pred0"c, DecisionTreePredict(q));
    pokef64(q, 10.0); pokef64(q+8, 9.0);
    z("dt-pred1"c, DecisionTreePredict(q));
    // #3031/#3056: Baum -- Aufbau, Abstieg, Tiefe, Blaetter, Verteilung
    DecisionTreeInit(5, DT_GINI);
    DecisionTreeFit(feat, dl, 4, 2, 2);
    pokef64(q, 0.5); pokef64(q+8, 0.0);
    z("dt-zwischen"c, DecisionTreePredict(q));
    pokef64(q, 100.0); pokef64(q+8, 100.0);
    z("dt-weit"c, DecisionTreePredict(q));
    f("dt-score"c, DecisionTreeScore(feat, dl, 4));
    z("dt-tiefe"c, DecisionTreeGetDepth());
    z("dt-blaetter"c, DecisionTreeGetNLeafs());
    pokef64(q, 0.0); pokef64(q+8, 0.0);
    var prb: int64 := DecisionTreePredictProba(q, 2);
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
    DecisionTreeFit(dtgl, dl, 4, 1, 2);
    z("dt-un-tiefe"c, DecisionTreeGetDepth());
    z("dt-un-blaetter"c, DecisionTreeGetNLeafs());
    f("dt-un-score"c, DecisionTreeScore(dtgl, dl, 4));
    // #3046: Wurzel unter eins -- die Fassung bis 1.2.63A gab x zurueck
    f("sq025"c, SqrtF64(0.25));
    f("sq05"c, SqrtF64(0.5));
    f("sq1e-6"c, SqrtF64(0.000001));
    f("eucl-klein"c, EuclideanDistance(0.0, 0.0, 0.3, 0.4));
    f("sd2-klein"c, StdDev2(0.0, 1.0));
    // #3046: Inertia gegen die eigenen Cluster gegengerechnet
    var kf: int64 := alloc(4*2*8);
    pokef64(kf,0.0);   pokef64(kf+8,0.0);
    pokef64(kf+16,1.0); pokef64(kf+24,0.0);
    pokef64(kf+32,9.0); pokef64(kf+40,9.0);
    pokef64(kf+48,10.0); pokef64(kf+56,9.0);
    KMeansInit(2);
    KMeansFit(kf, 4, 2, 2);
    f("km-inertia"c, KMeansGetInertia());
    z("km-size-summe"c, KMeansGetClusterSize(0) + KMeansGetClusterSize(1));
    f("km-c0x"c, KMeansGetCentroid(0,0));
    f("km-c1x"c, KMeansGetCentroid(1,0));
    // #3033: Stimmzettel mit einer Beschriftung jenseits der zehn alten Plaetze
    var gf: int64 := alloc(3*8);
    pokef64(gf, 0.0); pokef64(gf+8, 1.0); pokef64(gf+16, 100.0);
    var gl: int64 := alloc(3*8);
    poke64(gl, 42); poke64(gl+8, 42); poke64(gl+16, 7);
    KNNInit(3);
    KNNFit(gf, gl, 3, 1);
    var gq: int64 := alloc(8);
    pokef64(gq, 0.5);
    z("knn-label42"c, KNNPredict(gq));
    var kl: int64 := alloc(3*8);
    poke64(kl, 1); poke64(kl+8, 1); poke64(kl+16, 0);
    KNNFit(gf, kl, 3, 1);
    z("knn-label1"c, KNNPredict(gq));

    var yt: int64 := alloc(4*8); var yp: int64 := alloc(4*8);
    poke64(yt,1); poke64(yt+8,0); poke64(yt+16,1); poke64(yt+24,1);
    poke64(yp,1); poke64(yp+8,0); poke64(yp+16,0); poke64(yp+24,1);
    f("acc"c, AccuracyScore(yt, yp, 4));
    var ft: int64 := alloc(3*8); var fp: int64 := alloc(3*8);
    pokef64(ft,1.0); pokef64(ft+8,2.0); pokef64(ft+16,3.0);
    pokef64(fp,1.0); pokef64(fp+8,4.0); pokef64(fp+16,3.0);
    f("mse"c, MeanSquaredError(ft, fp, 3));
    f("mae"c, MeanAbsoluteError(ft, fp, 3));
    f("r2-gleich"c, R2Score(ft, ft, 3));
    f("r2-ab"c, R2Score(ft, fp, 3));
    return 0;
}
LYX

for teil in mathe modelle; do
  ( cd "$ROOT" && "$LYXC" "$TMP/$teil.lyx" --std-path=. -o "$TMP/$teil" ) >"$TMP/build.$teil.log" 2>&1
  if [ ! -x "$TMP/$teil" ]; then
    no "$teil.lyx uebersetzt nicht: $(grep -iE 'error' "$TMP/build.$teil.log" | head -2 | tr '\n' ' ')"
    echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
  ( ulimit -v 4000000; timeout 120 "$TMP/$teil" ) >> "$TMP/p.out" 2>&1
  rc=$?
  # rc 139 war der Zustand VOR dem Breitenfix -- ausdruecklich gepruefter Pfad.
  if [ $rc -ne 0 ]; then
    no "$teil endet mit rc=$rc: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
    echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
done
ok "beide Testprogramme laufen durch (rc 0) -- NaiveBayesFit faultete vor dem Breitenfix mit rc 139"

h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

# ── Exponentialfunktion: Werte gegen die Referenz, sechs Stellen ─────────
pruef exp0  "1.000000"   "std.ml exp(0) = 1"
pruef exp1  "2.718282"   "std.ml exp(1) = 2,718282 (Referenz 2,718281828)"
pruef exp2  "7.389056"   "std.ml exp(2) = 7,389056 (vorher 6,999984)"
pruef exp5  "148.413159" "std.ml exp(5) = 148,413159 (vorher 65,374500 -- 56 % zu klein)"
pruef expm1 "0.367879"   "std.ml exp(-1) = 0,367879"
pruef expm4 "0.018316"   "std.ml exp(-4) = 0,018316 (vorher 4,999872 -- 273-fach)"
pruef expm8 "0.000335"   "std.ml exp(-8) = 0,000335 (vorher 110,330944)"

# ── Sigmoid: Wert UND Monotonie ──────────────────────────────────────────
pruef sig0  "0.500000" "std.ml sigmoid(0) = 0,5"
pruef sig1  "0.731059" "std.ml sigmoid(1) = 0,731059"
pruef sig2  "0.880797" "std.ml sigmoid(2) = 0,880797 (vorher 0,750003)"
pruef sig4  "0.982014" "std.ml sigmoid(4) = 0,982014 (vorher 0,166670 -- der Wert FIEL)"
pruef sig6  "0.997527" "std.ml sigmoid(6) = 0,997527 (vorher 0,031251)"
pruef sig8  "0.999665" "std.ml sigmoid(8) = 0,999665 (vorher 0,008982)"
pruef sigm1 "0.268941" "std.ml sigmoid(-1) = 0,268941 = 1 - sigmoid(1)"
pruef sigm4 "0.017986" "std.ml sigmoid(-4) = 0,017986 = 1 - sigmoid(4)"
# Die Eigenschaft, die der alte Code brach, ausdruecklich als Reihe geprueft.
mono=1; vor="-1"
for k in sigm4 sigm1 sig0 sig1 sig2 sig4 sig6 sig8; do
  w="$(h "$k")"
  if ! awk -v a="$vor" -v b="$w" 'BEGIN{exit !(b>a)}'; then mono=0; echo "    nicht monoton bei $k: $w <= $vor"; fi
  vor="$w"
done
[ "$mono" = "1" ] && ok "std.ml sigmoid steigt ueber -4,-1,0,1,2,4,6,8 STRENG monoton -- die Eigenschaft, die vorher ab z=2 brach" \
                  || no "std.ml sigmoid steigt nicht monoton"

# ── Logarithmus und Wurzel ───────────────────────────────────────────────
pruef log1   "0.000000"    "std.ml ln(1) = 0"
pruef loge   "1.000000"    "std.ml ln(e) = 1"
pruef log10  "2.302585"    "std.ml ln(10) = 2,302585"
# #3067: Seit std.ml die Kopien aus std.math nicht mehr mitbringt, gilt das
# Verhalten von std.math. Bis 1.3.2A war das ein eigener Mangel -- ln(0) kam als
# -1 heraus, und -1 liegt im Wertebereich (ln 0,3679 = -1), war also vom
# Ergebnis nicht unterscheidbar. Mit #3069 ist der Sentinel weg: ln(0) ist
# -unendlich. Die zweite Zeile bleibt stehen und misst weiter -1 -- sie ist
# jetzt der Gegenbeleg, dass nur die MELDUNG umgestellt wurde und nicht die
# Rechnung.
pruef log0     "-inf"      "std.ml ln(0) = -inf (#3069: vorher der nicht unterscheidbare Sentinel -1)"
pruef log0368  "-1.000000" "std.ml ln(0,36787944) = -1 -- derselbe Wert wie der alte Sentinel, jetzt nur noch als Ergebnis"
pruef sqrt9  "3.000000"    "std.ml sqrt(9) = 3"
pruef sqrt2  "1.414214"    "std.ml sqrt(2) = 1,414214"
pruef sqrtm1 "nan"         "std.ml sqrt(-1) = NaN (std.math, seit #3067) -- unterscheidbar, anders als der Log-Sentinel aus #3069"
pruef abs    "3.500000"    "std.ml AbsF64(-3,5) = 3,5"
pruef sq     "9.000000"    "std.ml SquareF64(3) = 9"
# #3343: NBLog war eine Stueckwerk-Naeherung auf (0,1] und lieferte 0 fuer x >= 1.
# Jetzt ist es ln(x) (gleich LogF64); ln(e) = 1 ist der Gegenbeleg.
pruef nblog  "1.000000"    "std.ml NBLog(e) = ln(e) = 1 (vorher 0, #3343)"

# ── Naive Bayes: Zaehler, Vorhersage, Trefferquote ───────────────────────
# Zwei Klassen mit disjunktem Wortschatz: Klasse 0 = Woerter 0,1; Klasse 1 = 2,3.
pruef nb-cc0 "2" "std.ml NaiveBayes zaehlt zwei Dokumente in Klasse 0"
pruef nb-cc1 "2" "std.ml NaiveBayes zaehlt zwei Dokumente in Klasse 1"
pruef nb-w00 "3.0000" "std.ml Wort 0 kommt in Klasse 0 dreimal vor"
pruef nb-w10 "0.0000" "std.ml Wort 0 kommt in Klasse 1 NIE vor -- die Gegenseite der Zeile darueber"
pruef nb-w12 "3.0000" "std.ml Wort 2 kommt in Klasse 1 dreimal vor"
pruef nb-pred-a "0" "std.ml NaiveBayesPredict ordnet ein Dokument aus Woertern 0,1 der Klasse 0 zu"
pruef nb-pred-b "1" "std.ml NaiveBayesPredict ordnet ein Dokument aus Woertern 2,3 der Klasse 1 zu"
pruef nb-score "1.0000" "std.ml NaiveBayesScore trifft alle vier Dokumente"

# ── Unreinheit: Wert, nicht Bereich ──────────────────────────────────────
pruef gini-halb "0.5000" "std.ml Gini bei 2:2 = 1 - 0,25 - 0,25 = 0,5"
# #3343: NBLog und damit die Entropie rechnen jetzt mit LogF64 statt der
# Stueckwerk-Naeherung, die 0,9998 lieferte.
pruef entr-halb "1.0000" "std.ml Entropie bei 2:2 = 1 Bit (exakter Logarithmus, vorher 0,9998)"
pruef gini-rein "0.0000" "std.ml Gini bei 4:0 = 0 -- reine Menge"
pruef entr-rein "0.0000" "std.ml Entropie bei 4:0 = 0"

# ── Wurzel: der Bereich UNTER eins, wo die alte Fassung x zurueckgab ────
pruef sq025      "0.5000" "std.ml sqrt(0,25) = 0,5 (die Fassung bis 1.2.63A gab 0,25 zurueck)"
pruef sq05       "0.7071" "std.ml sqrt(0,5) = 0,7071 (vorher 0,5)"
pruef sq1e-6     "0.0010" "std.ml sqrt(1e-6) = 0,001 (vorher 1e-6)"
pruef eucl-klein "0.5000" "std.ml EuclideanDistance (0,0)->(0,3|0,4) = 0,5 -- die Wirkung der Wurzel auf eine Nutzfunktion"
pruef sd2-klein  "0.5000" "std.ml StdDev2(0,1) = 0,5 -- zweite Nutzfunktion, derselbe Weg"

# ── K-Means: Inertia gegen die eigenen Cluster ──────────────────────────
pruef km-inertia    "1.0000" "std.ml Inertia = 4 * 0,5^2 = 1,0 (vorher 0,25, weil jeder Abstand 0,5 als 0,25 einging)"
pruef km-size-summe "4"      "std.ml die beiden Cluster decken alle vier Punkte"
pruef km-c0x        "9.5000" "std.ml Zentroid 0 liegt bei x = 9,5"
pruef km-c1x        "0.5000" "std.ml Zentroid 1 liegt bei x = 0,5 -- die Cluster sind wirklich getrennt, die Inertia bezieht sich darauf"

# ── Stimmzettel: #3033 ──────────────────────────────────────────────────
pruef knn-label42 "42" "std.ml KNNMajorityVote zaehlt die Beschriftung 42 -- vorher schrieb sie 256 Byte hinter die Allokation"
pruef knn-label1  "1"  "std.ml dieselbe Lage mit kleinen Beschriftungen trifft weiter die Mehrheit"

# ── Metriken ─────────────────────────────────────────────────────────────
pruef acc       "0.7500"  "std.ml AccuracyScore: 3 von 4 richtig"
pruef mse       "1.3333"  "std.ml MSE von (1,2,3) gegen (1,4,3) = 4/3"
pruef mae       "0.6667"  "std.ml MAE derselben Paare = 2/3"
pruef r2-gleich "1.0000"  "std.ml R2 einer Vorhersage, die genau trifft, ist 1"
pruef r2-ab     "-1.0000" "std.ml R2 wird NEGATIV, wenn die Vorhersage schlechter ist als der Mittelwert (SSres 4, SStot 2)"

# ── Entscheidungsbaum (#3031, #3056) ────────────────────────────────────
# Vorher: std.ml baute keinen Baum und sagte immer Klasse 0 (fuer eine der
# beiden Klassen zufaellig richtig), std.ml_full gab ein f64-Bitmuster als
# int64 zurueck (4662219572839972864). Gemessen wird jetzt der ABSTIEG, nicht
# nur ein Ergebnis: ein Vektor je Seite des Schnitts, dazu Tiefe und
# Blattzahl, die eine nicht gebaute Struktur nicht liefern kann.
pruef dt-pred0   "0" "std.ml Baum fuehrt (0|0) in das Blatt der Klasse 0"
pruef dt-pred1   "1" "std.ml Baum fuehrt (10|9) in das Blatt der Klasse 1 -- die andere Seite des Schnitts"
pruef dt-zwischen "0" "std.ml Baum fuehrt (0,5|0) nach links, also auf Klasse 0"
pruef dt-weit    "1" "std.ml Baum fuehrt (100|100) nach rechts, auch weit ausserhalb der Trainingsdaten"
pruef dt-score   "1.0000" "std.ml Baum trifft alle vier Trainingspunkte (vorher 0,5)"
pruef dt-tiefe   "2" "std.ml Baum ist zwei Ebenen tief: ein Schnitt, zwei Blaetter (vorher gab die Funktion den eingestellten Deckel zurueck)"
pruef dt-blaetter "2" "std.ml Baum hat zwei Blaetter (vorher ein festes 1)"
pruef dt-proba0  "1.0000" "std.ml Verteilung im Blatt von (0|0): Klasse 0 mit 1,0 (vorher ein Stub mit 0)"
pruef dt-proba1  "0.0000" "std.ml dasselbe Blatt gibt Klasse 1 die Wahrscheinlichkeit 0 -- die Gegenseite"
pruef dt3-score  "1.0000" "std.ml drei Klassen auf einem Merkmal werden alle getroffen"
pruef dt3-tiefe  "3" "std.ml drei Klassen brauchen zwei Schnitte, also drei Ebenen"
pruef dt3-blaetter "3" "std.ml drei Klassen ergeben drei Blaetter"
pruef dt3-mitte  "1" "std.ml der Vektor 5,0 landet in der mittleren Klasse -- ein Baum ohne Abstieg kann das nicht treffen"
pruef dt3-oben   "2" "std.ml der Vektor 10,0 landet in der oberen Klasse"
pruef dt-un-tiefe "1" "std.ml unteilbare Daten (alle Werte gleich) ergeben EIN Blatt, keinen Schnitt"
pruef dt-un-blaetter "1" "std.ml unteilbare Daten ergeben ein Blatt"
pruef dt-un-score "0.5000" "std.ml auf unteilbaren Daten trifft die Mehrheitsklasse die Haelfte -- der Baum erfindet keine Trennung"


echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
