#!/bin/bash
# #3684: Zielmengen indirekter Aufrufe (Funktionszeiger, virtuell, Interface,
# Generik, Thread) unter --capability-profile=strict: abgeschlossen = PASS mit
# Zielen, verbotener Effekt = FAIL mit Pfad, entkommener/fremder Wert = UNPROVEN.
# Dazu --gc-functions: ungenannte Methoden fallen samt Effekten weg.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
T=$(mktemp -d)
F=0
ok()  { echo "PASS $1"; }
bad() { echo "FAIL $1"; F=$((F+1)); tail -12 "$T/log"; }

# bau name rc muster [schalter] -- Quelle auf stdin
bau() {
  cat > "$T/p.lyx"
  timeout 120 "$LYXC" --std-path=. --capability-profile=strict ${4:-} "$T/p.lyx" -o "$T/p" >"$T/log" 2>&1
  local rc=$?
  if [ "$rc" = "$2" ] && grep -q -- "$3" "$T/log"; then ok "$1"; else bad "$1 (rc=$rc, erwartet $2 und '$3')"; fi
}

bau "Funktionszeiger: PASS mit Zielen" 0 "Ziele abgeschlossen 'f'.*apply.*: dbl" <<'EOF'
unit p;
@capabilities([system.exit])
import std.io;
fn dbl(x: int64): int64 { return x * 2; }
fn apply(f: fn(int64): int64, x: int64): int64 { return f(x); }
fn main(): int64 { var g: fn(int64): int64 := dbl; PrintInt(apply(g, 3)); return 0; }
EOF
[ -x "$T/p" ] && [ "$(timeout 10 "$T/p")" = 6 ] && ok "Funktionszeiger: Lauf" || bad "Funktionszeiger: Lauf"

bau "Funktionszeiger: verbotenes Ziel ist FAIL mit Pfad" 1 "CDC001" <<'EOF'
unit p;
@capabilities([system.exit])
@forbid([fs.delete])
import std.io;
fn weg(x: int64): int64 { unlink("/nirgends"c); return x; }
fn apply(f: fn(int64): int64, x: int64): int64 { return f(x); }
fn main(): int64 { return apply(weg, 3); }
EOF
grep -q 'main.*-> weg' "$T/log" && ok "Pfad zum Ziel genannt" || bad "Pfad zum Ziel genannt"

bau "Zahl als Funktionszeiger bleibt offen" 1 "Funktionszeiger offen bei 'apply'" <<'EOF'
unit p;
@capabilities([system.exit])
import std.io;
fn dbl(x: int64): int64 { return x * 2; }
fn apply(f: fn(int64): int64, x: int64): int64 { return f(x); }
fn main(): int64 { var n: int64 := 4096; return apply(n, 3) + apply(dbl, 1); }
EOF

bau "Zeiger ohne Anfangswert bleibt offen" 1 "CDC004" <<'EOF'
unit p;
@capabilities([system.exit])
import std.io;
fn main(): int64 { var g: fn(int64): int64; return g(1); }
EOF

bau "entkommen an fremde extern fn ist offen" 1 "UNPROVEN extern-Aufruf" <<'EOF'
unit p;
@capabilities([system.exit])
extern fn atexit(f: fn(int64): int64): int32 link "libc.so.6";
fn dbl(x: int64): int64 { return x * 2; }
fn main(): int64 { atexit(dbl); return 0; }
EOF

bau "virtuell: PASS" 0 "Ziele abgeschlossen 'W'.*alle Umsetzungen" <<'EOF'
unit p;
@capabilities([system.exit, system.memory.heap])
import std.io;
type A = class { virtual fn W(): int64 { return 1; } };
type B = class extends A { override fn W(): int64 { PrintStr("b"c); return 2; } };
fn main(): int64 { var a: A := new B(); PrintInt(a.W()); return 0; }
EOF

bau "virtuell: verbotene Umsetzung ist FAIL" 1 "CDC001" <<'EOF'
unit p;
@capabilities([system.exit, system.memory.heap])
@forbid([fs.delete])
type A = class { virtual fn W(): int64 { return 1; } };
type B = class extends A { override fn W(): int64 { unlink("/nirgends"c); return 2; } };
fn main(): int64 { var a: A := new B(); return a.W(); }
EOF

bau "Interface: PASS" 0 "Ziele abgeschlossen 'W'" <<'EOF'
unit p;
@capabilities([system.exit, system.memory.heap])
import std.io;
type I = interface { fn W(): int64; };
type A = class implements I { fn W(): int64 { return 1; } };
fn ruf(i: I): int64 { return i.W(); }
fn main(): int64 { var a: A := new A(); return ruf(a) - 1; }
EOF

bau "Interface: verbotene Umsetzung ist FAIL" 1 "CDC001" <<'EOF'
unit p;
@capabilities([system.exit, system.memory.heap])
@forbid([fs.delete])
import std.io;
type I = interface { fn W(): int64; };
type A = class implements I { fn W(): int64 { unlink("/nirgends"c); return 1; } };
fn ruf(i: I): int64 { return i.W(); }
fn main(): int64 { var a: A := new A(); return ruf(a) - 1; }
EOF

