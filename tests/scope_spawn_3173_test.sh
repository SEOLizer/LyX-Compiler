#!/usr/bin/env bash
# tests/scope_spawn_3173_test.sh — #3173: `scope e { spawn f; }` (std.scope).
#
# Gemessen: nach dem Block ist jede Aufgabe beendet (auch die langsame, die
# ihren Merker zuletzt setzt), der erste Fehler in Startreihenfolge kommt als
# Wert an, ohne Fehler 0, und auf x86 lebt kein Thread mehr.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

: scope.gueltig
cat > "$TMP/s.lyx" <<'LYX'
import std.scope;
var g_n: int64;
var g_spaet: int64;
fn Arbeit(): int64 { atomic_fetch_add(@g_n, 1); return 0; }
fn Langsam(): int64 { var i: int64 := 0; var s: int64 := 0; while (i < 30000000) { s := s + i; i := i + 1; } if (s > 0) { g_spaet := 1; } return 0; }
fn Mach(n: int64): closure(): int64 { return fn(): int64 { atomic_fetch_add(@g_n, n); return 0; }; }
fn main(): int64 {
  var e: int64 := 77;
  var off := 100;
  scope e {
    spawn Langsam;
    spawn Arbeit;
    spawn fn(): int64 { atomic_fetch_add(@g_n, off); return 0; };
    spawn Mach(1000);
    var k: int64 := 0;
    while (k < 3) { spawn Mach(10000); k := k + 1; }
  }
  PrintInt(e); PrintStr(" "); PrintInt(g_n); PrintStr(" "); PrintInt(g_spaet); PrintStr(" ");
  scope e {
    spawn fn(): int64 { return 5; };
    spawn fn(): int64 { atomic_fetch_add(@g_n, 1); return 9; };
    spawn Arbeit;
    scope off { spawn Arbeit; }
  }
  PrintInt(e); PrintStr(" "); PrintInt(off); PrintStr(" "); PrintInt(g_n);
  return 0;
}
LYX
SOLL="0 31101 1 5 0 31104"
for ziel in x86_64 arm64 riscv64; do
  q=""; t=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; t=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; t=--target=riscv64; }
  if [ -n "$q" ] && ! command -v "$q" >/dev/null; then echo "SKIP: $q fehlt"; continue; fi
  if ! (cd "$TMP" && "$LYXC" s.lyx --std-path="$ROOT" $t -o s_$ziel > s_$ziel.log 2>&1); then fail "$ziel uebersetzt nicht: $(grep -m3 -i error "$TMP/s_$ziel.log")"; continue; fi
  ist="$(timeout 60 $q "$TMP/s_$ziel")"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "$SOLL" ] || fail "$ziel rc=$rc '$ist' statt '$SOLL'"
done

# Kein Thread ueberlebt: clone-Zahl = Zahl der beendeten Threads vor dem
# Prozessende (strace), ohne strace SKIP.
if command -v strace >/dev/null && [ -x "$TMP/s_x86_64" ]; then
  strace -f -qq -e trace=clone,exit,exit_group -o "$TMP/st" "$TMP/s_x86_64" >/dev/null 2>&1
  geklont=$(grep -c 'clone(' "$TMP/st")
  ende=$(awk '/exit_group\(/{exit} /[^_]exit\(0/{n++} END{print n+0}' "$TMP/st")
  [ "$geklont" = 11 ] && [ "$ende" = 11 ] || fail "Threads: $geklont gestartet, $ende vor Prozessende beendet (soll 11)"
else echo "SKIP: strace fehlt"; fi

: scope.ungueltig
weise_ab() { # name, Meldung, Rumpf von main
  printf 'import std.scope;\nfn f(): int64 { return 0; }\nfn main(): int64 { var e: int64 := 0; var k := 0; %s return 0; }\n' "$3" > "$TMP/n.lyx"
  if (cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -o n >n.log 2>&1); then fail "$1: angenommen"
  elif ! grep -q "$2" "$TMP/n.log"; then fail "$1: andere Meldung: $(head -3 "$TMP/n.log")"; fi
}
weise_ab "return" "ohne Warten" 'scope e { return 1; }'
weise_ab "break" "ohne Warten" 'while (e < 1) { scope e { break; } }'
weise_ab "spawn ohne scope" "spawn" 'spawn f;'
weise_ab "Variable fehlt" "nix" 'scope nix { spawn f; }'
weise_ab "Schreiben auf Local" "ginge verloren" 'scope e { spawn fn(): int64 { k := 1; return 0; }; }'
weise_ab "Lambda ohne Fehlerwert" "#3173" 'scope e { spawn fn() { }; }'

: scope.grenz
printf 'fn main(): int64 { var scope := 1; var spawn := 2; PrintInt(scope + spawn); return 0; }\n' > "$TMP/w.lyx"
(cd "$TMP" && "$LYXC" w.lyx --std-path="$ROOT" -o w >w.log 2>&1) && [ "$("$TMP/w")" = 3 ] || fail "scope/spawn als Namen"

[ $FAIL = 0 ] && echo "PASS: scope/spawn (#3173)"
exit $FAIL
