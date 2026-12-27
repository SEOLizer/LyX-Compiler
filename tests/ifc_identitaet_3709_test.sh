#!/usr/bin/env bash
# tests/ifc_identitaet_3709_test.sh -- gekennzeichnete type-Aliase sind eigene
# Typen (#3709): je Zuweisungsweg eine Gegenprobe (Grundtyp bleibt erlaubt) und
# eine Ablehnung (anderer gekennzeichneter Typ). Aliase ohne Attribut wie vorher.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '%s\n' "$1" > "$TMP/p.lyx"
  timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/p" > "$TMP/p.log" 2>&1; RC=$?; }
geht() { bau "$T
$2"; if [ $RC = 0 ]; then ok "$1"; else nok "$1: $(grep -m1 -i error "$TMP/p.log")"; fi; }
nicht() { bau "$T
$2"; if [ $RC != 0 ] && grep -q "anderer benannter Typ" "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(grep -m1 -i error "$TMP/p.log")"; fi; }

T='@confidential
type Password = pchar;
@no_log
type ApiKey = pchar;
type Kopie = Password;
type Name = pchar;'

# je Weg: Grundtyp -> geschuetzt und zurueck erlaubt, geschuetzt A -> B nicht
geht  init_grund   'fn main(): int64 { var p: Password := "x"c; var s: pchar := p; var q: Password := s; return 0; }'
nicht init         'fn main(): int64 { var p: Password := "x"c; var k: ApiKey := p; return 0; }'
geht  zuw_grund    'fn main(): int64 { var p: Password := "x"c; var s: pchar := "y"c; s := p; p := s; return 0; }'
nicht zuw          'fn main(): int64 { var p: Password := "x"c; var k: ApiKey := "y"c; k := p; return 0; }'
geht  param_grund  'fn f(s: pchar) { } fn g(p: Password) { }
fn main(): int64 { var p: Password := "x"c; var s: pchar := "y"c; f(p); g(s); g(p); return 0; }'
nicht param        'fn g(k: ApiKey) { } fn main(): int64 { var p: Password := "x"c; g(p); return 0; }'
geht  ret_grund    'fn f(p: Password): pchar { return p; } fn g(p: pchar): Password { return p; }
fn main(): int64 { return 0; }'
nicht ret          'fn f(p: Password): ApiKey { return p; } fn main(): int64 { return 0; }'
geht  feld_grund   'type W = struct { k: ApiKey; s: pchar; };
fn main(): int64 { var p: Password := "x"c; var w: W; w.s := p; w.k := "y"c; return 0; }'
nicht feld         'type W = struct { k: ApiKey; };
fn main(): int64 { var p: Password := "x"c; var w: W; w.k := p; return 0; }'
geht  modul_grund  'var g: Password := "x"c;
fn main(): int64 { var s: pchar := g; return 0; }'
nicht modul_zuw    'var g: ApiKey := "x"c;
fn main(): int64 { var p: Password := "x"c; g := p; return 0; }'
# Cast ist die ausdrueckliche Umwandlung (die Kennzeichnung folgt dem Wert: #3710).
geht  cast         'fn main(): int64 { var p: Password := "x"c; var k: ApiKey := p as ApiKey; return 0; }'
# Alias ohne Attribut auf einen geschuetzten Typ behaelt ihn.
geht  alias_weiter 'fn main(): int64 { var p: Password := "x"c; var k: Kopie := p; p := k; return 0; }'
nicht alias_kopie  'fn main(): int64 { var p: Kopie := "x"c; var k: ApiKey := p; return 0; }'
# Aliase ohne Attribut bleiben durchsichtig.
geht  durchsichtig 'type Ort = pchar;
fn f(o: Ort) { } fn main(): int64 { var n: Name := "x"c; var o: Ort := n; f(n); var p: Password := n; return 0; }'
geht  operator     'fn main(): int64 { var p: Password := "x"c; var s: pchar := p + "y"c; return 0; }'

# Importierte Typen (Quelle).
printf '%s\n' 'unit geheim;' '@confidential' 'pub type Password = pchar;' '@confidential' 'pub type Token = pchar;' \
  'pub fn holen(): Password { return "x"c; }' > "$TMP/geheim.lyx"
T='import geheim;'
geht  import_grund 'fn main(): int64 { var p: Password := holen(); var s: pchar := p; return 0; }'
nicht import       'fn main(): int64 { var p: Password := "x"c; var t: Token := p; return 0; }'
exit $FAIL
