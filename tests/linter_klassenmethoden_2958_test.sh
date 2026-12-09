#!/usr/bin/env bash
# tests/linter_klassenmethoden_2958_test.sh
#
# #2958 — Der Linter betrat keine Klassenmethode. Zwei unabhaengige Ursachen,
# beide aus der Fehlerklasse "eine Aufzaehlung ist unvollstaendig":
#
#   1. `Lint()` behandelte auf Modulebene genau LNK_IMPORT und LNK_FUNC_DECL.
#      Eine Typdeklaration wurde uebergangen, ihre Mitglieder nie besucht.
#      Gezaehlt ueber src/: 3545 Methoden gegen 780 freie Funktionen --
#      src/parser.lyx lintete "sauber", weil dort gar nichts geprueft wurde.
#
#   2. Die lokale Knotentabelle des Linters war an FUENF Stellen von der des
#      Parsers abgedriftet. Nachgemessen, nicht aus dem Issue uebernommen --
#      das Issue nannte eine Stelle und sagte, die uebrigen stimmten:
#        LNK_CLASS_DECL 7   -> Knoten 7 ist NK_FIELD_DECL; `type X = class`
#                              ergibt NK_TYPE_DECL (10), NK_CLASS_DECL (69)
#                              legt der Parser nie an
#        LNK_THROW      33  -> 33 ist NK_FINALLY, NK_THROW ist 34
#        LNK_CAST       62  -> 62 ist NK_TYPE_PARAM, NK_CAST ist 53
#        LNK_LABEL      70  -> 70 ist NK_IFACE_DECL; Lyx hat kein `goto`
#        LNK_GOTO       71  -> 71 ist NK_SUPER_CALL; dito
#
#   3. Dazu die Aufrufform: NK_CALL traegt im iv-Feld 0 (frei, Argumente in
#      c0), 1 (Methode, c0 = EMPFAENGER, Argumente in c1) oder 3 (super, c1).
#      Der Linter kannte nur Form 0 und las bei einem Methodenaufruf den
#      Empfaenger als Argumentliste.
#
# Gemessen wird die WIRKUNG: dieselbe Funktion einmal als Methode, einmal
# frei -- BEIDE muessen melden. Und zu jeder Meldung, die kommen muss, der
# Fall, in dem sie NICHT kommen darf: `self` ist kein unbenutzter Parameter,
# ein Feld ist keine lokale Variable, und eine nur als Methodenargument
# gelesene Variable ist gelesen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

lint() { ( ulimit -v 8000000; "$LYXC" "$1" --lint-only --std-path=. 2>&1 >/dev/null ); }

# ------------------------------------------------------- 1. Abstieg: Methode
cat > "$TMP/m.lyx" <<'LYX'
pub type K = class {
  a: int64;
  pub fn Tu(p: int64): int64 {
    var unbenutzt: int64 := 7;
    return p;
  }
};
fn main(): int64 { var k: K := new K(); PrintLn(k.Tu(1)); return 0; }
LYX
M="$(lint "$TMP/m.lyx")"
case "$M" in
  *":4: W001"*) ok "#2958.1 W001 in einer Klassenmethode (Zeile 4)" ;;
  *) no "#2958.1 Methode" "erwartet W001 in Zeile 4, bekommen: $(printf '%s' "$M" | grep -E 'W[0-9]{3}' || echo '(gar keine Warnung)')" ;;
esac

# Dieselbe Funktion frei -- die Gegenprobe, dass der Vergleich fair ist.
cat > "$TMP/f.lyx" <<'LYX'
fn Tu(p: int64): int64 {
  var unbenutzt: int64 := 7;
  return p;
}
fn main(): int64 { PrintLn(Tu(1)); return 0; }
LYX
F="$(lint "$TMP/f.lyx")"
case "$F" in
  *":2: W001"*) ok "#2958.1 dieselbe Funktion frei meldet ebenso" ;;
  *) no "#2958.1 frei" "$(printf '%s' "$F" | grep -E 'W[0-9]{3}' || echo '(gar keine Warnung)')" ;;
esac

# ---------------------------------- 2. Gegenseite: kein Rauschen an Klassen
# Eine Klasse OHNE Fundstelle darf schweigen. Ohne diese Haelfte waere der
# Test auch von "melde an jeder Methode irgendwas" erfuellt -- und die beiden
# naheliegenden Rauschquellen sind genau `self` (W002) und das Feld (W001).
cat > "$TMP/s.lyx" <<'LYX'
pub type S = class {
  wert: int64;
  pub fn Setz(v: int64) { self.wert := v; }
  pub fn Hol(): int64 { return self.wert; }
};
fn main(): int64 { var s: S := new S(); s.Setz(41); PrintLn(s.Hol() + 1); return 0; }
LYX
S="$(lint "$TMP/s.lyx")"
if printf '%s' "$S" | grep -qE 'W[0-9]{3}'; then
  no "#2958.2 saubere Klasse schweigt" "unerwartet: $(printf '%s' "$S" | grep -E 'W[0-9]{3}')"
else
  ok "#2958.2 saubere Klasse schweigt (kein self-W002, kein Feld-W001)"
fi

# ------------------------------------ 3. Aufrufform: Methodenargument gelesen
# `self.Hilf(m)` liest m. Bis 1.2.62B las der Linter bei einem Methodenaufruf
# den EMPFAENGER als Argumentliste und sah m nie -- die Hauptquelle der 294
# W001, die der Abstieg in src/parser.lyx zunaechst erzeugte.
cat > "$TMP/arg.lyx" <<'LYX'
pub type A = class {
  pub fn Hilf(x: int64): int64 { return x + 1; }
  pub fn Tu(p: int64): int64 {
    var m: int64 := p;
    return self.Hilf(m);
  }
};
fn main(): int64 { var a: A := new A(); PrintLn(a.Tu(1)); return 0; }
LYX
A="$(lint "$TMP/arg.lyx")"
if printf '%s' "$A" | grep -qE 'W00[19]'; then
  no "#2958.3 Methodenargument gilt als gelesen" "$(printf '%s' "$A" | grep -E 'W[0-9]{3}')"
