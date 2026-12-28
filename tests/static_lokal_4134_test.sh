#!/usr/bin/env bash
# tests/static_lokal_4134_test.sh — #4134: ein funktionslokales `static` behaelt
# seinen Wert (bis 1.3.16A je Aufruf neu belegt). Gemessen wird der WERT auf
# x86_64, arm64 und riscv64, dazu die beiden Ablehnungen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/st_u.lyx" <<'EOF'
unit st_u;
pub fn uf(): int64 { static n: int64 := 0; n := n + 1; return n; }
EOF
cat > "$TMP/st.lyx" <<'EOF'
import st_u;
var glob: int64 := 100;
fn f(): int64 { static n: int64 := 0; n := n + 1; return n; }
fn g(): int64 { static n: int64 := 40; n += 2; return n; }
fn sh(): int64 { static glob: int64 := 1; glob := glob * 2; return glob; }
fn untyped(): int64 { static n := 5; n++; return n; }
fn nc(): int64 { static n: int64 := glob + 1; n := n + 1; return n; }
fn arr(): int64 { static a: [3]int64; static i: int64; a[i] := i + 7; i := i + 1; return a[0]*100 + a[1]*10 + a[2]; }
fn shadow(k: int64): int64 { static v: int64 := 3; if (k > 0) { var v: int64 := 50; v := v + 1; return v; } v := v + 1; return v; }
fn innerBlk(): int64 { var r: int64 := 0; var j: int64 := 0; while (j < 4) { static c: int64 := 0; c := c + 1; r := c; j := j + 1; } return r; }
type K = class {
  x: int64;
  fn m(): int64 { static c: int64 := 0; c := c + 1; return c; }
};
fn gen<T>(x: T): int64 { static c: int64 := 0; c := c + 1; return c; }
fn str(): int64 { static s: pchar := "ab"; static q: int64 := 0; q := q + 1; return q + peek8(s) as int64; }
fn main(): int64 {
  PrintInt(f()); PrintInt(f()); PrintInt(f()); PrintStr(" "c);
  PrintInt(g()); PrintInt(g()); PrintStr(" "c);
  PrintInt(sh()); PrintInt(sh()); PrintInt(glob); PrintStr(" "c);
  PrintInt(untyped()); PrintInt(untyped()); PrintStr(" "c);
  PrintInt(nc()); PrintInt(nc()); PrintStr(" "c);
  arr(); arr(); PrintInt(arr()); PrintStr(" "c);
  PrintInt(shadow(1)); PrintInt(shadow(0)); PrintInt(shadow(0)); PrintStr(" "c);
  PrintInt(innerBlk()); PrintInt(innerBlk()); PrintStr(" "c);
  var a := new K(); var b := new K(); PrintInt(a.m()); PrintInt(b.m()); PrintStr(" "c);
  PrintInt(gen<int64>(1)); PrintInt(gen<int64>(2)); PrintStr(" "c);
  PrintInt(str()); PrintInt(str()); PrintStr(" "c);
  PrintInt(uf()); PrintInt(uf());
  PrintLn(""c);
  return 0;
}
EOF
cat > "$TMP/ty.lyx" <<'EOF'
type K = class { x: int64; };
fn o(): int64 { static k := new K(); k.x := k.x + 3; return k.x; }
fn u(): int64 { static a := 1.5; static s := "xy"; static b := true; static c := 'A'; static m := -3; static g := -2.5;
  a := a + 1.0; PrintLn(a); PrintLn(s); PrintLn(b); PrintLn(c); PrintLn(m); PrintLn(g); return 0; }
fn main(): int64 { o(); PrintLn(o()); u(); return 0; }
EOF
cat > "$TMP/init.lyx" <<'EOF'
type K = class { x: int64; };
fn f(): int64 { static n: int64 := 0; n := n + 1; return n; }
fn o(): int64 { static k := new K(); k.x := k.x + 3; return k.x; }
var g: int64 := f();
fn main(): int64 { PrintInt(g); PrintInt(f()); PrintInt(o()); PrintInt(o());
  fn inner(): int64 { static z: int64 := 1; z := z * 3; return z; }
  PrintInt(inner()); PrintInt(inner()); return 0; }
EOF

pruefe() {  # name, datei, soll (Zeilen mit | getrennt)
  local t r aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=$t -I "$TMP" "$TMP/$2" -o "$TMP/p" ) >"$TMP/bl.log" 2>&1; then
      nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -i 'error' "$TMP/bl.log"))"; continue
    fi
    case $t in linux) r="";; arm64) r="$QEMU_ARM64";; riscv) r="$QEMU_RISCV64";; esac
    aus="$(timeout 30 $r "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=$?
    if [ "$aus" = "$3" ] && [ "$rc" = "0" ]; then ok "$1 [$t]"; else nok "$1 [$t]: [$aus] rc=$rc statt [$3]"; fi
  done
}

pruefe "Werte bleiben" st.lyx "123 4244 24100 67 102103 789 5145 48 12 12 9899 12|"
pruefe "Typ aus Literal und new" ty.lyx "6|2.500000|xy|true|65|-3|-2.500000|"
pruefe "Initialisierung vor Modulvariable" init.lyx "123639"

abweisen() {  # name, quelle, meldung
  printf '%s\n' "$2" > "$TMP/n.lyx"
  if ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n" ) >"$TMP/n.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "$3" "$TMP/n.log"; then ok "$1: abgewiesen"
  else nok "$1: andere Meldung ($(grep -m1 -i error "$TMP/n.log"))"; fi
}
abweisen "Anfangswert aus Parameter" 'fn f(k: int64): int64 { static n: int64 := k; return n; } fn main(): int64 { return f(1); }' "keinen Parameter"
abweisen "Anfangswert aus Local" 'fn main(): int64 { var k: int64 := 1; static n: int64 := k + 1; return n; }' "keinen Parameter"
abweisen "ohne Typ, Aufruf" 'fn d(): f64 { return 2.5; } fn main(): int64 { static n := d(); return 0; }' "static ohne Typ"

echo "static_lokal_4134: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
