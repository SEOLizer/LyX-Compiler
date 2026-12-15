#!/usr/bin/env bash
# tests/in_rechte_seite_3190_test.sh — `x in` verlangt Bereich, Wertemenge oder Map; alles andere lief
# bisher zur Laufzeit in einen Absturz (#3190).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { rm -f "$TMP/c"; (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" "$@") >"$TMP/c.log" 2>&1; }
gleich() { # name, erwartet (Zeilen durch Leerzeichen); Quelle steht in $TMP/c.lyx
  baue || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?; got="$(echo "$got" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$2 " ]; then ok "$1"; else no "$1" "rc=$rc '$got' statt '$2'"; fi
}
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  
  if 5 in 1..10 { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
gleich bereich "drin"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  
  if 5 in {1, 5, 9} { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
gleich menge "drin"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var m: Map<int64,int64> := {5: 1};
  if 5 in m { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
gleich mapvar "drin"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn mm(): Map<int64,int64> { var d: Map<int64,int64> := {5: 1}; return d; }
fn main(): int64 {
  
  if 5 in mm() { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
gleich mapaufruf "drin"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn mm(): Map<int64,int64> { var d: Map<int64,int64> := {5: 1}; return d; }
fn main(): int64 {
  var m := mm();
  if 5 in m { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
gleich mapabgeleitet "drin"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var m: int64 := { 1: 100, 2: 200 };
  var s: int64 := { 10, 20 };
  var n: int64 := 0;
  if (1 in m) { n := n + 1; }
  if (3 in m) { n := n + 10; }
  if (20 in s) { n := n + 100; }
  PrintLn(n);
  return 0;
}
EOF
gleich map_als_int64_handle "101"
ab() { # name -- Quelle steht in $TMP/c.lyx
  if baue; then no "$1" "uebersetzt, sollte abgewiesen werden"
  elif grep -q '#3190' "$TMP/c.log"; then ok "$1"
  else no "$1" "andere Meldung: $(grep -i error "$TMP/c.log" | head -1)"; fi
}
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  
  if 5 in [1, 5, 9] { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab array_literal
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var a: [3]int64;
  if 5 in a { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab array_var
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var i: int64 := 5;
  if 5 in i { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab int_var
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  
  if 5 in 5 { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab int_literal
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var s: pchar := "x"c;
  if 5 in s { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab zeichenkette
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn f(): int64 { return 5; }
fn main(): int64 {
  
  if 5 in f() { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab int_aufruf
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var i := 2 + 3;
  if 5 in i { PrintLn("drin"); } else { PrintLn("nicht"); }
  return 0;
}
EOF
ab abgeleitet_int

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
