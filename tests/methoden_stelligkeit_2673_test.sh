#!/bin/bash
# #2673  Ein Methodenaufruf ueber `self` mit falscher Argumentzahl wurde STILL
#        uebersetzt. Gemessen bei 1.2.56A, vor dem Fix:
#
#          self.drei(1, 2)  auf drei Parametern -> uebersetzt, Ausgabe 4194611
#                                                  (eine Codeadresse aus dem Register)
#          self.zwei(1,2,3) auf zwei Parametern -> uebersetzt, das dritte
#                                                  Argument still verworfen
#
#        Bei freien Funktionen greift die Pruefung seit langem, und seit #1264
#        auch bei einem Empfaenger, der eine VARIABLE ist. `self` fehlte in der
#        Aufzaehlung der Empfaengerformen -- dieselbe Klasse wie #1787, #1806
#        und #1812: nicht eine Rechnung ist falsch, sondern eine HERKUNFT fehlt.
#
#        Geprueft wird deshalb beides: dass die vier falschen Formen jetzt
#        gemeldet werden UND dass die richtigen weiter den richtigen WERT
#        liefern. Ein Test, der nur das Melden prueft, waere auch von einer
#        Fassung erfuellt, die jeden Methodenaufruf abweist.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-./lyxc}"
case "$LYXC" in
  /*) ;;
  ./*) LYXC="$ROOT/${LYXC#./}" ;;
  *)  [ -x "$ROOT/$LYXC" ] && LYXC="$ROOT/$LYXC" ;;
esac
[ -f tests/lib/lyxc_guard.sh ] && . tests/lib/lyxc_guard.sh   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

schreib() { printf '%s\n' "$2" > "$T/$1.lyx"; }

# ── Faelle, die GEMELDET werden muessen
schreib wenig_self 'type K = class { x: int64;
  fn drei(a: int64, b: int64, c: int64): int64 { return a + b + c; }
  fn ruf(): int64 { return self.drei(1, 2); } }
fn main(): int64 { var k: K := new K(); return k.ruf(); }'

schreib viel_self 'type K = class { x: int64;
  fn zwei(a: int64, b: int64): int64 { return a + b; }
  fn ruf(): int64 { return self.zwei(1, 2, 3); } }
fn main(): int64 { var k: K := new K(); return k.ruf(); }'

schreib geerbt_self 'type B = class { w: int64; fn zwei(a: int64, b: int64): int64 { return a + b; } }
type A = class extends B { y: int64; fn ruf(): int64 { return self.zwei(4); } }
fn main(): int64 { var a: A := new A(); return a.ruf(); }'

schreib pflicht_fehlt 'type K = class { x: int64;
  fn mitVorgabe(a: int64, b: int64 = 7): int64 { return a + b; }
  fn ruf(): int64 { return self.mitVorgabe(); } }
fn main(): int64 { var k: K := new K(); return k.ruf(); }'

# ── Faelle, die WEITER GEHEN und den richtigen Wert liefern muessen
schreib gut_self 'type K = class { x: int64;
  fn drei(a: int64, b: int64, c: int64): int64 { return a + b + c; }
  fn ruf(): int64 { return self.drei(1, 2, 3); } }
fn main(): int64 { var k: K := new K(); return k.ruf(); }'

schreib gut_geerbt 'type B = class { w: int64; fn zwei(a: int64, b: int64): int64 { return a + b; } }
type A = class extends B { y: int64; fn ruf(): int64 { return self.zwei(4, 5); } }
fn main(): int64 { var a: A := new A(); return a.ruf(); }'

schreib gut_vorgabe 'type K = class { x: int64;
  fn mitVorgabe(a: int64, b: int64 = 7): int64 { return a + b; }
  fn ruf(): int64 { return self.mitVorgabe(1); } }
fn main(): int64 { var k: K := new K(); return k.ruf(); }'

# ── Die Wege, die schon vorher griffen: duerfen sich NICHT geaendert haben
schreib var_empfaenger 'type K = class { x: int64; fn drei(a: int64, b: int64, c: int64): int64 { return a + b + c; } }
fn main(): int64 { var k: K := new K(); return k.drei(1, 2); }'

schreib freie_fn 'fn drei(a: int64, b: int64, c: int64): int64 { return a + b + c; }
fn main(): int64 { return drei(1, 2); }'

meldet() { # $1 Name, $2 Beschreibung
  local log="$T/$1.log"
  if timeout 200 "$LYXC" --std-path="$ROOT" "$T/$1.lyx" -o "$T/$1.bin" >"$log" 2>&1; then
    pr no "$2: still uebersetzt, keine Meldung"
    return
  fi
  if grep -qE "falsche Argument-Anzahl" "$log"; then
    pr ok "$2: gemeldet"
  else
    pr no "$2: scheitert, aber ohne die Stelligkeitsmeldung: $(grep -iE 'error' "$log" | head -1)"
  fi
}

laeuft() { # $1 Name, $2 erwarteter Rueckgabewert, $3 Beschreibung
  local log="$T/$1.log"
  if ! timeout 200 "$LYXC" --std-path="$ROOT" "$T/$1.lyx" -o "$T/$1.bin" >"$log" 2>&1; then
    pr no "$3: uebersetzt NICHT -- $(grep -iE 'error' "$log" | head -1)"
    return
  fi
  ( ulimit -v 2000000; timeout 60 "$T/$1.bin" ) >/dev/null 2>&1
  local rc=$?
  if [ "$rc" -eq "$2" ]; then
    pr ok "$3: laeuft und liefert $2"
  else
    pr no "$3: rc=$rc, erwartet $2"
  fi
}

meldet wenig_self    "#2673 self mit zu wenigen Argumenten"
meldet viel_self     "#2673 self mit zu vielen Argumenten"
meldet geerbt_self   "#2673 self auf eine GEERBTE Methode, zu wenige"
meldet pflicht_fehlt "#2673 self laesst einen Parameter OHNE Vorgabewert weg"

# Der Rueckgabewert ist die Rechnung selbst -- damit messe ich den WERT und
# nicht bloss, dass etwas entstanden ist.
laeuft gut_self    6 "#2673 self mit richtiger Zahl (1+2+3)"
laeuft gut_geerbt  9 "#2673 self auf eine geerbte Methode (4+5)"
laeuft gut_vorgabe 8 "#2673 self laesst einen Parameter MIT Vorgabewert weg (1+7)"

meldet var_empfaenger "#1264 Empfaenger ist eine Variable (war schon rot)"
meldet freie_fn       "freie Funktion (war schon rot)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Stelligkeit gilt auch fuer self, Vorgabewerte und richtige Aufrufe bleiben unberuehrt (#2673)"
