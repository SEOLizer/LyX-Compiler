#!/usr/bin/env bash
# tests/match_bindung_2827_test.sh -- #2827: bindende Muster in match.
# Wert je Bindung (Skalar, pchar, f64, Feld narrow/packed/Struct, Tupel), Guard,
# Verweis-Lesart sichtbarer Namen, Sichtbereich je Arm; einfache Bindung auch auf
# arm64/riscv64 (qemu) und aus importierter Unit. Vor dem Fix: "match-Muster ist
# weder Konstante noch lokale Variable".
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/voll.lyx" <<'LYX'
import std.io;
type I = struct { x: int64; };
type P = struct { t: int64; s: pchar; f: f64; n: int8; in1: I; };
type K = packed struct { a: int8; b: int32; c: int8; };
con ZWEI: int64 := 2;
var gV: int64 := 9;
enum C { R, G, B }
fn top(v: int64): int64 {
  var loc: int64 := 5;
  match v {
    case 0 => { return 100; }
    case ZWEI => { return 200; }
    case loc => { return 300; }
    case gV => { return 400; }
    case x if x > 50 => { return x + 1000; }
    case x => { return x * 2; }
  }
}
fn expr(v: int64): int64 { var r: int64 := match v { case 1 => 11; case y => y + 1; }; return r; }
fn st(p: P): int64 {
  match p {
    case P { t: 1, f: _, s: name } => { PrintStr(name); return 1; }
    case P { t: a, n: 1 } => { return 77; }
    case P { t: a, s: b, f: c, n: d, in1: e } if a > 3 => {
      PrintStr(b); PrintStr(" "c); PrintInt(c as int64); PrintStr(" "c); PrintInt(d); PrintStr(" "c); PrintInt(e.x); PrintStr(" "c);
      return a;
    }
    case _ => { return 0; }
  }
}
fn pk(k: K): int64 {
  match k { case K { b: 70000, a: q, c: r } => { return q * 100 + r; } case _ => { return -1; } }
}
fn tu(a: int64, b: int64): int64 {
  var t := (a, b);
  var loc: int64 := 4;
  match t {
    case (loc, q) if q > 10 => { return q; }
    case (loc, q) => { return q + 1; }
    case (x, y) => { return x * 10 + y; }
  }
}
fn sv(s: pchar): int64 { match 3 { case z => { PrintStr(s); } } var z: int64 := 8; return z; }
fn pc(): int64 { var s: pchar := "hallo"c; match s { case w => { PrintStr(w); return 1; } } }
fn fl(): int64 { var f: f64 := 2.5; match f { case g => { return (g * 4.0) as int64; } } }
fn two(): int64 {
  var a: int64 := 0;
  match 1 { case n => { a := n; } }
  var s: pchar := "q"c;
  match s { case n => { PrintStr(n); } }
  return a;
}
fn nested(v: int64): int64 {
  match v { case 1 => { match v { case m => { return m; } } } case m => { match m { case k => { return k + m; } } } }
}
fn lam(v: int64): int64 { match v { case m => { var g := fn(q: int64): int64 { return q + m; }; return g(1); } } }
fn main(): int64 {
  PrintInt(top(0)); PrintStr(" "c); PrintInt(top(2)); PrintStr(" "c); PrintInt(top(5)); PrintStr(" "c); PrintInt(top(9)); PrintStr(" "c); PrintInt(top(60)); PrintStr(" "c); PrintInt(top(7)); PrintStrLn(""c);
  PrintInt(expr(1)); PrintStr(" "c); PrintInt(expr(4)); PrintStrLn(""c);
  PrintInt(st(P { t: 1, s: "eins "c })); PrintStrLn(""c);
  PrintInt(st(P { t: 9, n: 1 })); PrintStrLn(""c);
  PrintInt(st(P { t: 4, s: "vier"c, f: 6.0, n: 100, in1: I { x: 3 } })); PrintStrLn(""c);
  PrintInt(st(P { t: 2 })); PrintStrLn(""c);
  PrintInt(pk(K { a: 7, b: 70000, c: 5 })); PrintStrLn(""c);
  PrintInt(tu(4, 20)); PrintStr(" "c); PrintInt(tu(4, 3)); PrintStr(" "c); PrintInt(tu(1, 2)); PrintStrLn(""c);
  PrintInt(sv("sv"c)); PrintInt(pc()); PrintInt(fl()); PrintStrLn(""c);
  PrintInt(two()); PrintStr(" "c); PrintInt(nested(1)); PrintInt(nested(3)); PrintStr(" "c); PrintInt(lam(5)); PrintStrLn(""c);
  return 0;
}
LYX
cat > "$TMP/skalar.lyx" <<'LYX'
import std.io;
fn top(v: int64): int64 {
  match v { case 0 => { return 100; } case x if x > 50 => { return x + 1000; } case x => { return x * 2; } }
}
fn ex(v: int64): int64 { var r: int64 := match v { case 1 => 11; case y => y + 1; }; return r; }
fn pc(): int64 { var s: pchar := "hallo "c; match s { case w => { PrintStr(w); return 1; } } }
fn two(): int64 { var a: int64 := 0; match 1 { case n => { a := n; } } var s: pchar := "q "c; match s { case n => { PrintStr(n); } } return a; }
fn main(): int64 {
  PrintInt(top(0)); PrintStr(" "c); PrintInt(top(60)); PrintStr(" "c); PrintInt(top(7)); PrintStr(" "c); PrintInt(ex(1)); PrintStr(" "c); PrintInt(ex(4)); PrintStr(" "c);
  PrintInt(pc()); PrintStr(" "c); PrintInt(two()); PrintStrLn(""c); return 0;
}
LYX
cat > "$TMP/u2.lyx" <<'LYX'
pub fn uf(v: int64): int64 { match v { case 1 => { return 1; } case z => { return z * 2; } } }
LYX
cat > "$TMP/imp.lyx" <<'LYX'
import std.io;
import u2;
fn main(): int64 { PrintInt(uf(4)); PrintStrLn(""c); return 0; }
LYX
EXP_voll=$'100 200 300 400 1060 14\n11 5\neins 1\n77\nvier 6 100 3 4\n0\n705\n20 4 12\nsv8hallo110\nq1 16 6'
EXP_skalar='100 1060 14 11 5 hallo 1 q 1'
EXP_imp='8'

