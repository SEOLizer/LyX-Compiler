#!/usr/bin/env bash
# #2918 — @dal entlang des Aufrufgraphen; #2919 — Stapel-Kettensumme.
#
# Beide Attribute endeten an der ersten Funktionsgrenze: @dal war ein reiner
# Vermerk (Stufe geprueft, dann verworfen), @stack_limit hielt die Schranke nur
# gegen den EIGENEN Rahmen. Geprueft wird hier je Regel BEIDSEITIG — ein Test,
# der nur die Ablehnungen zeigt, waere auch von einer viel zu weiten Regel
# erfuellt (CLAUDE.md).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Uebersetzt die Quelle und legt Ausgabe in $TMP/ub.log, rc in $UBRC ab.
# Nicht ueber eine Kommandoersetzung: `UBRC=$?` waere dort in einer Subshell
# gesetzt und in der Elternshell unsichtbar.
uebersetze() {
  printf '%s\n' "$1" > "$TMP/p.lyx"
  rm -f "$TMP/p"
  "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" > "$TMP/ub.log" 2>&1
  UBRC=$?
}

weist_ab() { # name, quelltext, erwarteter meldungsteil
  uebersetze "$2"
  if [ -f "$TMP/p" ]; then
    echo "FAIL $1: uebersetzt trotzdem (rc=$UBRC)"; FAIL=$((FAIL+1)); return
  fi
  if grep -q "$3" "$TMP/ub.log"; then
    echo "PASS $1"; PASS=$((PASS+1))
  else
    echo "FAIL $1: falsche Meldung — $(grep -i error "$TMP/ub.log" | head -1)"; FAIL=$((FAIL+1))
  fi
}

nimmt_an() { # name, quelltext
  uebersetze "$2"
  if [ -f "$TMP/p" ] && [ "$UBRC" = "0" ]; then
    echo "PASS $1"; PASS=$((PASS+1))
  else
    echo "FAIL $1: abgewiesen (rc=$UBRC) — $(grep -i error "$TMP/ub.log" | head -1)"; FAIL=$((FAIL+1))
  fi
}

meldet_und_uebersetzt() { # name, quelltext, erwarteter warntext
  uebersetze "$2"
  if [ ! -f "$TMP/p" ]; then
    echo "FAIL $1: uebersetzt nicht — $(grep -i error "$TMP/ub.log" | head -1)"; FAIL=$((FAIL+1)); return
  fi
  if grep -q "$3" "$TMP/ub.log"; then
    echo "PASS $1"; PASS=$((PASS+1))
  else
    echo "FAIL $1: Warnung fehlt"; FAIL=$((FAIL+1))
  fi
}

echo "=== #2918: @dal entlang des Aufrufgraphen ==="

# --- Die Skala ist vollstaendig ------------------------------------------
# Ohne E heisst "kein Attribut" zugleich "nicht eingestuft" UND "keine
# Sicherheitsauswirkung". Nur eine ausgesprochene Stufe E ist rueckverfolgbar.
nimmt_an "DAL E ist eine gueltige Stufe" 'unit main;
@dal(E)
fn f(): int64 { return 0; }
@dal(E)
fn main(): int64 { return f(); }'

# Gegenprobe: die Erweiterung darf nicht jede Zeichenfolge durchlassen.
weist_ab "erfundene Stufe weiter abgewiesen" 'unit main;
@dal(Z)
fn f(): int64 { return 0; }
fn main(): int64 { return f(); }' "A, B, C, D oder E"

weist_ab "Kleinbuchstabe ist keine Stufe" 'unit main;
@dal(a)
fn f(): int64 { return 0; }
fn main(): int64 { return f(); }' "A, B, C, D oder E"

# --- Regel 1: Stufe A und B verlangen einen eingestuften Pfad ------------
weist_ab "A ruft Funktion ohne Einstufung" 'unit main;
fn ungeprueft(): int64 { return 7; }
@dal(A)
fn kritisch(): int64 { return ungeprueft(); }
fn main(): int64 { return kritisch(); }' "ruft eine Funktion ohne Einstufung"

weist_ab "B ruft Funktion ohne Einstufung" 'unit main;
fn ungeprueft(): int64 { return 7; }
@dal(B)
fn kritisch(): int64 { return ungeprueft(); }
fn main(): int64 { return kritisch(); }' "ruft eine Funktion ohne Einstufung"

# Die Meldung muss das ZIEL nennen — sonst ist in einer grossen Funktion nicht
# zu sehen, welcher Aufruf gemeint ist.
uebersetze 'unit main;
fn ungeprueft(): int64 { return 7; }
@dal(A)
fn kritisch(): int64 { return ungeprueft(); }
fn main(): int64 { return kritisch(); }'
if grep -q "Ziel: ungeprueft" "$TMP/ub.log"; then
  echo "PASS die Meldung nennt das Ziel"; PASS=$((PASS+1))
