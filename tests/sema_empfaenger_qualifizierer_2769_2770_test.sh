#!/usr/bin/env bash
# #2769  Die Stelligkeit eines Methodenaufrufs blieb unpruefbar, wenn der
#        Empfaenger ein FELD (`h.k.M(1)`) oder ein AUFRUFERGEBNIS
#        (`mach().M(1)`) ist. Geprueft wurde nur bei einem Bezeichner, dessen
#        Symbol eine Variable oder ein Parameter ist (#1264), und bei `self`
#        (#2673) -- die Aufzaehlung der Empfaengerformen war dreifach
#        unvollstaendig, dieselbe Klasse wie #1787, #1806, #1812.
#
#        Gemessen bei 1.2.57B, je ein Argument zu wenig:
#          lokale Variable  k.drei(1,2)        -> gemeldet
#          self             self.drei(1,2)     -> gemeldet
#          Feld             h.k.drei(1,2)      -> STILL uebersetzt
#          Aufrufergebnis   mach().drei(1,2)   -> STILL uebersetzt
#
#        Der Fix erweitert _exprUserSym (eine Stelle, die den Benutzertyp
#        eines Ausdrucks aufloest) um beide Formen. DAS WIRKT WEITER: die
#        Funktion hat drei andere Aufrufer -- eine Typidentitaetspruefung fuer
#        Binaeroperatoren und eine Zuweisungspruefung --, die bisher
#        uebersprangen, wenn der Typ unbestimmbar war. Sie urteilen jetzt auch
#        ueber Feld und Aufrufergebnis. Das ist eine VERSCHAERFUNG, und der
#        Gegenbeleg steht im PR: Beispiel-Sweep gegen den Vorstand.
#
# #2770  `pak.kon.hol()` meldete "undefined symbol 'pak'". Der Name ist aber
#        kein unbekanntes Symbol, sondern ein importierter Unitname -- die
#        Meldung schickte jeden auf die Suche nach einem Tippfehler. Ein
#        Unitname qualifiziert nicht; der Weg dazu ist der Alias, und der
#        funktioniert. Die Meldung nennt ihn jetzt.
#
# Geprueft wird jeweils mit Gegenprobe: die richtigen Aufrufe muessen weiter
# den richtigen WERT liefern, ein echter Tippfehler muss weiter "undefined
# symbol" heissen, und der unqualifizierte Zugriff muss weiter rechnen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/pak"

schreib() { printf '%s\n' "$2" > "$T/$1.lyx"; }

# ── #2769: die zwei Empfaengerformen
schreib feld_wenig 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a+b+c; } }
type H = class { k: K; }
fn main(): int64 { var h: H := new H(); h.k := new K(); return h.k.drei(1, 2); }'

schreib ruf_wenig 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a+b+c; } }
fn mach(): K { return new K(); }
fn main(): int64 { return mach().drei(1, 2); }'

schreib feld_viel 'type K = class { x: int64; fn zwei(a: int64, b: int64): int64 { return a+b; } }
type H = class { k: K; }
fn main(): int64 { var h: H := new H(); h.k := new K(); return h.k.zwei(1, 2, 3); }'

schreib feld_gut 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a+b+c; } }
type H = class { k: K; }
fn main(): int64 { var h: H := new H(); h.k := new K(); return h.k.drei(1, 2, 3); }'

schreib ruf_gut 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a+b+c; } }
fn mach(): K { return new K(); }
fn main(): int64 { return mach().drei(1, 2, 3); }'

# Geerbtes Feld: der Typ steht in der Basisklasse des Empfaengers.
schreib feld_erbe 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a+b+c; } }
type B = class { k: K; }
type H = class extends B { y: int64; }
fn main(): int64 { var h: H := new H(); h.k := new K(); return h.k.drei(1, 2); }'

meldet() {
  local log="$T/$1.log"
  if timeout 200 "$LYXC" --std-path="$ROOT" "$T/$1.lyx" -o "$T/$1.bin" >"$log" 2>&1; then
    pr no "$2: still uebersetzt"
    return
  fi
  if grep -qE "falsche Argument-Anzahl" "$log"; then
    pr ok "$2: gemeldet"
  else
    pr no "$2: scheitert ohne Stelligkeitsmeldung: $(grep -iE 'error' "$log" | head -1)"
  fi
}
laeuft() {
  local log="$T/$1.log"
  if ! timeout 200 "$LYXC" --std-path="$ROOT" "$T/$1.lyx" -o "$T/$1.bin" >"$log" 2>&1; then
    pr no "$3: uebersetzt NICHT -- $(grep -iE 'error' "$log" | head -1)"
    return
  fi
  ( ulimit -v 2000000; timeout 60 "$T/$1.bin" ) >/dev/null 2>&1
  local rc=$?
  if [ "$rc" -eq "$2" ]; then pr ok "$3: laeuft und liefert $2"; else pr no "$3: rc=$rc, erwartet $2"; fi
}

