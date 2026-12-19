#!/usr/bin/env bash
# tests/version_consistency_test.sh — alle lebenden Versionsangaben nennen
# dieselbe Version.
#
# Die Version steht an SECHS Stellen, und keine davon leitet sich aus einer
# anderen ab: Makefile (traegt auch den .deb-Namen), README-Badge, vier Strings
# in src/lyxc.lyx (--version, --help, Bootstrap-Zeile, Copyright-Banner), der
# Kopf von docs/ebnf.md, die .TH-Kopfzeile von man/lyxc.1 (#1766 — sie fehlte
# hier, und tools/next_version.sh zog sie nicht mit; gemerkt hat es erst
# tests/manpage_test.sh, also `make test` nach jedem Bump) und das Feld
# `Version:` in lyx-compiler/DEBIAN/control. Von Hand gepflegt laufen die
# auseinander — docs/ebnf.md stand beim Bump auf 1.0.12A noch auf 1.0.11C, zwei
# Versionen hinter dem Compiler.
#
# DEBIAN/control kam als sechste dazu, weil es die einzige Stelle war, die
# WEDER tools/next_version.sh bumpt NOCH hier geprueft wurde: es wird von
# tools/make_deb.sh beim Paketbau gesetzt und driftet deshalb zwischen zwei
# Paketbauten still weg. Gemessen am 2026-09-04: Repo bei 1.1.18A, control
# noch bei 1.1.15A — drei Versionen zurueck, ohne dass irgendetwas rot wurde.
# Eine Stelle, die niemand prueft, ist derselbe Verfall wie ein Test, der an
# keinem Ziel haengt.
#
# Der Compiler selbst kann das nicht melden: er kennt nur die Strings, die in
# ihm stecken. Ein Badge, der eine andere Version zeigt als das Binary, faellt
# sonst erst jemandem auf, der beides nebeneinander haelt.
#
# HISTORISCHE Angaben sind ausdruecklich nicht gemeint. Saetze wie „bis 1.0.11D
# war das so" beschreiben einen Zeitpunkt; sie bleiben stehen und werden hier
# nicht geprueft. Deshalb wird an den fuenf BEKANNTEN Stellen nachgesehen und
# nicht nach jedem Vorkommen der Zeichenkette gesucht — in man/lyxc.1 also nur
# in der .TH-Zeile, nicht im Kommentar darueber, der den Pruefstand nennt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

want=$(sed -n 's/^VERSION  *:= *\([0-9A-Za-z.]*\).*/\1/p' "$ROOT/Makefile" | head -1)
if [ -z "$want" ]; then
  echo "FAIL Makefile: VERSION nicht gefunden"
  exit 1
fi
echo "Sollversion (Makefile): $want"

# Schema pruefen: MAJOR.MINOR.TAG + Suffix aus einem oder zwei Grossbuchstaben,
# wobei ein zweibuchstabiger Suffix nicht mit A beginnt (nach Z folgt BA).
if ! printf '%s' "$want" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+([A-Z]|[B-Z][A-Z])$'; then
  echo "FAIL Version '$want' passt nicht zum Schema MAJOR.MINOR.TAG+Suffix (A..Z, BA..BZ, CA..)"
  fail=$((fail+1))
fi

check() { # datei, beschreibung, gefundene version
  if [ "$3" = "$want" ]; then
    echo "PASS $1 ($2)"
  else
    echo "FAIL $1 ($2): '$3' erwartet '$want'"
    fail=$((fail+1))
  fi
}

check README.md "Badge" \
  "$(sed -n 's/.*version-v\([0-9A-Za-z.]*\)-blue.*/\1/p' "$ROOT/README.md" | head -1)"

check lyx-compiler/DEBIAN/control "Version-Feld" \
  "$(sed -n 's/^Version:[[:space:]]*\([0-9A-Za-z.]*\).*/\1/p' "$ROOT/lyx-compiler/DEBIAN/control" | head -1)"

check src/lyxc.lyx "--version" \
  "$(sed -n 's/.*PrintStrLn("\([0-9]\+\.[0-9]\+\.[0-9A-Z]\+\)"c);.*/\1/p' "$ROOT/src/lyxc.lyx" | head -1)"

# --version und --help teilen sich denselben String-Typ; beide Vorkommen muessen
# stimmen, nicht nur das erste.
n_short=$(grep -c "PrintStrLn(\"$want\"c);" "$ROOT/src/lyxc.lyx")
if [ "$n_short" -eq 2 ]; then
  echo "PASS src/lyxc.lyx (--version und --help, beide Vorkommen)"
else
  echo "FAIL src/lyxc.lyx: $n_short von 2 kurzen Versionsstrings auf $want"
  fail=$((fail+1))
fi

check src/lyxc.lyx "Bootstrap-Zeile" \
  "$(sed -n 's/.*PrintStrLn("lyxc \([0-9A-Za-z.]*\) (bootstrap)");.*/\1/p' "$ROOT/src/lyxc.lyx" | head -1)"

check src/lyxc.lyx "Copyright-Banner" \
  "$(sed -n 's/.*PrintStr("lyxc \([0-9A-Za-z.]*\) -- Copyright.*/\1/p' "$ROOT/src/lyxc.lyx" | head -1)"

check docs/ebnf.md "Titel" \
  "$(sed -n '1s/^# Lyx \([0-9A-Za-z.]*\) .*/\1/p' "$ROOT/docs/ebnf.md")"

check docs/ebnf.md "Standvermerk" \
  "$(sed -n 's/.*gegen lyxc \([0-9A-Za-z.]*\) geprueft.*/\1/p' "$ROOT/docs/ebnf.md" | head -1)"

# #1766: die .TH-Kopfzeile der Handbuchseite.
check man/lyxc.1 ".TH-Kopfzeile" \
  "$(sed -n 's/^\.TH LYXC 1 "[0-9-]*" "lyxc \([0-9A-Za-z.]*\)".*/\1/p' "$ROOT/man/lyxc.1" | head -1)"

# #1766: die gepackte Paketkopie muss dieselbe Seite enthalten — sonst traegt
# das .deb eine andere Version als das Repository.
MANPKG="$ROOT/lyx-compiler/usr/share/man/man1/lyxc.1.gz"
if [ -f "$MANPKG" ]; then
  if zcat "$MANPKG" | diff -q - "$ROOT/man/lyxc.1" >/dev/null; then
    echo "PASS Paketkopie der Handbuchseite ist inhaltsgleich"
  else
    echo "FAIL Paketkopie der Handbuchseite weicht ab — tools/next_version.sh oder tools/make_deb.sh laufen lassen"
    fail=$((fail+1))
  fi
else
  echo "SKIP Paketkopie der Handbuchseite (nicht vorhanden)"
fi

# Das gebaute Binary, falls vorhanden: es ist die einzige Stelle, die zaehlt,
# wenn jemand `lyxc --version` aufruft.
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
if [ -x "$LYXC" ]; then
  got=$("$LYXC" --version 2>/dev/null | head -1 | sed 's/^lyxc //')
  if [ "$got" = "$want" ]; then
    echo "PASS Binary --version"
  else
    echo "FAIL Binary --version: '$got' erwartet '$want' — Binary ist aelter als die Quelle"
    fail=$((fail+1))
  fi
else
  echo "SKIP Binary --version (kein Binary gebaut)"
fi

echo
if [ "$fail" -gt 0 ]; then
  echo "FAIL $fail Versionsangabe(n) weichen ab"
  exit 1
fi
echo "PASS alle Versionsangaben nennen $want"