else
  echo "FAIL die Meldung nennt das Ziel: fehlt"; FAIL=$((FAIL+1))
fi

# Gegenprobe zu Regel 1: der Ausweg muss wirken, sonst ist die Regel eine
# Sackgasse und @dal(A) praktisch unbenutzbar.
nimmt_an "A ruft eingestuftes Ziel (Ausweg wirkt)" 'unit main;
@dal(A)
fn geprueft(): int64 { return 7; }
@dal(A)
fn kritisch(): int64 { return geprueft(); }
@dal(A)
fn main(): int64 { return kritisch(); }'

# Gegenprobe: unterhalb von B bleibt es eine Warnung. Waere es ueberall ein
# Fehler, braeuchte es keine Stufen.
meldet_und_uebersetzt "C ruft Ungeprueftes: Warnung, kein Fehler" 'unit main;
fn frei(): int64 { return 7; }
@dal(C)
fn mittel(): int64 { return frei(); }
fn main(): int64 { return mittel(); }' "nicht eingestufte Funktion frei"

meldet_und_uebersetzt "D ruft Ungeprueftes: Warnung, kein Fehler" 'unit main;
fn frei(): int64 { return 7; }
@dal(D)
fn niedrig(): int64 { return frei(); }
fn main(): int64 { return niedrig(); }' "nicht eingestufte Funktion frei"

# --- Regel 2: kein Ziel darf weniger streng eingestuft sein --------------
weist_ab "A ruft E" 'unit main;
@dal(E)
fn klein(): int64 { return 7; }
@dal(A)
fn kritisch(): int64 { return klein(); }
@dal(A)
fn main(): int64 { return kritisch(); }' "weniger streng eingestuft"

weist_ab "B ruft C" 'unit main;
@dal(C)
fn mittel(): int64 { return 7; }
@dal(B)
fn hoch(): int64 { return mittel(); }
@dal(B)
fn main(): int64 { return hoch(); }' "weniger streng eingestuft"

weist_ab "D ruft E" 'unit main;
@dal(E)
fn klein(): int64 { return 7; }
@dal(D)
fn niedrig(): int64 { return klein(); }
@dal(D)
fn main(): int64 { return niedrig(); }' "weniger streng eingestuft"

# Die Meldung muss BEIDE Stufen nennen, sonst ist die Richtung unklar.
uebersetze 'unit main;
@dal(E)
fn klein(): int64 { return 7; }
@dal(A)
fn kritisch(): int64 { return klein(); }
@dal(A)
fn main(): int64 { return kritisch(); }'
if grep -q "@dal(A) ruft @dal(E)" "$TMP/ub.log"; then
  echo "PASS die Meldung nennt beide Stufen"; PASS=$((PASS+1))
else
  echo "FAIL die Meldung nennt beide Stufen: $(grep -i error "$TMP/ub.log" | head -1)"; FAIL=$((FAIL+1))
fi

# Gegenprobe zu Regel 2 — die WICHTIGSTE Haelfte: in die strengere Richtung
# muss es erlaubt bleiben. Eine Regel, die auch das abweist, waere von jeder
# Messung "Aufruf wird gemeldet" ebenfalls erfuellt.
nimmt_an "B ruft A (strenger ist erlaubt)" 'unit main;
@dal(A)
fn streng(): int64 { return 7; }
@dal(B)
fn ruft(): int64 { return streng(); }
@dal(B)
fn main(): int64 { return ruft(); }'

nimmt_an "E ruft C (strenger ist erlaubt)" 'unit main;
@dal(C)
fn mittel(): int64 { return 7; }
@dal(E)
fn klein(): int64 { return mittel(); }
@dal(E)
fn main(): int64 { return klein(); }'

nimmt_an "gleiche Stufe ist erlaubt" 'unit main;
@dal(B)
fn eins(): int64 { return 7; }
@dal(B)
fn zwei(): int64 { return eins(); }
@dal(B)
fn main(): int64 { return zwei(); }'

# Gegenprobe: ohne jedes @dal darf die Pruefung gar nichts tun.
nimmt_an "ohne @dal bleibt alles unberuehrt" 'unit main;
fn a(): int64 { return 1; }
fn b(): int64 { return a(); }
fn main(): int64 { return b(); }'

echo "=== #2919: Stapel-Kettensumme ==="

# Der eigene Rahmen allein war schon geprueft (#1138). Neu ist die SUMME.
weist_ab "Kettensumme ueber der Schranke" 'unit main;
fn tief(): int64 {
  var a: int64; var b: int64; var c: int64; var d: int64;
  var e: int64; var f: int64; var g: int64; var h: int64;
  a := 1; b := 2; c := 3; d := 4; e := 5; f := 6; g := 7; h := 8;
  return a + b + c + d + e + f + g + h;
}
@stack_limit(64)
fn flach(): int64 { return tief(); }
fn main(): int64 { return flach(); }' "Aufrufkette belegt"

