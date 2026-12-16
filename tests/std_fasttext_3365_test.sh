#!/usr/bin/env bash
# tests/std_fasttext_3365_test.sh — #3365: Rest aus #3337/#3343, Wert gegen python3 -I gemessen.
#   FastTextSaveModel/Load   die Klassenmatrix geht mit: gleiche Klasse und gleiche Wahrscheinlichkeit
#                            nach Speichern, Freigeben, Laden; Modell ohne Klassifikator laedt wie
#                            vorher (Klasse -1)
#   FastTextTrainCBOWStep    word2vec-Rechnung: Ziel/Negativ-Ausgabe UND die Kontextwoerter aendern
#                            sich, Nicht-Kontextwoerter nicht (mit python3 -I gerechnet)
#   FastTextSgnsUpdate       exakter Update-Wert (positiv und negativ), beide Seiten
#   LogisticRegressionFitDataFrame  gegen Referenz: Wiederholung der Gradientenschritte in python
#                            (trennbar, 200 Epochen) und Newton-MLE (nicht trennbar, 2000 Epochen)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
h() { grep -m1 "^$1=" "$TMP/p.out" | cut -d= -f2-; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

cat > "$TMP/ft.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.fasttext;
import std.ml_full;

fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 6)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }
fn arr2(a0: f64, a1: f64): int64 {
    var p: int64 := alloc(16);
    pokef64(p, a0); pokef64(p + 8, a1);
    return p;
}
fn setv(p: int64, a0: f64, a1: f64): void { pokef64(p, a0); pokef64(p + 8, a1); }
fn pv(n: pchar, p: int64): void {
    Print(n); Print("="); Print(FloatToStr(peekf64(p), 6)); Print(" "); PrintLn(FloatToStr(peekf64(p + 8), 6));
}
fn arr8(a0: f64, a1: f64, a2: f64, a3: f64, a4: f64, a5: f64, a6: f64, a7: f64): int64 {
    var p: int64 := alloc(64);
    pokef64(p, a0); pokef64(p + 8, a1); pokef64(p + 16, a2); pokef64(p + 24, a3);
    pokef64(p + 32, a4); pokef64(p + 40, a5); pokef64(p + 48, a6); pokef64(p + 56, a7);
    return p;
}
fn mkDf(nameA: pchar, arrA: int64, nameB: pchar, arrB: int64, n: int64): int64 {
    var cols: int64 := alloc(32);
    var serA: int64 := alloc(40);
    var serB: int64 := alloc(40);
    poke64(serA, arrA); poke64(serB, arrB);
    poke64(cols, nameA as int64); poke64(cols + 8, serA);
    poke64(cols + 16, nameB as int64); poke64(cols + 24, serB);
    var df: int64 := alloc(64);
    poke64(df, cols); poke64(df + 8, 2); poke64(df + 16, n);
    return df;
}