bau "Generik: PASS" 0 "CDC-Ergebnis: PASS" <<'EOF'
unit p;
@capabilities([system.exit])
fn gleich<T>(x: T): T { return x; }
fn main(): int64 { return gleich<int64>(1) - 1; }
EOF

bau "Generik: verbotener Effekt ist FAIL" 1 "CDC001" <<'EOF'
unit p;
@capabilities([system.exit])
@forbid([fs.delete])
fn weg<T>(x: T): T { unlink("/nirgends"c); return x; }
fn main(): int64 { return weg<int64>(1); }
EOF

faden() { # name des Einstiegsarguments
  cat <<EOF
unit p;
@capabilities([process.fork, memory.mmap, system.exit, io.wait, system.memory.heap, system.time, system.env, fs.read, process.signal])
import std.thread;
fn work(a: int64): int64 { return 0; }
fn main(): int64 { var n: int64 := work as int64; var t: Thread := ThreadCreate($1, 0); ThreadJoin(t); return 0; }
EOF
}
faden "work as int64" | bau "Thread-Einstieg als Name: abgeschlossen" 0 "Ziele abgeschlossen '_indirect_call_1'"
grep -q "UNPROVEN Aufruf ueber Funktionszeiger" "$T/log" && bad "Thread: kein offener Zeigeraufruf" || ok "Thread: kein offener Zeigeraufruf"
faden "n" | bau "Thread-Einstieg als Zahl: UNPROVEN" 1 "UNPROVEN Aufruf ueber Funktionszeiger/Callback '_indirect_call_1'"

# Bibliothek: offene Welt.
cat > "$T/p.lyx" <<'EOF'
unit p;
pub fn apply(f: fn(int64): int64, x: int64): int64 { return f(x); }
EOF
timeout 120 "$LYXC" --std-path=. --capability-profile=strict --compile-unit "$T/p.lyx" -o "$T/p.lyu" >"$T/log" 2>&1
[ $? != 0 ] && grep -q CDC004 "$T/log" && ok "--compile-unit: Callback-Parameter bleibt offen" || bad "--compile-unit offen"

# Methoden entfernen: die ungenannte Methode bringt fs.delete mit.
cat > "$T/m.lyx" <<'EOF'
unit p;
@capabilities([system.exit, system.memory.heap])
@forbid([fs.delete])
import std.io;
type A = class {
  fn Lebt(): int64 { return 7; }
  fn Tot(): int64 { unlink("/nirgends"c); return 1; }
  virtual fn TotV(): int64 { unlink("/nirgends"c); return 2; }
};
fn main(): int64 { var a: A := new A(); PrintInt(a.Lebt()); return 0; }
EOF
timeout 120 "$LYXC" --std-path=. --capability-profile=strict "$T/m.lyx" -o "$T/m" >"$T/log" 2>&1
[ $? != 0 ] && grep -q CDC001 "$T/log" && ok "ohne --gc-functions: Methode zaehlt (CDC001)" || bad "ohne gc: CDC001"
timeout 120 "$LYXC" --std-path=. --capability-profile=strict --gc-functions "$T/m.lyx" -o "$T/m" >"$T/log" 2>&1
rc=$?
[ $rc = 0 ] && [ "$(timeout 10 "$T/m")" = 7 ] && ok "--gc-functions: PASS und Lauf" || bad "--gc-functions (rc=$rc)"
if grep -aq 'entfernte Methode A.Tot' "$T/m" && ! grep -aq '/nirgends' "$T/m"; then ok "Rumpf samt Literal entfernt"; else bad "Rumpf entfernt"; fi

# Implizit gerufene Methoden bleiben: Konstruktor, Operator, property.
cat > "$T/i.lyx" <<'EOF'
unit p;
import std.io;
type V = class {
  n: int64;
  fn Create(x: int64) { self.n := x; }
  fn Add(o: V): V { return new V(self.n + o.n); }
  fn Lies(): int64 { return self.n; }
  property Wert: int64 read Lies;
};
con FUENF: int64 := 5;
type W = class { fn Plus(a: int64 = FUENF): int64 { return a + 1; } };
fn main(): int64 {
  var a: V := new V(1);
  var b: V := a + new V(2);
  var w: W := new W();
  PrintInt(b.Wert * 10 + w.Plus());
  return 0;
}
EOF
timeout 120 "$LYXC" --std-path=. --gc-functions "$T/i.lyx" -o "$T/i" >"$T/log" 2>&1
[ $? = 0 ] && [ "$(timeout 10 "$T/i")" = 36 ] && ok "implizite Aufrufe ueberleben --gc-functions" || bad "implizite Aufrufe ($(timeout 10 "$T/i" 2>&1))"

echo "cdc_ziele_3684: $F FAIL"
[ "$F" -eq 0 ]
