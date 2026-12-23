#!/usr/bin/env bash
# #4033: @wcet ordnet Aufrufe nach NAMEN zu. Ein Funktionszeiger, der so heisst
# wie eine Funktion mit @wcet (auch aus einer Unit), durfte deren Schranke erben.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

printf 'unit u;\n@wcet(1)\npub fn cb(): int64 { return 1; }\n' > "$TMP/u.lyx"
TEUER='fn teuer(): int64 { var i: int64 := 0; while (i < 1000) { i := i + 1; } return 7; }\n'
bau() { printf '%b%b' "$TEUER" "$1" > "$TMP/m.lyx"; rm -f "$TMP/m"
        "$LYXC" "$TMP/m.lyx" -I "$TMP" --std-path="$ROOT" -o "$TMP/m" >"$TMP/c.log" 2>&1; }
weist() { if bau "$2" || [ -e "$TMP/m" ]; then no "$1: angenommen"
          elif grep -q "$3" "$TMP/c.log"; then ok "$1"
          else no "$1: $(grep -m1 -i error "$TMP/c.log")"; fi; }

weist "Parameter heisst wie importierte Funktion" \
  'import u;\n@wcet(5)\nfn g(cb: fn(): int64): int64 { return cb(); }\nfn main(): int64 { return g(teuer); }' "indirekter Aufruf"
weist "Parameter heisst wie eigene Funktion" \
  '@wcet(1)\nfn cb(): int64 { return 1; }\n@wcet(5)\nfn g(cb: fn(): int64): int64 { return cb(); }\nfn main(): int64 { return g(teuer); }' "indirekter Aufruf"
weist "lokale Variable" \
  'import u;\n@wcet(5)\nfn g(): int64 { var cb: fn(): int64 := teuer; return cb(); }\nfn main(): int64 { return g(); }' "indirekter Aufruf"
weist "Feld mit Funktionstyp, Name einer Methode mit @wcet" \
  'type S = class { cb: fn(): int64; };\ntype T = class { x: int64; @wcet(1) fn cb(): int64 { return 1; } };\n@wcet(5)\nfn g(o: S): int64 { return o.cb(); }\nfn main(): int64 { var o: S := new S(); o.cb := teuer; return g(o); }' "indirekter Aufruf"
weist "Feld ueber Typalias" \
  'type F = fn(): int64;\ntype S = class { cb: F; };\ntype T = class { x: int64; @wcet(1) fn cb(): int64 { return 1; } };\n@wcet(5)\nfn g(o: S): int64 { return o.cb(); }\nfn main(): int64 { return 0; }' "indirekter Aufruf"
weist "Aufruf ueber berechneten Zeiger tab[i]()" \
  '@wcet(5)\nfn g(): int64 { var t: fn(): int64[2]; return t[0](); }\nfn main(): int64 { return 0; }' "berechneten Funktionszeiger"

# Gegenseite: die direkten Aufrufe bleiben nachweisbar.
laeuft() { if ! bau "$2"; then no "$1: $(grep -m1 -i error "$TMP/c.log")"; return; fi
           (ulimit -v 4000000; timeout 20 "$TMP/m"); local rc=$?
           [ $rc = "$3" ] && ok "$1" || no "$1: rc=$rc statt $3"; }
laeuft "direkter Aufruf der importierten Funktion" \
  'import u;\n@wcet(5)\nfn g(): int64 { return cb(); }\nfn main(): int64 { return g(); }' 1
laeuft "Methode, daneben gleichnamiges Zahlenfeld" \
  'type S = class { cb: int64; };\ntype T = class { x: int64; @wcet(1) fn cb(): int64 { return 3; } };\n@wcet(5)\nfn g(o: T): int64 { return o.cb(); }\nfn main(): int64 { var o: T := new T(); return g(o); }' 3
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
