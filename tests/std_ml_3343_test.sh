#!/usr/bin/env bash
# tests/std_ml_3343_test.sh — #3343: std.ml / std.ml_full rechneten nicht mit
# ihren Daten (R2 aus der Konstante 1 - loss, FitDataFrame mit fester Spalte 0
# und 1, PointCount als return 0, NBLog als Stueckwerk-Naeherung, KMeansFit2
# ohne Datenzugriff, TrainTestSplit nur nach Paritaet).
#
# Jede Pruefung misst eine WIRKUNG gegen einen Wert, der mit python3 -I
# gegengerechnet wurde (Erwartungen unten). Vor dem Fix sind die R2-Werte, die
# Spaltenreihenfolge, NBLog(0,25) und die Split-Anteile rot.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
h() { grep -m1 "^$1=" "$TMP/p.out" | cut -d= -f2-; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

# ── Programm A: std.ml_full (Regression, DataFrame, NBLog) ───────────────────
cat > "$TMP/regr.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.math;
import std.ml_full;

fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 6)); }
fn f12(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 12)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }

fn arr8(a0: f64, a1: f64, a2: f64, a3: f64, a4: f64, a5: f64, a6: f64, a7: f64): int64 {
    var p: int64 := alloc(64);
    pokef64(p, a0); pokef64(p + 8, a1); pokef64(p + 16, a2); pokef64(p + 24, a3);
    pokef64(p + 32, a4); pokef64(p + 40, a5); pokef64(p + 48, a6); pokef64(p + 56, a7);
    return p;
}

// R2 ueber zwei Arrays aus arr8
fn r2of(xs: int64, ys: int64): f64 {
    return LinearRegressionR2(
        peekf64(xs), peekf64(xs + 8), peekf64(xs + 16), peekf64(xs + 24),
        peekf64(xs + 32), peekf64(xs + 40), peekf64(xs + 48), peekf64(xs + 56),
        peekf64(ys), peekf64(ys + 8), peekf64(ys + 16), peekf64(ys + 24),
        peekf64(ys + 32), peekf64(ys + 40), peekf64(ys + 48), peekf64(ys + 56));
}

// DataFrame-Huelle nach data/core.lyx: columns@0, colCount@8, rowCount@16;
// Spalte = Name@0, Series@8 (16 Byte); Series: data@0.
fn mkDf(nameA: pchar, arrA: int64, nameB: pchar, arrB: int64, n: int64): int64 {
    var cols: int64 := alloc(32);
    var serA: int64 := alloc(40);
    var serB: int64 := alloc(40);
    poke64(serA, arrA);
    poke64(serB, arrB);
    poke64(cols, nameA as int64);
    poke64(cols + 8, serA);
    poke64(cols + 16, nameB as int64);
    poke64(cols + 24, serB);
    var df: int64 := alloc(64);
    poke64(df, cols);
    poke64(df + 8, 2);
    poke64(df + 16, n);
    return df;
}

fn main(): int64 {
    var xs: int64 := arr8(0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0);
    var y1: int64 := arr8(1.0, 3.0, 2.0, 5.0, 4.0, 7.0, 6.0, 9.0);
    var yl: int64 := arr8(1.0, 3.0, 5.0, 7.0, 9.0, 11.0, 13.0, 15.0);
    var y2: int64 := arr8(0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0);
    var yc: int64 := arr8(5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0);

    // Exakte Gerade y = 2x + 1: Steigung, Achsenabschnitt, R2 = 1
    LinearRegressionFit(0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0,
                        1.0, 3.0, 5.0, 7.0, 9.0, 11.0, 13.0, 15.0, 0.01, 1);
    f("gerade_w", LinearRegressionWeight());
    f("gerade_b", LinearRegressionBias());
    f("gerade_r2", r2of(xs, yl));
    // konstante Reihe: SStot = 0 -> 0 (Konvention)
    f("konst_r2", r2of(xs, yc));
    // zweite Reihe mit demselben x, Modell 2x+1 -> R2 = -301 (python -I)
    f("y2_r2", r2of(xs, y2));

    // OLS auf y1 (python -I: w=1,011905 b=1,083333 R2=0,862275)
    LinearRegressionFit(0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0,
                        1.0, 3.0, 2.0, 5.0, 4.0, 7.0, 6.0, 9.0, 0.01, 1);
    f("y1_r2", r2of(xs, y1));

    // DataFrame: Reihenfolge x,y und y,x muss dasselbe Modell liefern
    var dfA: int64 := mkDf("x"c, xs, "y"c, y1, 8);
    z("dfA_rc", LinearRegressionFitDataFrame(dfA, "x"c as int64, "y"c as int64));
    f("dfA_w", LinearRegressionWeight());
    f("dfA_b", LinearRegressionBias());
    f("dfA_r2", r2of(xs, y1));
    z("dfA_n", LinearRegressionDataPointCount());

    var dfB: int64 := mkDf("y"c, y1, "x"c, xs, 8);
    z("dfB_rc", LinearRegressionFitDataFrame(dfB, "x"c as int64, "y"c as int64));
    f("dfB_w", LinearRegressionWeight());
    f("dfB_b", LinearRegressionBias());

    // unbekannter Spaltenname: -1, kein stiller Ersatz
    z("dfMiss_rc", LinearRegressionFitDataFrame(dfA, "z"c as int64, "y"c as int64));

    // Logistische Regression: Reihenfolge ebenfalls egal
    var yb: int64 := arr8(0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0);
    var dbA: int64 := mkDf("x"c, xs, "y"c, yb, 8);
    var dbB: int64 := mkDf("y"c, yb, "x"c, xs, 8);
    LogisticRegressionInit();   // Zustand ist global: jeder Fit beginnt beim Startwert
    z("lgA_rc", LogisticRegressionFitDataFrame(dbA, "x"c as int64, "y"c as int64, 0.5, 200));
    f("lgA_w", LogisticRegressionWeight());
    LogisticRegressionInit();
    z("lgB_rc",LogisticRegressionFitDataFrame(dbB, "x"c as int64, "y"c as int64, 0.5, 200));
    f("lgB_w", LogisticRegressionWeight());
    z("lgMiss_rc", LogisticRegressionFitDataFrame(dbA, "z"c as int64, "y"c as int64, 0.5, 200));

    // NBLog = ln fuer x > 0; x <= 0 bleibt bei -100
    f12("nblog_025", NBLog(0.25));
    f12("logf_025", LogF64(0.25));
    f12("nblog_e", NBLog(2.718281828459045));
    f12("nblog_0", NBLog(0.0));
    return 0;
}
LYX

