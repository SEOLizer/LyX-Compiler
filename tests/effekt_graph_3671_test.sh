#!/usr/bin/env bash
# tests/effekt_graph_3671_test.sh -- #3671: konservativer Aufrufgraph und
# transitive Effektmenge ab allen Wurzeln. Teil 1: die Erreichbarkeit selbst
# darf nichts Gebrauchtes verlieren (--gc-functions, Lauf). Teil 2: E.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cd "$TMP" || exit 1

lauf() { # NAME ERWARTETER_RC [Schalter...]
  local n="$1" soll="$2"; shift 2
  if ! timeout 120 "$LYXC" "$n.lyx" -I . --std-path="$ROOT" --gc-functions "$@" -o "$n" > "$n.log" 2>&1; then
    echo "FAIL $n uebersetzt nicht: $(grep -m3 'error' "$n.log")"; FAIL=1; return; fi
  timeout 10 "./$n" >/dev/null 2>&1; local rc=$?
  if [ "$rc" = "$soll" ]; then echo "PASS $n laeuft (rc $rc)"; else echo "FAIL $n: rc $rc, erwartet $soll"; FAIL=1; fi
}
# Schleifen, damit nichts wegoptimiert oder eingebettet wird.
r() { printf '%sfn %s(): int64 { var i: int64 := 0; while (i < %s) { i := i + 1; } return i; }\n' "$1" "$2" "$3"; }

# 1) Gleichnamige private Funktionen zweier Units + Initialisierer.
{ echo 'unit ua;'; echo 'fn helfer(): int64 { return 1; }'; echo 'pub fn A(): int64 { return helfer(); }'; } > ua.lyx
{ echo 'unit ub;'; r '' tief 2; echo 'fn helfer(): int64 { return tief(); }'; r '' start 40
  echo 'pub var g: int64 := start();'; echo 'pub fn B(): int64 { return helfer(); }'; } > ub.lyx
printf 'import ua;\nimport ub;\nfn main(): int64 { return A() + B() + g; }\n' > gleichnamig.lyx
lauf gleichnamig 43

# 2) Aufruf hinter mehr als 256 Anweisungen eines Blocks.
{ echo 'unit uc;'; r 'pub ' spaet 7; } > uc.lyx
{ echo 'import uc;'; echo 'fn main(): int64 {'; echo '  var s: int64 := 0;'
  for i in $(seq 1 300); do echo '  s := s + 1;'; done
  echo '  return spaet();'; echo '}'; } > langer_block.lyx
lauf langer_block 7

# 3) Kette von 100 Funktionen, Gerufene jeweils VOR dem Rufer.
{ echo 'unit uk;'; r '' k0 5
  for i in $(seq 1 100); do echo "fn k$i(): int64 { var i: int64 := 0; while (i < 1) { i := i + 1; } return k$((i-1))(); }"; done
  echo 'pub fn K(): int64 { return k100(); }'; } > uk.lyx
printf 'import uk;\nfn main(): int64 { return K(); }\n' > kette.lyx
lauf kette 5

# ── E ──
effekte() { timeout 120 "$LYXC" "$1.lyx" -I . --std-path="$ROOT" --effects "${@:2}" -o "$1.bin" > "$1.eff" 2>&1; }
hat() { # NAME MUSTER
  if grep -q -- "$2" "$1.eff"; then echo "PASS $1: $2"; else echo "FAIL $1: fehlt '$2': $(grep -E 'Effekt|error' "$1.eff")"; FAIL=1; fi; }
fehlt() {
  if grep -q '^Effektmenge:' "$1.eff" && ! grep -q -- "$2" "$1.eff"; then echo "PASS $1 ohne $2"
  else echo "FAIL $1: unerwartet '$2' oder kein Bericht"; FAIL=1; fi; }

cat > tief.lyx <<'LYX'
fn d(): int64 { return sys_unlink("x"c); }
fn c(): int64 { return d(); }
fn b(): int64 { return c(); }
fn nie(): int64 { return sys_socket(2, 1, 0); }
fn main(): int64 { return b(); }
LYX
effekte tief
hat tief 'fs.delete: main .* -> b .* -> c .* -> d .* -> sys_unlink'
fehlt tief 'network'

cat > rekursion.lyx <<'LYX'
fn p(n: int64): int64 { if (n > 0) { return q(n - 1); } return 0; }
fn q(n: int64): int64 { if (n > 0) { return p(n - 1); } return mkdir("x"c, 0); }
fn main(): int64 { return p(4); }
LYX
effekte rekursion
hat rekursion 'fs.create: main .*p .*q .*mkdir'

cat > init.lyx <<'LYX'
fn anlegen(): int64 { return mkdir("x"c, 0); }
var g: int64 := anlegen();
fn main(): int64 { return g; }
LYX
effekte init
hat init 'fs.create: Initialisierer.*anlegen'

{ echo 'unit uw;'; echo 'fn inner(): int64 { return sys_unlink("x"c); }'; echo 'pub fn W(): int64 { return inner(); }'
  echo 'pub fn Ungenutzt(): int64 { return mkdir("x"c, 0); }'; } > uw.lyx
printf 'import uw;\nfn main(): int64 { return W(); }\n' > grenze.lyx
effekte grenze
hat grenze 'fs.delete: main .*W .*inner .*uw.lyx'
fehlt grenze 'fs.create'

# Bibliothek: jede oeffentliche Funktion ist ein Einstieg.
effekte uw --emit=obj
hat uw 'fs.create: Ungenutzt'

# Funktion als Wert (Thread-Einstieg, Callback): erreichbar.
cat > rueckruf.lyx <<'LYX'
fn arbeit(x: int64): int64 { return sys_unlink("x"c) + x; }
fn starte(f: fn(int64): int64): int64 { return f(1); }
fn main(): int64 { return starte(arbeit); }
LYX
effekte rueckruf
hat rueckruf 'fs.delete: main .*arbeit'
hat rueckruf 'Effektergebnis: PASS'   # #3684: Zielmenge abgeschlossen

# Methodenrumpf zaehlt (jede Methode wird erzeugt).
cat > methode.lyx <<'LYX'
type K = class {
  fn weg(): int64 { return sys_unlink("x"c); }
};
fn main(): int64 { var k: K := new K(); var r: int64 := k.weg(); dispose k; return r; }
LYX
effekte methode
hat methode 'fs.delete: Methode weg'
exit $FAIL