fn main(): int64 {
    // ---- Save/Load mit Klassifikator (Dateien im Arbeitsverzeichnis) ----
    FastTextSetDimension(2);
    FastTextInitVocabFromText("a b c a b"c);
    FastTextInitClassifier(3);
    var x0: int64 := arr2(1.0, 0.0);
    var x1: int64 := arr2(0.0, 1.0);
    var x2: int64 := arr2(-1.0, -1.0);
    var e: int64 := 0;
    while (e < 50) {
        FastTextTrainClassifierStep(x0, 0, 0.5);
        FastTextTrainClassifierStep(x1, 1, 0.5);
        FastTextTrainClassifierStep(x2, 2, 0.5);
        e += 1;
    }
    setv(FastTextGetEmbeddingAt(1), 0.25, -0.5);
    f("pre_p0", FastTextClassifyProb(x0, 0));
    f("pre_p1", FastTextClassifyProb(x1, 1));
    f("pre_p2", FastTextClassifyProb(x2, 2));
    z("pre_c0", FastTextClassify(x0)); z("pre_c1", FastTextClassify(x1)); z("pre_c2", FastTextClassify(x2));
    z("save_rc", FastTextSaveModel("m3365.bin"c));
    FastTextFree();
    f("gone_p0", FastTextClassifyProb(x0, 0));      // ohne Modell: -1
    FastTextSetDimension(2);
    z("load_rc", FastTextLoad("m3365.bin"c));
    f("post_p0", FastTextClassifyProb(x0, 0));
    f("post_p1", FastTextClassifyProb(x1, 1));
    f("post_p2", FastTextClassifyProb(x2, 2));
    z("post_c0", FastTextClassify(x0)); z("post_c1", FastTextClassify(x1)); z("post_c2", FastTextClassify(x2));
    pv("post_emb_b", FastTextGetEmbeddingAt(1));
    // Modell OHNE Klassifikator: Datei wie vor #3365, Klasse -1
    FastTextFree();
    FastTextSetDimension(2);
    FastTextInitVocabFromText("a b c a b"c);
    z("save2_rc", FastTextSaveModel("m3365b.bin"c));
    FastTextFree();
    FastTextSetDimension(2);
    z("load2_rc", FastTextLoad("m3365b.bin"c));
    z("post2_c", FastTextClassify(x0));
    FastTextFree();

    // ---- CBOW-Schritt ---------------------------------------------------
    FastTextSetDimension(2);
    FastTextInitVocabFromText("a b c d"c);
    setv(FastTextGetEmbeddingAt(0), 0.1, 0.2);  setv(FastTextGetOutputAt(0), 0.4, 0.1);
    setv(FastTextGetEmbeddingAt(1), 0.3, -0.1); setv(FastTextGetOutputAt(1), -0.2, 0.3);
    setv(FastTextGetEmbeddingAt(2), 0.0, 0.5);  setv(FastTextGetOutputAt(2), 0.5, 0.5);
    setv(FastTextGetEmbeddingAt(3), 0.2, 0.2);  setv(FastTextGetOutputAt(3), 0.1, -0.3);
    var ctx: int64 := alloc(16);
    poke64(ctx, 0); poke64(ctx + 8, 1);
    z("cbow_rc", FastTextTrainCBOWStep(ctx, 2, 2, 3, 0.1));
    pv("cbow_emb_a", FastTextGetEmbeddingAt(0)); pv("cbow_emb_b", FastTextGetEmbeddingAt(1));
    pv("cbow_emb_c", FastTextGetEmbeddingAt(2)); pv("cbow_emb_d", FastTextGetEmbeddingAt(3));
    pv("cbow_out_a", FastTextGetOutputAt(0));    pv("cbow_out_b", FastTextGetOutputAt(1));
    pv("cbow_out_c", FastTextGetOutputAt(2));    pv("cbow_out_d", FastTextGetOutputAt(3));
    z("cbow_bad_ctx", FastTextTrainCBOWStep(ctx, 0, 2, 3, 0.1));
    poke64(ctx, 9);
    z("cbow_bad_idx", FastTextTrainCBOWStep(ctx, 2, 2, 3, 0.1));
    poke64(ctx, 0);
    z("cbow_bad_neg", FastTextTrainCBOWStep(ctx, 2, 2, 9, 0.1));

    // ---- SGNS exakt -----------------------------------------------------
    setv(FastTextGetEmbeddingAt(0), 0.6, 0.8);  setv(FastTextGetOutputAt(1), 0.5, -0.25);
    FastTextSgnsUpdate(0, 1, 0.0, 0.2);
    pv("sgns_neg_v", FastTextGetEmbeddingAt(0)); pv("sgns_neg_u", FastTextGetOutputAt(1));
    setv(FastTextGetEmbeddingAt(0), 0.6, 0.8);  setv(FastTextGetOutputAt(1), 0.5, -0.25);
    FastTextSgnsUpdate(0, 1, 1.0, 0.2);
    pv("sgns_pos_v", FastTextGetEmbeddingAt(0)); pv("sgns_pos_u", FastTextGetOutputAt(1));
    FastTextFree();

    // ---- Logistische Regression gegen Referenz ---------------------------
    var xs: int64 := arr8(0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0);
    var yb: int64 := arr8(0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0);
    var dfA: int64 := mkDf("x"c, xs, "y"c, yb, 8);
    LogisticRegressionInit();
    z("lg1_rc", LogisticRegressionFitDataFrame(dfA, "x"c as int64, "y"c as int64, 0.5, 200));
    f("lg1_w", LogisticRegressionWeight()); f("lg1_b", LogisticRegressionBias());
    f("lg1_loss", LogisticRegressionLoss()); f("lg1_acc", LogisticRegressionAccuracy());
    var xs2: int64 := arr8(-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5, 2.0);
    var y2: int64 := arr8(0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 1.0);
    var dfB: int64 := mkDf("y"c, y2, "x"c, xs2, 8);     // Spalten vertauscht: Namen entscheiden
    LogisticRegressionInit();
    z("lg2_rc", LogisticRegressionFitDataFrame(dfB, "x"c as int64, "y"c as int64, 0.5, 2000));
    f("lg2_w", LogisticRegressionWeight()); f("lg2_b", LogisticRegressionBias());
    f("lg2_loss", LogisticRegressionLoss()); f("lg2_acc", LogisticRegressionAccuracy());
    return 0;
}
LYX
( cd "$ROOT" && ( ulimit -v 4000000; "$LYXC" "$TMP/ft.lyx" --std-path=. -o "$TMP/ft" ) ) >"$TMP/ft.build" 2>&1
if [ ! -x "$TMP/ft" ]; then
  no "Uebersetzung fehlgeschlagen"; grep -i error "$TMP/ft.build" | head -5
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( cd "$TMP" && ulimit -v 4000000 && timeout 120 "$TMP/ft" ) > "$TMP/p.out" 2>&1