# Die Zahl muss stimmen, nicht nur die Meldung erscheinen: der eigene Rahmen
# von `flach` (16, Mindestgroesse) plus der von `tief` (112) sind 128, dazu je Aufruf
# Ruecksprungadresse und rbp (16, #3820): 160. Ohne
# diese Pruefung waere der Test auch von einer erfundenen Summe erfuellt.
uebersetze 'unit main;
fn tief(): int64 {
  var a: int64; var b: int64; var c: int64; var d: int64;
  var e: int64; var f: int64; var g: int64; var h: int64;
  a := 1; b := 2; c := 3; d := 4; e := 5; f := 6; g := 7; h := 8;
  return a + b + c + d + e + f + g + h;
}
@stack_limit(64)
fn flach(): int64 { return tief(); }
fn main(): int64 { return flach(); }'
if grep -q "Aufrufkette belegt 160 Byte" "$TMP/ub.log"; then
  echo "PASS die gemeldete Summe ist die gerechnete (16 + 112 + 2 * 16)"; PASS=$((PASS+1))
else
  echo "FAIL die gemeldete Summe ist die gerechnete: $(grep -i "Aufrufkette" "$TMP/ub.log" | head -1)"; FAIL=$((FAIL+1))
fi

# Gegenprobe: unter der Schranke bleibt es gruen. Sonst waere "jede Kette wird
# abgewiesen" von der Ablehnung oben nicht zu unterscheiden.
nimmt_an "Kettensumme unter der Schranke" 'unit main;
fn winzig(): int64 { var a: int64; a := 1; return a; }
@stack_limit(4096)
fn weit(): int64 { return winzig(); }
fn main(): int64 { return weit(); }'

# Gegenprobe: der eigene Rahmen wird weiterhin fuer sich geprueft (#1138).
weist_ab "eigener Rahmen weiterhin geprueft" 'unit main;
@stack_limit(16)
fn eigen(): int64 {
  var a: int64; var b: int64; var c: int64; var d: int64;
  var e: int64; var f: int64; var g: int64; var h: int64;
  a := 1; b := 2; c := 3; d := 4; e := 5; f := 6; g := 7; h := 8;
  return a + b + c + d + e + f + g + h;
}
fn main(): int64 { return eigen(); }' "der Rahmen belegt"

# Zwei Ebenen: die Summe zaehlt den ganzen Pfad, nicht nur den ersten Schritt.
weist_ab "Summe ueber zwei Ebenen" 'unit main;
fn c3(): int64 {
  var a: int64; var b: int64; var c: int64; var d: int64;
  a := 1; b := 2; c := 3; d := 4;
  return a + b + c + d;
}
fn c2(): int64 {
  var a: int64; var b: int64; var c: int64; var d: int64;
  a := 1; b := 2; c := 3; d := 4;
  return a + b + c + d + c3();
}
@stack_limit(64)
fn c1(): int64 { return c2(); }
fn main(): int64 { return c1(); }' "Aufrufkette belegt"

# Der laengste Pfad zaehlt, nicht die Gesamtmenge aller Gerufenen: zwei
# NEBENEINANDER gerufene kleine Funktionen duerfen die Schranke nicht
# zusammenrechnen (sie liegen nie gleichzeitig auf dem Stapel).
nimmt_an "nebenlaeufige Zweige werden nicht addiert" 'unit main;
fn z1(): int64 { var a: int64; var b: int64; a := 1; b := 2; return a + b; }
fn z2(): int64 { var a: int64; var b: int64; a := 1; b := 2; return a + b; }
@stack_limit(104)
fn ruft(): int64 { return z1() + z2(); }
fn main(): int64 { return ruft(); }'

# #1509: eine per Tiefenzaehler nachgewiesene Rekursion bleibt erlaubt. Ueber
# eine rekursive Kette ist keine Summe zu bilden; das wird BENANNT und nicht
# stillschweigend uebergangen.
# Die Form des Zaehlers ist woertlich die aus tests/sprache_z16_test.sh, die
# #1509 als Nachweis anerkennt -- eine eigene Schreibweise wuerde hier nur die
# Rekursionspruefung messen statt der Kettensumme.
meldet_und_uebersetzt "rekursive Kette wird benannt, nicht uebergangen" 'unit main;
@stack_limit(4096)
fn ParseExpr(depth: int64): int64 {
  if (depth > 64) { panic("Maximale Parse-Tiefe ueberschritten"); }
  if (depth >= 3) { return depth; }
  return ParseExpr(depth + 1);
}
fn main(): int64 { return ParseExpr(0); }' "Kettensumme wird nicht gebildet"

echo ""
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