# ── Programm B: std.ml (KMeansFit2, TrainTestSplit) ──────────────────────────
cat > "$TMP/ml.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.ml;

fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 6)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }

fn main(): int64 {
    // Zwei klar getrennte Gruppen 1,2,3 und 9,10,11 (Mittel 2 und 10)
    var a: int64 := alloc(48);
    pokef64(a, 1.0); pokef64(a + 8, 2.0); pokef64(a + 16, 3.0);
    pokef64(a + 24, 9.0); pokef64(a + 32, 10.0); pokef64(a + 40, 11.0);
    KMeansFit2(a, 6, 10);
    f("km1_c0", KMeansCentroid0());
    f("km1_c1", KMeansCentroid1());
    z("km1_lo", KMeansPredict(2.5));
    z("km1_hi", KMeansPredict(9.5));

    // Andere Daten, andere Zentroide (20,21,22 und 30,31,32 -> 21 und 31)
    var b: int64 := alloc(48);
    pokef64(b, 20.0); pokef64(b + 8, 21.0); pokef64(b + 16, 22.0);
    pokef64(b + 24, 30.0); pokef64(b + 32, 31.0); pokef64(b + 40, 32.0);
    KMeansFit2(b, 6, 10);
    f("km2_c0", KMeansCentroid0());
    f("km2_c1", KMeansCentroid1());

    // Aufteilung 10 Zeilen, Testanteil 0,3 -> 7 Training (0), 3 Test (1)
    z("tts0", TrainTestSplit(0, 10, 0.3));
    z("tts1", TrainTestSplit(1, 10, 0.3));
    z("tts2", TrainTestSplit(2, 10, 0.3));
    z("tts3", TrainTestSplit(3, 10, 0.3));
    z("tts4", TrainTestSplit(4, 10, 0.3));
    z("tts5", TrainTestSplit(5, 10, 0.3));
    z("tts6", TrainTestSplit(6, 10, 0.3));
    z("tts7", TrainTestSplit(7, 10, 0.3));
    z("tts8", TrainTestSplit(8, 10, 0.3));
    z("tts9", TrainTestSplit(9, 10, 0.3));
    z("tts_ratio0", TrainTestSplit(0, 10, 0.0));
    z("tts_out", TrainTestSplit(10, 10, 0.3));
    return 0;
}
LYX

for teil in regr ml; do
  ( cd "$ROOT" && "$LYXC" "$TMP/$teil.lyx" --std-path=. -o "$TMP/$teil" ) >"$TMP/$teil.build" 2>&1
  if [ ! -x "$TMP/$teil" ]; then
    no "$teil: Uebersetzung fehlgeschlagen (siehe $TMP/$teil.build)"; tail -5 "$TMP/$teil.build"
    echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
  ( ulimit -v 4000000; timeout 120 "$TMP/$teil" ) >> "$TMP/p.out" 2>&1
done

