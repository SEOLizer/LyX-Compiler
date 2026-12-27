#!/usr/bin/env bash
# tests/edp_effektvertraege_3755_test.sh -- #3755: @no_heap und @no_network.
# Je Fall: PASS am Belegbericht, FAIL/UNPROVEN mit Meldung und ohne Erzeugnis.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { printf '%s\n' "$1" > c.lyx; rm -f c ev.json; timeout 60 "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o c ${2:-} > log 2>&1; }
kurz() { grep -m3 -E 'PERF|rror' log; }
fehler() { # name programm text
  lauf "$2"
  if [ $? != 0 ] && [ ! -e c ] && grep -qF -- "$3" log; then ok; else no "$1" "$(kurz)"; fi
}
# beleg <name> <programm> <art>...: baut, und je Art steht PASS/STATIC_BOUND im Bericht
beleg() {
  local n="$1"; lauf "$2" "--evidence-report ev.json" || { no "$n" "$(kurz)"; return; }
  shift 2
  if python3 -I -c 'import json,sys
o={x["kind"]:x for x in json.load(open("ev.json"))["obligations"]}
sys.exit(0 if all(k in o and o[k]["status"]=="PASS" and o[k]["evidence_kind"]=="STATIC_BOUND" for k in sys.argv[1:]) else 1)' "$@"
  then ok; else no "$n" "Bericht ohne PASS fuer $*"; fi
}

M='fn main(): int64 { return f(0) * 0; }'
fn() { printf '%s\n%s fn f(a: int64): int64 { %s }\n%s' "$1" "$2" "$3" "$M"; }   # vorspann attribute rumpf
B='@no_heap @no_network'
REIN='var s: int64 := 0; var i: int64 := 0; while (i < a) { s := s + i; i := i + 1; } return s;'

# ── reine Funktion: PASS ──────────────────────────────────────────────────
fehler "geschachtelt" "$(fn '' '' '@no_network fn g(x: int64): int64 { return x; } return g(a);')" "f.g: @no_network nicht beweisbar"
beleg "rein" "$(fn '' "$B" "$REIN")" no_heap no_network
beleg "rein, Methode" "type C = class { @no_heap @no_network fn m(a: int64): int64 { return a; } };
var O: C;
fn main(): int64 { return 0; }" no_heap no_network

# ── @no_heap ist max_heap: 0 ──────────────────────────────────────────────
E='import std.alloc;'
fehler "nur Fehlerpfad" "$(fn "$E" @no_heap 'if (a < 0) { var p: int64 := alloc(8); return p; } return a;')" "LYX-PERF-002: f: @no_heap verletzt: Speicheranforderung erreichbar, Pfad f -> alloc"
H2='fn h2(a: int64): pchar { return IntToStr(a); }
fn h1(a: int64): pchar { return h2(a); }'
fehler "Heap ueber zwei Helfer" "$(fn "$H2" @no_heap 'var t: pchar := h1(a); return a;')" "Pfad f -> h1 -> h2"
# vom Codegen erzeugte Anforderungen: nie PASS
heap() { fehler "Heap: $1" "$(fn "${3:-}" @no_heap "$2")" "@no_heap verletzt"; }
heap "Zeichenketten-+" 'var s: pchar := "a"c; var t: pchar := s + "b"c; return StrLen(t);'
heap "IntToStr"        'var t: pchar := IntToStr(a); return a;'
heap "StrSub"          'var t: pchar := StrSub("abc"c, 0, a); return a;'
heap "StrTrim"         'var t: pchar := StrTrim(" a "c); return a;'
heap "grosses Array"   'var x: int64[5000]; x[a] := 1; return x[3];'
heap "dynamisches Array" 'var x: array := [1, 2]; push(x, a); return len(x);'
heap "array<T>.push"   'var x: array<int64>; x.push(a); return a;'
heap "leeres Array"    'var x: int64[] := []; return a;'
heap "Klassenwert"     'var c: C; c.v := a; return c.v;' 'type C = class { v: int64; };'
heap "new"             'var c: C := new C(); dispose c; return a;' 'type C = class { v: int64; };'
heap "Enum mit Wert"   'var e: E := E.A(a); match e { case E.A(v) => { return v; } case E.B => { return 0; } }' 'enum E { A(int64), B }'
heap "Map-Literal"     'var m: Map<int64,int64> := {1: a}; return m[1];'
heap "Map-Zuweisung"   'var m: Map<int64,int64>; m[a] := 1; return a;'
heap "Set-Literal"     'var m: Set<int64> := {1, a}; return a;'
heap "Set.add"         'var m: Set<int64>; m.add(a); return a;'
heap "pool"            'var s: int64 := 0; pool { s := a; } return s;' "$E"
heap "Closure"         'var h: closure(int64): int64 := fn(x: int64): int64 { return x + a; }; return h(1);'
heap "Closure-Argument" 'return g(fn(x: int64): int64 { return x + a; });' 'fn g(h: closure(int64): int64): int64 { return h(1); }'
heap "Teilbereich"     'var x: int64[4] := [1,2,3,4]; var y := x[1..3]; return a;' 'import std.ansicht;'
fehler "Funktionszeiger" "$(fn '' @no_heap 'var h: fn(int64): int64 := fn(x: int64): int64 { return x + 1; }; return h(1);')" "LYX-PERF-003"
fehler "Rekursion" "$(fn 'fn g(n: int64): int64 { if (n <= 0) { return 0; } return g(n - 1); }' @no_heap 'return g(a);')" "Rekursion ueber g"

