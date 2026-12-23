#!/usr/bin/env bash
# #2783  Eine .lyu fuehrte den erzeugenden Compilerstand nicht mit.
#
#        Der Kopf traegt die FORMATfassung (Version = 2), und ein Codegen-Fix
#        aendert das Format nicht: zwei .lyu von vor und nach einem Fix sind
#        beide "Fassung 2". Am Artefakt war also nicht zu unterscheiden, ob es
#        einen behobenen Fehler noch in sich traegt.
#
#        Das hat bei #2753 acht Messungen gekostet -- Compiler UND Quellbaum
#        des alten Stands aus git geholt, ein .lyu des alten Stands von einem
#        neuen Compiler verbrauchen lassen -- um am Ende festzustellen, dass
#        der Compiler nie das Problem war.
#
#        Seit 1.2.59A steht der Stand als Deklarationsart 14 in der Datei und
#        `--unit-info` zeigt ihn. Als ART und nicht als Kopffeld, weil das
#        Format ausdruecklich vorsieht, dass ein Leser eine unbekannte Art
#        UEBERSPRINGT: ein aelterer Compiler liest eine neue .lyu weiter.
#
# Geprueft werden BEIDE Seiten: dass der Vermerk da ist UND dass sein Fehlen
# als "unbekannt" benannt wird -- sonst waere die erste Haelfte auch von einer
# Anzeige erfuellt, die immer dieselbe Zeile druckt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
# Ressourcengrenze um jeden lyxc-Aufruf (tests/lyxc_guard_coverage_test.sh
# wacht darueber) und die Emulatornamen aus EINER Quelle
# (tests/qemu_name_test.sh wacht darueber). Beide Wachen haben diesen Test
# beim ersten Lauf abgewiesen, zu Recht: die Einbindung stand vorher
# bedingt im Rumpf, und eine bedingte Einbindung ist keine.
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

VER="$( "$LYXC" --version 2>/dev/null | head -1 | sed -E 's/^lyxc[[:space:]]+//' )"
if [ -z "$VER" ]; then
  echo "FAIL lyxc --version liefert nichts"; echo "--- 0 PASS, 1 FAIL"; exit 1
fi

mkdir -p "$T/nur"
cat > "$T/k.lyx" <<'LYX'
unit k;
pub fn KF(): int64 { return 1234; }
LYX
# Eine Unit OHNE jede pub-Deklaration und ohne Konstanten: traegt sie den
# Vermerk auch? Dafuer musste der Abschnitt ueberhaupt angelegt werden
# (`|| self.erzLen > 0`) -- sonst faengt die Suche nach einem veralteten
# Artefakt bei genau so einer Datei wieder bei null an.
cat > "$T/leer.lyx" <<'LYX'
unit leer;
fn Privat(): int64 { return 1; }
LYX
cat > "$T/nur/p.lyx" <<'LYX'
import k;
fn main(): int64 { if (KF() == 1234) { return 7; } return 9; }
LYX

