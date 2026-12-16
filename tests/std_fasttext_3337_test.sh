#!/usr/bin/env bash
# tests/std_fasttext_3337_test.sh — #3337: std.fasttext liefert eine Zufallszahl.
#
# FastTextClassify gab Random() % 10 zurueck (auch negative Klassen) und
# FastTextClassifyProb 0,5 + Random()*0,3; text_vec und label wurden nicht
# gelesen. Jetzt: Softmax ueber eine Klassenmatrix, Training per
# Softmax-Kreuzentropie. Gemessen wird die Klasse und die Wahrscheinlichkeit,
# nicht ein Wertebereich.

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

cat > "$TMP/ft.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.fasttext;

fn f(n: pchar, v: f64): void { Print(n); Print("="); PrintLn(FloatToStr(v, 6)); }
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }

fn arr2(a0: f64, a1: f64): int64 {
    var p: int64 := alloc(16);
    pokef64(p, a0);
    pokef64(p + 8, a1);
    return p;
}

fn main(): int64 {
    FastTextSetDimension(2);
    FastTextInitClassifier(2);

    // Kleiner, trennbarer Korpus: Klasse 0 nahe (1,0), Klasse 1 nahe (0,1)
    var x0: int64 := arr2(1.0, 0.0);
    var x1: int64 := arr2(0.9, 0.1);
    var x2: int64 := arr2(0.0, 1.0);
    var x3: int64 := arr2(0.1, 0.9);
    var e: int64 := 0;
    while (e < 60) {
        FastTextTrainClassifierStep(x0, 0, 0.5);
        FastTextTrainClassifierStep(x1, 0, 0.5);
        FastTextTrainClassifierStep(x2, 1, 0.5);
        FastTextTrainClassifierStep(x3, 1, 0.5);
        e += 1;
    }
    // Trainingspunkte und zwei nicht gesehene Punkte
    var t0: int64 := arr2(0.8, 0.2);
    var t1: int64 := arr2(0.2, 0.8);
    z("cls_x0", FastTextClassify(x0));
    z("cls_x1", FastTextClassify(x1));
    z("cls_x2", FastTextClassify(x2));
    z("cls_x3", FastTextClassify(x3));
    z("cls_t0", FastTextClassify(t0));
    z("cls_t1", FastTextClassify(t1));
    // Determinismus: gleicher Eingang, gleiche Antwort
    z("det_a", FastTextClassify(t0));
    z("det_b", FastTextClassify(t0));
    // Wahrscheinlichkeiten summieren sich zu 1
    f("sum_t0", FastTextClassifyProb(t0, 0) + FastTextClassifyProb(t0, 1));

    // Ein Schritt, von Hand gerechnet: W = 0 -> p = 0,5 je Klasse. Klasse 0
    // mit h = (1,0), lr = 1: W0 = (0,5, 0), W1 = (-0,5, 0), also
    // p0 = sigmoid(0,5 - (-0,5)) = sigmoid(1) = 0,731059 (python -I).
    FastTextInitClassifier(2);
    var hv: int64 := arr2(1.0, 0.0);
    z("one_rc", FastTextTrainClassifierStep(hv, 0, 1.0));
    f("one_p0", FastTextClassifyProb(hv, 0));
    // unbekannte Klasse: lautes -1
    z("bad_rc", FastTextTrainClassifierStep(hv, 5, 1.0));
    f("bad_p", FastTextClassifyProb(hv, 7));
    return 0;
}
LYX

( cd "$ROOT" && "$LYXC" "$TMP/ft.lyx" --std-path=. -o "$TMP/ft" ) >"$TMP/ft.build" 2>&1
if [ ! -x "$TMP/ft" ]; then
  no "Uebersetzung fehlgeschlagen (siehe $TMP/ft.build)"; tail -5 "$TMP/ft.build"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; timeout 120 "$TMP/ft" ) > "$TMP/p.out" 2>&1

pruef cls_x0  "0" "std.fasttext Klassifikation: Trainingspunkt (1,0) -> Klasse 0"
pruef cls_x1  "0" "std.fasttext Klassifikation: Trainingspunkt (0,9;0,1) -> Klasse 0"
pruef cls_x2  "1" "std.fasttext Klassifikation: Trainingspunkt (0,1) -> Klasse 1 (vorher Zufall)"
pruef cls_x3  "1" "std.fasttext Klassifikation: Trainingspunkt (0,1;0,9) -> Klasse 1"
pruef cls_t0  "0" "std.fasttext Klassifikation: nicht gesehener Punkt (0,8;0,2) -> Klasse 0"
pruef cls_t1  "1" "std.fasttext Klassifikation: nicht gesehener Punkt (0,2;0,8) -> Klasse 1"
pruef det_a   "0" "std.fasttext Klassifikation ist deterministisch (erster Aufruf)"
pruef det_b   "0" "std.fasttext Klassifikation ist deterministisch (zweiter Aufruf, gleicher Eingang)"
pruef sum_t0  "1.000000" "std.fasttext Wahrscheinlichkeiten summieren sich ueber die Klassen zu 1"
pruef one_rc  "0" "std.fasttext Trainingsschritt mit gueltiger Klasse: Rueckgabe 0"
pruef one_p0  "0.731059" "std.fasttext ein Schritt von Hand: p0 = sigmoid(1) = 0,731059 (python -I)"
pruef bad_rc  "-1" "std.fasttext Trainingsschritt mit unbekannter Klasse: -1 statt stillem Ueberspringen"
pruef bad_p   "-1.000000" "std.fasttext Wahrscheinlichkeit fuer unbekannte Klasse: -1"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
