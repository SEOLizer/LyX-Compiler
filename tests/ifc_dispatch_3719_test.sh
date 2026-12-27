#!/usr/bin/env bash
# tests/ifc_dispatch_3719_test.sh -- Dispatch, Interfaces, Generika, Funktionszeiger (#3719).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
leck methode 'type C = class { fn sag(s: pchar) { PrintLn(s); } };
fn main(): int64 { var p: Geheim := "g"c; var c: C := new C(); c.sag(p); return 0; }'
leck virtuell 'type B = class { virtual fn sag(s: pchar) { } };
type K = class extends B { override fn sag(s: pchar) { PrintLn(s); } };
fn main(): int64 { var p: Geheim := "g"c; var b: B := new K(); b.sag(p); return 0; }'
leck interface 'type I = interface { fn sag(s: pchar); };
type C = class implements I { fn sag(s: pchar) { PrintLn(s); } };
fn main(): int64 { var p: Geheim := "g"c; var i: I := new C(); i.sag(p); return 0; }'
leck generisch 'fn sag<T>(s: T) { PrintLn(s as pchar); }
fn main(): int64 { var p: Geheim := "g"c; sag<pchar>(p); return 0; }'
leck fnzeiger_ziel 'fn sag(s: pchar) { PrintLn(s); }
fn main(): int64 { var p: Geheim := "g"c; var h: fn(pchar): void := sag; h(p); return 0; }'
offen fnzeiger_offen 'fn nichts(s: pchar) { }
fn ruf(h: fn(pchar): void, s: pchar) { h(s); }
fn main(): int64 { var p: Geheim := "g"c; ruf(nichts, p); return 0; }'
rein virtuell_rein 'type B = class { virtual fn zeig(s: pchar) { } };
type K = class extends B { override fn zeig(s: pchar) { } };
fn main(): int64 { var p: Geheim := "g"c; var b: B := new K(); b.zeig(p); return 0; }'
# Ueber die .lyu-Grenze: die Quelle ist weg.
cat > "$TMP/fern.lyx" <<'Q'
unit fern;
pub type C = class { fn sag(s: pchar) { PrintLn(s); } };
pub fn frei(s: pchar) { PrintLn(s); }
Q
( cd "$TMP" && timeout 120 "$LYXC" fern.lyx --std-path="$ROOT" --compile-unit --flow=explicit -o fern.lyu > cu.log 2>&1 ) || nok "lyu_bau: $(tail -3 "$TMP/cu.log")"
mv "$TMP/fern.lyx" "$TMP/fern.quelle"
leck lyu_frei 'import fern;
fn main(): int64 { var p: Geheim := "g"c; frei(p); return 0; }'
leck lyu_methode 'import fern;
fn main(): int64 { var p: Geheim := "g"c; var c: C := new C(); c.sag(p); return 0; }'
exit $FAIL