# Erwartungen: python3 -I (siehe Kommentar oben); Lyx-Ausgabe mit 6 bzw. 12 Nachkommastellen
pruef gerade_w   "2.000000"        "std.ml_full: exakte Gerade liefert Steigung 2 (vorher Steigung 2,285714 aus sum_y/sum_x)"
pruef gerade_b   "1.000000"        "std.ml_full: exakte Gerade liefert Achsenabschnitt 1 (vorher 0)"
pruef gerade_r2  "1.000000"        "std.ml_full: R2 einer exakten Geraden ist 1"
pruef konst_r2   "0.000000"        "std.ml_full: R2 einer konstanten Reihe ist 0 (SStot = 0, Konvention)"
pruef y2_r2      "-301.000000"     "std.ml_full: R2 mit fremder zweiter Reihe = -301 (vorher 0,571429 fuer alle Reihen)"
pruef y1_r2      "0.862275"        "std.ml_full: R2 der OLS-Gerade auf y1 = 0,862275 (python -I)"
pruef dfA_rc     "0"               "std.ml_full FitDataFrame (x,y): Rueckgabe 0"
pruef dfA_w      "1.011905"        "std.ml_full FitDataFrame (x,y): Steigung 1,011905 (python -I)"
pruef dfA_b      "1.083333"        "std.ml_full FitDataFrame (x,y): Achsenabschnitt 1,083333 (python -I)"
pruef dfA_r2     "0.862275"        "std.ml_full FitDataFrame (x,y): R2 0,862275 (python -I)"
pruef dfA_n      "8"               "std.ml_full DataPointCount gibt die Zahl der Punkte des Fits zurueck (vorher 0)"
pruef dfB_rc     "0"               "std.ml_full FitDataFrame (y,x): Rueckgabe 0"
pruef dfB_w      "1.011905"        "std.ml_full FitDataFrame mit vertauschten Spalten: dasselbe Modell (Steigung)"
pruef dfB_b      "1.083333"        "std.ml_full FitDataFrame mit vertauschten Spalten: dasselbe Modell (Achsenabschnitt)"
pruef dfMiss_rc  "-1"              "std.ml_full FitDataFrame: unbekannter Spaltenname -> -1 statt Spalte 0"
pruef lgB_rc     "0"               "std.ml_full LogisticRegressionFitDataFrame (y,x): Rueckgabe 0"
pruef lgMiss_rc  "-1"              "std.ml_full LogisticRegressionFitDataFrame: unbekannter Name -> -1"
pruef nblog_025  "-1.386294361120" "std.ml_full NBLog(0,25) = ln(0,25) = -1,386294361120 (vorher -1,386000)"
pruef logf_025   "-1.386294361120" "std.math LogF64(0,25) als Referenz"
pruef nblog_e    "1.000000000000"  "std.ml_full NBLog(e) = 1 (vorher 0, Stueckwerk auf (0,1])"
pruef nblog_0    "-100.000000000000" "std.ml_full NBLog(0) = -100 (dokumentierte Untergrenze, kein -inf)"
pruef km1_c0     "2.000000"        "std.ml KMeansFit2 trennt {1,2,3}: Zentroid 2 (Mittel)"
pruef km1_c1     "10.000000"       "std.ml KMeansFit2 trennt {9,10,11}: Zentroid 10 (Mittel)"
pruef km1_lo     "0"               "std.ml KMeansPredict(2,5) -> Gruppe 0"
pruef km1_hi     "1"               "std.ml KMeansPredict(9,5) -> Gruppe 1"
pruef km2_c0     "21.000000"       "std.ml KMeansFit2 hängt von den Daten ab: zweite Gruppe 20,21,22 -> 21 (vorher sortierte x0/x1)"
pruef km2_c1     "31.000000"       "std.ml KMeansFit2 zweite Gruppe 30,31,32 -> 31"
pruef tts0       "0"               "std.ml TrainTestSplit: Zeile 0 ist Training"
pruef tts6       "0"               "std.ml TrainTestSplit: Zeile 6 ist Training (letzte Trainingszeile bei 7 Trainingszeilen)"
pruef tts7       "1"               "std.ml TrainTestSplit: Zeile 7 ist Test"
pruef tts8       "1"               "std.ml TrainTestSplit: Zeile 8 ist Test"
pruef tts9       "1"               "std.ml TrainTestSplit: Zeile 9 ist Test"
pruef tts_ratio0 "-1"              "std.ml TrainTestSplit: Testanteil 0 ist ungueltig -> -1"
pruef tts_out    "-1"              "std.ml TrainTestSplit: Zeile ausserhalb 0..n-1 -> -1"

# Logistisch: Gewicht je Spaltenreihenfolge gleich, und nicht Null (sonst waere
# die Gleichheit ein leerer Befund)
if [ "$(h lgA_w)" = "$(h lgB_w)" ] && [ -n "$(h lgA_w)" ] && [ "$(h lgA_w)" != "0.000000" ]; then
  ok "std.ml_full LogisticRegressionFitDataFrame: Gewicht $(h lgA_w) bei beiden Spaltenreihenfolgen"
else
  no "std.ml_full LogisticRegressionFitDataFrame: Gewichte weichen ab ('$(h lgA_w)' vs '$(h lgB_w)')"
fi

# Partition: 7 Training + 3 Test = 10, disjunkt und vollstaendig
trn=0; tst=0
for i in 0 1 2 3 4 5 6 7 8 9; do
  v="$(h "tts$i")"
  if [ "$v" = "0" ]; then trn=$((trn+1)); elif [ "$v" = "1" ]; then tst=$((tst+1)); fi
done
if [ "$trn" -eq 7 ] && [ "$tst" -eq 3 ]; then ok "std.ml TrainTestSplit: Partition 7 + 3 = 10, disjunkt, vollstaendig"; else no "Partition: $trn Training, $tst Test (erwartet 7/3)"; fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