# ── @no_network ───────────────────────────────────────────────────────────
N='fn h2(a: int64): int64 { return sys_socket(2, 1, 0); }
fn h1(a: int64): int64 { return h2(a); }'
fehler "Netz ueber zwei Helfer" "$(fn "$N" @no_network 'if (a < 0) { return h1(a); } return a;')" "LYX-PERF-002: f: @no_network verletzt: Netzwerkzugriff erreichbar, Pfad f -> h1 -> h2"
fehler "unbekannt extern" "$(fn '@cap(system.exit)
extern fn fremd(x: int64): int64 link "libc.so.6";' @no_network 'return fremd(a);')" "LYX-PERF-003: f: @no_network nicht beweisbar: extern-Aufruf (FFI) 'fremd'"
fehler "unbekannt extern, no_heap" "$(fn '@cap(system.exit)
extern fn fremd(x: int64): int64 link "libc.so.6";' @no_heap 'return fremd(a);')" "extern-Aufruf (FFI) 'fremd'"
fehler "Rekursion, Netz" "$(fn 'fn g(n: int64): int64 { if (n <= 0) { return 0; } return g(n - 1); }' @no_network 'return g(a);')" "@no_network nicht beweisbar: Rekursion"
fehler "Funktionszeiger, Netz" "$(fn '' @no_network 'var h: fn(int64): int64 := fn(x: int64): int64 { return x + 1; }; return h(1);')" "@no_network nicht beweisbar"
fehler "execve" "$(fn '' @no_network 'if (a < 0) { sys_execve("/bin/true"c, 0, 0); } return a;')" "Start eines fremden Programms, Pfad f"
# fremder Deskriptor in einem Programm mit Socket: nie PASS
MS='fn main(): int64 { return f(sys_socket(2, 1, 0)); }'
fehler "read auf Socket" "@no_network fn f(s: int64): int64 { var b: int64[4]; return read(s, b as int64 as pchar, 8); }
$MS" "Deskriptor kann ein Socket sein, Pfad f"
L='import std.net.socket;'
fehler "read ueber die Bibliothek" "$L
@no_network fn f(c: TCPConn): int64 { return TCPConnRead(c, \"x\"c, 1); }
fn main(): int64 { var l: TCPListener := TCPListenerNew(); return f(TCPListenerAccept(l)); }" "Deskriptor kann ein Socket sein, Pfad f -> TCPConnRead"
voll='fn f(s: int64): int64 {'; i=0; while [ $i -lt 210 ]; do voll="$voll write(s, \"x\"c, 1);"; i=$((i+1)); done
fehler "mehr als 200 Schreibstellen" "@no_network fn g(s: int64): int64 { write(s, \"x\"c, 1); return 0; }
$voll return 0; }
@no_network fn h(s: int64): int64 { write(s, \"y\"c, 1); return 0; }
fn main(): int64 { var s: int64 := sys_socket(2, 1, 0); return f(s) + g(s) + h(s); }" "h: @no_network nicht beweisbar"
beleg "read ohne Socket" "@no_network fn f(s: int64): int64 { var b: int64[4]; if (s > 9) { return read(s, b as int64 as pchar, 8) + read(0, b as int64 as pchar, 8); } return 0; }
fn main(): int64 { return f(0); }" no_network
beleg "read aus open neben Socket" "@no_network fn f(a: int64): int64 { var b: int64[4]; var fd: int64 := open(\"/dev/null\"c, 0, 0); return read(fd, b as int64 as pchar, 8) * 0; }
fn main(): int64 { var s: int64 := sys_socket(2, 1, 0); return f(s); }" no_network
# verdeckter Bibliotheksaufruf ueber zwei Helfer
fehler "Bibliothek ueber zwei Helfer" "$L
fn h2(a: int64): int64 { var l: TCPListener := TCPListenerNew(); return a; }
fn h1(a: int64): int64 { return h2(a); }
@no_network fn f(a: int64): int64 { return h1(a); }
$M" "@no_network verletzt: Netzwerkzugriff erreichbar, Pfad f -> h1 -> h2 -> TCPListenerNew"

# Heap ist kein Netz, Netz ist kein Heap
beleg "Heap ohne Netz" "$(fn '' @no_network 'var t: pchar := IntToStr(a); return a;')" no_network
beleg "Netz ohne Heap" "$(fn '' @no_heap 'if (a < 0) { return sys_socket(2, 1, 0); } return a;')" no_heap

# ── Zusammenspiel mit @performance, beide Reihenfolgen ───────────────────
S='if (a < 0) { return sys_socket(2, 1, 0); } var t: pchar := IntToStr(a); return a;'
for attr in '@no_heap @performance(max_stack: 1) @no_network' '@performance(max_stack: 1) @no_heap @no_network' '@no_network @no_heap @performance(max_stack: 1)'; do
  lauf "$(fn '' "$attr" "$S")"
  if grep -q '@no_heap verletzt' log && grep -q '@no_network verletzt' log && grep -q 'max_stack 1 B ueberschritten' log; then ok; else no "$attr" "$(kurz)"; fi
done
beleg "@no_heap neben max_heap: 0" "$(fn '' '@no_heap @performance(max_heap: 0)' "$REIN")" no_heap max_heap
fehler "kein Schluessel" "$(fn '' '@performance(no_network: 0)' 'return a;')" "unbekannter Schluessel"
fehler "doppelt" "$(fn '' '@no_network @no_network' 'return a;')" "steht doppelt"
lauf "$(fn '' '@no_network' 'return a;')" "--target=arm64"
if [ $? != 0 ] && grep -qF "@no_network an f: Ziel nicht unterstuetzt" log; then ok; else no "arm64" "$(kurz)"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL = 0 ]
