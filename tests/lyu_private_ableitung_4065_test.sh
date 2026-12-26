#!/usr/bin/env bash
# tests/lyu_private_ableitung_4065_test.sh — #4065: private virtuelle Klasse mit
# methodenloser Ableitung endete beim --compile-unit in einer Schleife (alloc-Abbruch).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }
# <name> <pub der Basis> <pub der Ableitung> <Rumpf der Ableitung>
fall() {
  local d="$TMP/$1"; mkdir -p "$d"
  cat > "$d/k3.lyx" <<EOF
unit k3;
$2type A = class { x: int64; virtual fn w(): int64 { return 1; } };
$3type J = class extends A { $4};
type L = class extends J { };
pub fn f(): int64 { var a: A := new J(); var b: A := new L(); var r: int64 := a.w() * 10 + b.w(); dispose a; dispose b; return r; }
EOF
  printf 'import k3;\nfn main(): int64 { return f(); }\n' > "$d/m.lyx"
  if ! (ulimit -v 8000000; timeout 60 "$LYXC" --std-path="$ROOT" --compile-unit "$d/k3.lyx" -o "$d/k3.lyu") >"$d/log" 2>&1; then
    no "$1: compile-unit $(tail -2 "$d/log")"; return; fi
  [ -s "$d/k3.lyu" ] || { no "$1: keine .lyu"; return; }
  # #4101: auch nur ueber die .lyu (mit Objektabbild), ohne die Quelle.
  mkdir -p "$d/nur"; cp "$d/m.lyx" "$d/nur/"
  if (ulimit -v 8000000; timeout 60 "$LYXC" --with-objcode --std-path="$ROOT" --compile-unit "$d/k3.lyx" -o "$d/nur/k3.lyu") >"$d/log" 2>&1 \
     && (cd "$d/nur" && ulimit -v 8000000 && timeout 60 "$LYXC" --std-path="$ROOT" -I. m.lyx -o m) >"$d/log" 2>&1; then
    "$d/nur/m"; rc=$?; [ $rc -eq "$5" ] && echo "PASS $1 (.lyu)" || no "$1 (.lyu): rc=$rc statt $5"
  else no "$1 (.lyu): $(grep -i error "$d/log" | head -2)"; fi
  rm "$d/k3.lyu"
  timeout 60 "$LYXC" "$d/m.lyx" --std-path="$ROOT" -I "$d" -o "$d/m" >"$d/log" 2>&1 || { no "$1: Quelle $(grep -i error "$d/log" | head -2)"; return; }
  "$d/m"; rc=$?
  [ $rc -eq "$5" ] && echo "PASS $1 (Quelle)" || no "$1 (Quelle): rc=$rc statt $5"
}
fall privat_privat "" "" "" 11
fall pub_privat "pub " "" "" 11
fall privat_pub "" "pub " "" 11
fall mit_override "" "" "override fn w(): int64 { return 2; } " 22

# Gleichnamige Klasse im Programm: derselbe Weg beim Einbinden.
d="$TMP/kollision"; mkdir -p "$d"
cat > "$d/k4.lyx" <<'EOF'
unit k4;
type A = class { virtual fn w(): int64 { return 4; } };
type J = class extends A { };
pub fn g(): int64 { var a: A := new J(); return a.w(); }
EOF
cat > "$d/m.lyx" <<'EOF'
import k4;
type J = class { y: int64; };
fn main(): int64 { var j: J := new J(); j.y := 30; return g() + j.y; }
EOF
(ulimit -v 8000000; timeout 60 "$LYXC" "$d/m.lyx" --std-path="$ROOT" -I "$d" -o "$d/m") >"$d/log" 2>&1 || no "kollision: $(tail -2 "$d/log")"
if [ -x "$d/m" ]; then "$d/m"; rc=$?; [ $rc -eq 34 ] && echo "PASS kollision" || no "kollision: rc=$rc statt 34"; fi
exit $FAIL
