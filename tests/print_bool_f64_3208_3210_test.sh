#!/usr/bin/env bash
# tests/print_bool_f64_3208_3210_test.sh — Print nach dem statischen Typ: bool als true/false (#3208),
# f64 als Zahl statt als Bitmuster (#3210) -- je Herkunft des Werts.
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
var g: bool := true;
var gf: f64 := 1.5;
con C: bool := true;
type S = struct { b: bool; a: [2]bool; };
fn rb(): bool { return true; }
type K = class { fn M(): bool { return true; } };
fn main(): int64 {
  var b: bool := true; var x: int64 := 3; var s: S; s.b := true; s.a[0] := true;
  var k: K := new K(); var arr: [2]bool; arr[0] := true;
  var inf := x > 1;
  Print("lit="); PrintLn(true);
  Print("var="); PrintLn(b);
  Print("cmp="); PrintLn(1 == 1);
  Print("and="); PrintLn(b && x > 1);
  Print("or="); PrintLn(b || b);
  Print("not="); PrintLn(!b);
  Print("in="); PrintLn(x in 1..5);
  Print("between="); PrintLn(x between 1 and 5);
  Print("global="); PrintLn(g);
  Print("con="); PrintLn(C);
  Print("field="); PrintLn(s.b);
  Print("elem="); PrintLn(arr[0]);
  Print("fieldelem="); PrintLn(s.a[0]);
  Print("call="); PrintLn(rb());
  Print("method="); PrintLn(k.M());
  Print("cast="); PrintLn(x as bool);
  Print("inferred="); PrintLn(inf);
  Print("paren="); PrintLn((x != 3));
  Print("fgt="); PrintLn(fGt(1.0, 0.5));
  Print("gf="); PrintLn(gf);
  Print("sqrt="); PrintLn(sqrt(4.0));
  Print("fabs="); PrintLn(fAbs(0.0 - 2.5));
  Print("ffloor="); PrintLn(fFloor(2.5));
  return 0;
}
EOF
gleich herkuenfte "lit=true var=true cmp=true and=true or=true not=false in=true between=true global=true con=true field=true elem=true fieldelem=true call=true method=true cast=true inferred=true paren=false fgt=1 gf=1.500000 sqrt=2.000000 fabs=2.500000 ffloor=2.000000"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
var g: int64 := 1;
fn ri(): int64 { return 1; }
fn main(): int64 {
  var i: int64 := 1; var a: [2]int64; a[0] := 1; var inf := i + 1;
  PrintLn(1); PrintLn(i); PrintLn(g); PrintLn(ri()); PrintLn(a[0]); PrintLn(i & 1); PrintLn(inf);
  return 0;
}
EOF
gleich ganzzahlen_bleiben "1 1 1 1 1 1 2"

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