meldet feld_wenig "#2769 Feld als Empfaenger, zu wenige"
meldet ruf_wenig  "#2769 Aufrufergebnis als Empfaenger, zu wenige"
meldet feld_viel  "#2769 Feld als Empfaenger, zu viele"
meldet feld_erbe  "#2769 GEERBTES Feld als Empfaenger, zu wenige"
laeuft feld_gut 6 "#2769 Feld mit richtiger Zahl (1+2+3)"
laeuft ruf_gut  6 "#2769 Aufrufergebnis mit richtiger Zahl (1+2+3)"

# ── #2770: die Meldung
cat > "$T/pak/kon.lyx" <<'LYX'
unit pak.kon;
pub con WERT: int64 := 4711;
pub fn hol(): int64 { return WERT; }
LYX
if ( cd "$T" && timeout 200 "$LYXC" --compile-unit pak/kon.lyx -I . -o pak/kon.lyu ) >"$T/u.log" 2>&1; then
  schreib qual 'import pak.kon;
import std.io;
fn main(): int64 { PrintInt(pak.kon.hol()); PrintLn(""); return 0; }'
  schreib tippo 'import std.io;
fn main(): int64 { PrintInt(tippfehler); PrintLn(""); return 0; }'
  schreib unqual 'import pak.kon;
import std.io;
fn main(): int64 { PrintInt(hol()); PrintLn(""); return 0; }'

  ( cd "$T" && timeout 200 "$LYXC" --std-path="$ROOT" -I . qual.lyx -o qual.bin ) >"$T/qual.log" 2>&1
  if grep -q "kein Qualifizierer, sondern ein importierter Unitname" "$T/qual.log"; then
    pr ok "#2770 der Unitname wird als solcher benannt"
  else
    pr no "#2770 Meldung: $(grep -iE 'error' "$T/qual.log" | head -1)"
  fi
  # Die Meldung muss den WEG nennen -- eine Meldung ohne Ausweg ist nur
  # hoeflicher als die alte.
  if grep -q "as k" "$T/qual.log"; then
    pr ok "#2770 und die Meldung nennt den Alias-Weg"
  else
    pr no "#2770 die Meldung nennt den Alias-Weg nicht"
  fi
  # Gegenprobe 1: ein echter Tippfehler bleibt 'undefined symbol'.
  ( cd "$T" && timeout 200 "$LYXC" --std-path="$ROOT" -I . tippo.lyx -o tippo.bin ) >"$T/tippo.log" 2>&1
  if grep -q "undefined symbol" "$T/tippo.log" && ! grep -q "kein Qualifizierer" "$T/tippo.log"; then
    pr ok "#2770 Gegenprobe: ein echter Tippfehler heisst weiter 'undefined symbol'"
  else
    pr no "#2770 Gegenprobe: $(grep -iE 'error' "$T/tippo.log" | head -1)"
  fi
  # Gegenprobe 2: der unqualifizierte Weg rechnet weiter.
  if ( cd "$T" && timeout 200 "$LYXC" --std-path="$ROOT" -I . unqual.lyx -o unqual.bin ) >"$T/unqual.log" 2>&1; then
    aus="$( cd "$T" && ulimit -v 2000000; timeout 60 "$T/unqual.bin" 2>/dev/null | head -1 )"
    if [ "$aus" = "4711" ]; then
      pr ok "#2770 Gegenprobe: unqualifiziert liefert weiter 4711"
    else
      pr no "#2770 Gegenprobe: unqualifiziert gibt '$aus' statt 4711"
    fi
  else
    pr no "#2770 Gegenprobe: unqualifiziert uebersetzt nicht"
  fi
else
  pr no "#2770 die Hilfsunit uebersetzt nicht: $(grep -iE 'error' "$T/u.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Feld und Aufrufergebnis als Empfaenger werden geprueft; ein Unitname wird als solcher benannt (#2769, #2770)"