lauf() { # name, ziel, qemu
  local args=(); [ -n "$2" ] && args=(--target="$2")
  if ! "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -I "$TMP" "${args[@]}" -o "$TMP/$1.bin" >"$TMP/c.log" 2>&1; then
    no "$1 ${2:-x86-64}" "uebersetzt nicht: $(grep -i error "$TMP/c.log" | head -1)"; return; fi
  local got exp="EXP_$1"; got="$(timeout 10 $3 "$TMP/$1.bin" 2>&1)"
  if [ "$got" = "${!exp}" ]; then ok "$1 ${2:-x86-64}"; else no "$1 ${2:-x86-64}" "'$got'"; fi
}
lauf voll "" ""
lauf skalar "" ""
lauf imp "" ""
for z in arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  if command -v "${z#*:}" >/dev/null; then
    lauf skalar "${z%:*}" "${z#*:}"; lauf imp "${z%:*}" "${z#*:}"
  else echo "SKIP ${z%:*}: kein ${z#*:}"; fi
done

HDR='type P = struct { t: int64; u: int64; a: int64[]; }; enum C { R, G }'
weist() { # name, anweisungen, meldung
  printf '%s\nfn main(): int64 { %s }\n' "$HDR" "$2" > "$TMP/n.lyx"
  local out rc; out="$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && grep -qF -- "$3" <<<"$out"; then ok "$1"; else no "$1" "rc=$rc"; fi
}
weist "Zuweisung an Bindung"   'match 1 { case x => { x := 2; } } return 0;'  "binding not allowed"
weist "Verbund-Zuweisung"      'match 1 { case x => { x += 2; } } return 0;'  "binding not allowed"
weist "doppelt im Struct"      'var p: P; match p { case P { t: a, u: a } => {} } return 0;' "doppelt gebunden"
weist "doppelt im Tupel"       'var t := (1,2); match t { case (a, a) => {} } return 0;' "doppelt gebunden"
weist "Zweig nach Bindung"     'match 1 { case x => {} case _ => {} } return 0;' "nicht erreichbar"
weist "nach dem Arm unsichtbar" 'match 1 { case x => {} } return x;'         "undefined symbol 'x'"
weist "qualifiziert bindet nie" 'match 1 { case C.Nix => {} } return 0;'     "weder Konstante noch"
weist "Array-Feld"             'var p: P; match p { case P { a: q } => {} } return 0;' "ohne bindbaren Typ"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
