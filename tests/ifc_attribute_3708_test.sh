#!/usr/bin/env bash
# tests/ifc_attribute_3708_test.sh -- IFC-Attribute @confidential, @no_log,
# @local_only und @flow_sink (#3708): gueltige Formen uebersetzen, falsches Ziel,
# Argument, Doppelung und Tippfehler brechen ab; ohne --flow bytegleich.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '%s\n' "$1" > "$TMP/p.lyx"; rm -f "$TMP/p"
  timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" "${@:2}" > "$TMP/p.log" 2>&1; RC=$?; }
geht() { bau "$2"; if [ $RC = 0 ]; then ok "$1"; else nok "$1: rc $RC $(grep -m1 -i error "$TMP/p.log")"; fi; }
abgewiesen() { bau "$2"; if [ $RC != 0 ] && grep -qe "$3" "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC, '$3' fehlt: $(tail -3 "$TMP/p.log")"; fi; }
M='fn main(): int64 { return 0; }'

geht alias    "@confidential
@no_log
@local_only
type Password = pchar;
$M"
geht alias_pub "pub @confidential type Password = int64;
$M"
geht struct_form "@confidential
type K = struct { a: int64; };
$M"
geht struct_nackt "@no_log
struct K { a: int64; }
$M"
geht sink_frei '@flow_sink(kind: "network", data: [0])
fn s(m: pchar) { }
fn main(): int64 { s("x"c); return 0; }'
geht sink_methode 'type C = class { x: int64; @flow_sink(kind: "log", data: [0, 1]) fn s(a: pchar, b: pchar) { } };
fn main(): int64 { return 0; }'
geht sink_extern '@cap(system.exit)
@flow_sink(kind: "log", data: [0])
extern fn puts(s: pchar): int64 link "libc.so.6";
fn main(): int64 { return 0; }'

abgewiesen ziel_fn      "@confidential
fn f() { }
$M" "LYX-IFC-002"
abgewiesen ziel_var     "@no_log
var x: int64 := 0;
$M" "LYX-IFC-002"
abgewiesen ziel_enum    "@local_only
type E = enum { A, B };
$M" "LYX-IFC-002"
abgewiesen ziel_klasse  "@confidential
type C = class { x: int64; };
$M" "LYX-IFC-002"
abgewiesen argument     "@confidential(1)
type P = pchar;
$M" "Attribut nimmt kein Argument"
abgewiesen tippfehler   "@confidental
type P = pchar;
$M" "unbekanntes Attribut"
abgewiesen no_network   "@no_network
type P = pchar;
$M" "unbekanntes Attribut"
abgewiesen doppelt      "@no_log
@no_log
type P = pchar;
$M" "LYX-IFC-001"
abgewiesen sink_ohne    '@flow_sink
fn s(m: pchar) { }
fn main(): int64 { return 0; }' "Attribut verlangt ein Argument"
abgewiesen sink_art     '@flow_sink(kind: "disk", data: [0])
fn s(m: pchar) { }
fn main(): int64 { return 0; }' "LYX-IFC-003"
abgewiesen sink_leer    '@flow_sink(kind: "log", data: [])
fn s(m: pchar) { }
fn main(): int64 { return 0; }' "LYX-IFC-003"
abgewiesen sink_index   '@flow_sink(kind: "log", data: [1])
fn s(m: pchar) { }
fn main(): int64 { return 0; }' "LYX-IFC-004"
abgewiesen sink_typ     '@flow_sink(kind: "log", data: [0])
type P = pchar;
fn main(): int64 { return 0; }' "gilt nur fuer"

# Ohne --flow bytegleich: Attribute aendern das Erzeugnis nicht.
P='type Password = pchar;
fn s(m: pchar) { PrintLn(m); }
fn main(): int64 { var p: Password := "x"c; s(p); return 0; }'
bau "$P"; cp "$TMP/p" "$TMP/ohne"
bau "@confidential
@local_only
$P"
if cmp -s "$TMP/ohne" "$TMP/p"; then ok bytegleich; else nok bytegleich; fi

# Eine .lyu traegt die Kennzeichnung nicht: ablehnen statt still verlieren.
printf '%s\n' 'unit geheim;' '@confidential' 'pub type Password = pchar;' > "$TMP/geheim.lyx"
(cd "$TMP" && timeout 120 "$LYXC" geheim.lyx --std-path="$ROOT" --compile-unit -o geheim.lyu > cu.log 2>&1); RC=$?
if [ $RC != 0 ] && grep -q "LYX-IFC-007" "$TMP/cu.log" && [ ! -e "$TMP/geheim.lyu" ]; then ok compile_unit; else nok "compile_unit: rc $RC $(tail -3 "$TMP/cu.log")"; fi
exit $FAIL