[ "$(h save_rc)" = 0 ] && [ "$(h load_rc)" = 0 ] && ok "Save und Load melden 0" || no "Save/Load rc: $(h save_rc) $(h load_rc)"
[ "$(h gone_p0)" = "-1.000000" ] && ok "nach FastTextFree: kein Klassifikator (-1)" || no "gone_p0 '$(h gone_p0)'"
for k in p0 p1 p2; do
  pre="$(h pre_$k)"; post="$(h post_$k)"
  if [ -n "$pre" ] && [ "$pre" != "-1.000000" ] && [ "$pre" = "$post" ]; then ok "Wahrscheinlichkeit $k nach Laden gleich wie vorher ($post)"
  else no "$k: vorher '$pre' nachher '$post'"; fi
done
[ "$(h pre_c0)$(h pre_c1)$(h pre_c2)" = "012" ] && [ "$(h post_c0)$(h post_c1)$(h post_c2)" = "012" ] && ok "Klassen 0,1,2 vor und nach dem Laden" || no "Klassen: $(h pre_c0)$(h pre_c1)$(h pre_c2) / $(h post_c0)$(h post_c1)$(h post_c2)"
pruef post_emb_b "0.250000 -0.500000" "Einbettung des Wortes b ueberlebt Save/Load"
pruef save2_rc 0 "Modell ohne Klassifikator: Save 0"
pruef load2_rc 0 "Modell ohne Klassifikator: Load 0 (Format ohne Anhang bleibt lesbar)"
pruef post2_c -1 "Modell ohne Klassifikator: Klasse -1 (kein erfundener Klassifikator)"

pruef cbow_rc 0 "CBOW-Schritt: 0"
pruef cbow_emb_a "0.118427 0.238477" "CBOW: Kontextwort a lernt (python -I)"
pruef cbow_emb_b "0.318427 -0.061523" "CBOW: Kontextwort b lernt (python -I)"
pruef cbow_emb_c "0.000000 0.500000" "CBOW: Zielwort-Einbettung bleibt (kein Kontextwort)"
pruef cbow_emb_d "0.200000 0.200000" "CBOW: Negativ-Einbettung bleibt"
pruef cbow_out_a "0.400000 0.100000" "CBOW: Ausgabevektor eines Kontextworts bleibt"
pruef cbow_out_b "-0.200000 0.300000" "CBOW: Ausgabevektor b bleibt"
pruef cbow_out_c "0.509376 0.502344" "CBOW: Ausgabevektor des Ziels (python -I)"
pruef cbow_out_d "0.089975 -0.302506" "CBOW: Ausgabevektor des Negativ-Worts (python -I)"
pruef cbow_bad_ctx -1 "CBOW: leerer Kontext -> -1"
pruef cbow_bad_idx -1 "CBOW: Kontextindex ausserhalb -> -1"
pruef cbow_bad_neg -1 "CBOW: Negativindex ausserhalb -> -1"

pruef sgns_neg_v "0.547502 0.826249" "SGNS negativ: Eingabevektor (python -I)"
pruef sgns_neg_u "0.437002 -0.333997" "SGNS negativ: Ausgabevektor (python -I)"
pruef sgns_pos_v "0.647502 0.776249" "SGNS positiv: Eingabevektor (python -I)"
pruef sgns_pos_u "0.557002 -0.173997" "SGNS positiv: Ausgabevektor (python -I)"

pruef lg1_rc 0 "Logistic (trennbar, 200 Epochen): 0"
pruef lg1_w "1.604882" "Logistic trennbar 200 Epochen: Gewicht gegen Wiederholung in python"
pruef lg1_b "-5.323559" "Logistic trennbar 200 Epochen: Achsenabschnitt"
pruef lg1_loss "0.027506" "Logistic trennbar 200 Epochen: Verlust (mittlere quadr. Abweichung)"
pruef lg1_acc "1.000000" "Logistic trennbar 200 Epochen: Genauigkeit 1"
pruef lg2_rc 0 "Logistic (nicht trennbar, Spalten vertauscht): 0"
pruef lg2_w "1.188169" "Logistic nicht trennbar: Gewicht = Newton-MLE 1,188169"
pruef lg2_b "-0.297042" "Logistic nicht trennbar: Achsenabschnitt = Newton-MLE -0,297042"
pruef lg2_loss "0.182753" "Logistic nicht trennbar: Verlust"
pruef lg2_acc "0.750000" "Logistic nicht trennbar: Genauigkeit 0,75"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