else
  ok "#2958.3 Methodenargument gilt als gelesen"
fi

# Gegenseite: eine Variable, die WIRKLICH nur zugewiesen wird, muss weiter
# gemeldet werden -- sonst waere 3. auch von "markiere alles als gelesen"
# erfuellt, und genau diese Umgehung gab es bei W002 schon einmal (#2947).
cat > "$TMP/arg2.lyx" <<'LYX'
pub type B = class {
  pub fn Hilf(x: int64): int64 { return x + 1; }
  pub fn Tu(p: int64): int64 {
    var m: int64 := p;
    var tot: int64 := 5;
    return self.Hilf(m);
  }
};
fn main(): int64 { var b: B := new B(); PrintLn(b.Tu(1)); return 0; }
LYX
B="$(lint "$TMP/arg2.lyx")"
case "$B" in
  *":5: W001"*) ok "#2958.3 nur zugewiesene Variable wird weiter gemeldet" ;;
  *) no "#2958.3 Gegenseite" "erwartet W001 in Zeile 5, bekommen: $(printf '%s' "$B" | grep -E 'W[0-9]{3}' || echo '(keine)')" ;;
esac

# ---------------------------------------- 4. Cast als Leseform (LNK_CAST 53)
# `peek8((a as int64) + i)` ist in src/parser.lyx die haeufigste Leseform
# ueberhaupt. Mit LNK_CAST=62 wurde der Knoten nicht betreten und der
# Parameter galt als ungelesen.
cat > "$TMP/cast.lyx" <<'LYX'
fn Lies(a: pchar, al: int64): int64 {
  var i: int64 := 0;
  var summe: int64 := 0;
  while (i < al) { summe += peek8((a as int64) + i); i += 1; }
  return summe;
}
fn main(): int64 { PrintLn(Lies("AB", 2)); return 0; }
LYX
C="$(lint "$TMP/cast.lyx")"
if printf '%s' "$C" | grep -qE 'W00[12]'; then
  no "#2958.4 Cast ist eine Leseform" "$(printf '%s' "$C" | grep -E 'W[0-9]{3}')"
else
  ok "#2958.4 Cast ist eine Leseform (LNK_CAST == NK_CAST == 53)"
fi

# ------------------- 5. Waechter gegen erneutes Abdriften der Knotennummern
# Die Ursache war nicht eine falsche Zahl, sondern eine KOPIE der Tabelle.
# Dieser Vergleich macht jede kuenftige Abweichung rot, statt sie still
# wirken zu lassen: fuer jede `con LNK_X := n` im Linter muss `pub con NK_X`
# im Parser denselben Wert haben. Ein LNK_* ohne NK_* ist ebenfalls rot --
# genau so entstanden LNK_LABEL und LNK_GOTO.
DRIFT=0
while IFS=$'\t' read -r name wert; do
  pw="$(grep -oE "^pub con ${name}: *int64 *:= *[0-9]+" src/parser.lyx | grep -oE '[0-9]+$' | head -1)"
  if [ -z "$pw" ]; then
    echo "  LNK_${name#NK_}: kein NK-Gegenstueck im Parser"
    DRIFT=$((DRIFT+1))
  elif [ "$pw" != "$wert" ]; then
    echo "  $name: Linter $wert, Parser $pw"
    DRIFT=$((DRIFT+1))
  fi
done < <(grep -oE "^con LNK_[A-Z_0-9]+: *int64 *:= *[0-9]+" src/frontend/linter.lyx \
         | sed -E 's/^con LNK_([A-Z_0-9]+): *int64 *:= *([0-9]+)/NK_\1\t\2/')
if [ "$DRIFT" -eq 0 ]; then
  ok "#2958.5 Knotentabelle des Linters deckt sich mit der des Parsers"
else
  no "#2958.5 Knotentabelle" "$DRIFT Abweichung(en), siehe oben"
fi
# Gegenprobe am Waechter selbst: er muss ueberhaupt etwas verglichen haben.
ANZ="$(grep -cE "^con LNK_[A-Z_0-9]+: *int64 *:= *[0-9]+" src/frontend/linter.lyx)"
if [ "$ANZ" -ge 30 ]; then
  ok "#2958.5 Waechter hat $ANZ Knotennummern verglichen"
else
  no "#2958.5 Waechter greift" "nur $ANZ Knotennummern gefunden -- Muster passt nicht mehr"
fi

# --------------------------- 6. Wirkung am Bestand: parser.lyx ist nicht leer
# src/parser.lyx hat 163 Methoden und keine freie Funktion. Meldet der Linter
# dort nichts, greift der Abstieg nicht -- unabhaengig von allen Kunstfaellen
# oben. Geprueft wird eine Untergrenze, nicht eine Zahl: die Fundstellen im
# Bestand duerfen behoben werden, ohne diesen Test rot zu machen, aber
# "gar nichts" ist der alte Zustand.
P="$(lint src/parser.lyx | grep -cE 'W[0-9]{3}')"
if [ "$P" -ge 1 ]; then
  ok "#2958.6 src/parser.lyx (163 Methoden, 0 freie Funktionen) meldet $P Fundstelle(n)"
else
  no "#2958.6 Bestand" "src/parser.lyx meldet 0 -- der Abstieg greift nicht"
fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