( cd "$T" && ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" --target=arm64 \
    --compile-unit k.lyx -o nur/k.lyu ) > "$T/bk.log" 2>&1
( cd "$T" && ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" --target=arm64 \
    --compile-unit leer.lyx -o leer.lyu ) > "$T/bl.log" 2>&1
rcLeer=$?
if [ ! -s "$T/nur/k.lyu" ]; then
  bad "die .lyu entsteht nicht: $(grep -i error "$T/bk.log" | head -1)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

# ── 1) Der Vermerk steht drin und nennt DIESEN Compiler
aus="$( "$LYXC" --unit-info "$T/nur/k.lyu" 2>&1 )"
if printf '%s' "$aus" | grep >/dev/null -c "Erzeuger: lyxc $VER"; then
  ok "die .lyu nennt ihren Erzeuger (lyxc $VER)"
else
  bad "kein Erzeugervermerk: '$(printf '%s' "$aus" | grep -i erzeuger | head -1)'"
fi

# ── 2) Auch eine Unit ohne pub-Deklarationen traegt ihn
#
# #3196: beide Erfolgssignale werden gelesen. Vorher las sich jedes Scheitern
# der Anzeige -- leere Ausgabe, abgebrochener Prozess -- als "Vermerk fehlt".
if [ "$rcLeer" -ne 0 ] || [ ! -s "$T/leer.lyu" ]; then
  bad "die .lyu der leeren Unit entsteht nicht (rc=$rcLeer): $(grep -i error "$T/bl.log" | head -1)"
else
  ausLeer="$( "$LYXC" --unit-info "$T/leer.lyu" 2>&1 )"
  rcInfo=$?
  if [ "$rcInfo" -ne 0 ] || [ -z "$ausLeer" ]; then
    bad "Anzeige lieferte nichts (--unit-info rc=$rcInfo): '$(printf '%s' "$ausLeer" | head -1)'"
  elif printf '%s' "$ausLeer" | grep >/dev/null -c "Erzeuger: lyxc $VER"; then
    ok "auch eine Unit ohne pub-Deklarationen traegt den Vermerk"
  else
    bad "Unit ohne pub-Deklarationen traegt keinen Vermerk"
  fi
fi

# ── 3) Gegenprobe: Art auf einen UNBEKANNTEN Wert drehen
#
# Damit entsteht genau die Datei, die es vor dieser Aenderung gab: der
# Vermerk fehlt. Zwei Dinge muessen dann gelten -- die Anzeige sagt
# "unbekannt", und die Datei bleibt BENUTZBAR, weil eine unbekannte Art
# uebersprungen wird. Die zweite Haelfte ist der Nachweis, dass der Vermerk
# nicht tragend ist und ein aelterer Leser nicht stolpert.
cp "$T/nur/k.lyu" "$T/nur/k_alt.lyu"
python3 - "$T/nur/k_alt.lyu" "$VER" <<'PY'
import sys, struct
p, ver = sys.argv[1], sys.argv[2].encode()
d = bytearray(open(p,'rb').read())
such = struct.pack('<H', len(ver)) + ver
i = d.find(such)
if i < 0:
    print("MARKE-FEHLT"); sys.exit(0)
# ... art(1) len32(4) name_u16(2) | str_u16(2) bytes
artpos = i - 2 - 4 - 1
if d[artpos] != 14:
    print("ART-NICHT-14 (%d)" % d[artpos]); sys.exit(0)
d[artpos] = 99          # unbekannte Art
open(p,'wb').write(bytes(d))
print("GEDREHT")
PY
aus2="$( "$LYXC" --unit-info "$T/nur/k_alt.lyu" 2>&1 )"
if printf '%s' "$aus2" | grep >/dev/null -c "Erzeuger: unbekannt"; then
  ok "ohne Vermerk sagt die Anzeige ausdruecklich 'unbekannt'"
else
  bad "fehlender Vermerk wird nicht benannt: '$(printf '%s' "$aus2" | grep -i erzeuger | head -1)'"
fi

# ── 4) Die gedrehte Datei ist weiter benutzbar (unbekannte Art uebersprungen)
rm -f "$T/nur/k.lyu"; cp "$T/nur/k_alt.lyu" "$T/nur/k.lyu"
( cd "$T/nur" && ulimit -v 6000000; timeout 300 "$LYXC" --std-path="$ROOT" -I. \
    --target=arm64 p.lyx -o pAlt ) > "$T/pa.log" 2>&1
if [ -s "$T/nur/pAlt" ]; then
  if [ -n "${QEMU_ARM64:-}" ]; then
    ( cd "$T/nur" && ulimit -v 6000000; timeout 180 "$QEMU_ARM64" ./pAlt >/dev/null 2>&1 )
    rcA=$?
    rm -f "$T/nur"/qemu_*.core
    if [ "$rcA" -eq 7 ]; then
      ok "eine unbekannte Art wird uebersprungen, die .lyu bleibt benutzbar"
    else
      bad "mit unbekannter Art laeuft das Programm nicht (rc=$rcA, erwartet 7)"
    fi
  else
    echo "HINWEIS qemu fuer arm64 fehlt -- die WIRKUNG wurde nicht gemessen"
    bad "qemu fehlt: ohne Ausfuehrung ist 'uebersprungen' nicht belegt"
  fi
else
  bad "mit unbekannter Art uebersetzt das Programm nicht: $(grep -i error "$T/pa.log" | head -1)"
fi

# ── 5) Und der Normalfall laeuft auch
( cd "$T" && ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" --target=arm64 \
    --compile-unit k.lyx -o nur/k.lyu ) > /dev/null 2>&1
if [ -n "${QEMU_ARM64:-}" ] && [ -s "$T/nur/k.lyu" ]; then
  ( cd "$T/nur" && ulimit -v 6000000; timeout 300 "$LYXC" --std-path="$ROOT" -I. \
      --target=arm64 p.lyx -o pNeu ) > /dev/null 2>&1
  if [ -s "$T/nur/pNeu" ]; then
    ( cd "$T/nur" && ulimit -v 6000000; timeout 180 "$QEMU_ARM64" ./pNeu >/dev/null 2>&1 )
    rcN=$?
    rm -f "$T/nur"/qemu_*.core
    [ "$rcN" -eq 7 ] && ok "mit Vermerk laeuft das Programm unveraendert (rc=7)" \
                     || bad "mit Vermerk laeuft das Programm nicht (rc=$rcN)"
  else
    bad "Normalfall uebersetzt nicht"
  fi
fi

# ── 6) Ein ANDERER Erzeuger macht das Vorkompilat nicht veraltet
#
# Die Folge von #2783 fiel erst beim naechsten Versionsbump auf: der Vermerk
# ist Teil der Bytes, also galten danach ALLE 514 eingecheckten Vorkompilate
# als veraltet -- tools/make_deb.sh wies den Paketbau ab, obwohl sich an keiner
# Quelle etwas geaendert hatte. Jeder PR haette 514 geaenderte Binaerdateien
# getragen.
#
# tools/lyu_kanonisch.py stellt deshalb eine Form ohne den Vermerk her, und die
# drei Vergleichsstellen benutzen sie. Geprueft wird hier mit ABSICHTLICH
# anderer Textlaenge: genau die verschiebt die Laengenfelder, und ein naiver
# Austausch scheitert daran.
cp "$T/nur/k.lyu" "$T/nur/k_fremd.lyu" 2>/dev/null
umschrift="$( python3 "$ROOT/tests/lib/lyu_stempel_setzen.py" "$T/nur/k_fremd.lyu" 9.9.1ZZ 2>/dev/null )"
if [ "$umschrift" != "UMGESCHRIEBEN" ]; then
  bad "der Vermerk liess sich nicht auf einen anderen Stand setzen ($umschrift)"
else
  if "$LYXC" --unit-info "$T/nur/k_fremd.lyu" 2>&1 | grep >/dev/null -c "Erzeuger: lyxc 9.9.1ZZ"; then
    ok "ein anderer Erzeugerstand wird als solcher gelesen (9.9.1ZZ)"
  else
    bad "der umgeschriebene Stand wird nicht gelesen"
  fi
  python3 "$ROOT/tools/lyu_kanonisch.py" "$T/nur/k.lyu"       "$T/nur/a.kan" 2>/dev/null
  python3 "$ROOT/tools/lyu_kanonisch.py" "$T/nur/k_fremd.lyu" "$T/nur/b.kan" 2>/dev/null
  if cmp -s "$T/nur/a.kan" "$T/nur/b.kan"; then
    ok "zwei .lyu, die sich NUR im Erzeuger unterscheiden, sind kanonisch gleich"
  else
    bad "der Vermerk macht die Dateien kanonisch verschieden -- jeder Versionsbump wuerde alle Vorkompilate veralten"
  fi
  # Gegenprobe: die kanonische Form darf nicht ALLES gleichmachen, sonst
  # findet die Pruefung in make_deb.sh nichts mehr.
  if [ -s "$T/leer.lyu" ]; then
    python3 "$ROOT/tools/lyu_kanonisch.py" "$T/leer.lyu" "$T/leer.kan" 2>/dev/null
    if cmp -s "$T/nur/a.kan" "$T/leer.kan"; then
      bad "kanonisch sind sogar verschiedene Units gleich -- der Vergleich wuerde nichts mehr finden"
    else
      ok "Gegenprobe: verschiedene Units bleiben kanonisch verschieden"
    fi
  fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: die .lyu nennt ihren Erzeuger, ihr Fehlen wird benannt, unbekannte Arten bleiben ueberspringbar (#2783)"
