#!/usr/bin/env bash
# tests/bereich_parameter_4107_test.sh -- #4107: auf arm64/riscv64 pruefte nur `num` seine Bereichstyp-
# Parameter; freie Funktion, Methode, Konstruktor, Lambda, generische Funktion und Feld nahmen jeden
# Wert. Auf x86 fehlte das Lambda, und `wraps` rechnete am Parameter nicht um.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir -p "$TMP/q"
cat > "$TMP/q/r.lyx" <<'EOF2'
unit q.r;
pub type R = int64 range 0..10;
EOF2
kopf='import q.r;
type W = int64 wraps 0..9;
type S = struct { a: R; };
type K = class { fn Create(x: R) { PrintLn(x); } fn m(x: R): int64 { return x; } };
fn f(x: R): int64 { return x; }
fn w(x: W): int64 { return x; }
fn g<T>(a: T, x: R): int64 { return x; }
fn n(a: int64, b: int64, c: int64, d: int64, e: int64, h: int64, i: int64, j: int64, x: R): int64 { return x; }'
pruefe() {   # <name> <rumpf> <erwartete Ausgabe> <rc>
  printf '%s\nfn main(): int64 { var k: int64 := 7; var z: int64 := 23; var c: K := new K(1); %s return 0; }\n' "$kopf" "$2" > "$TMP/$1.lyx"
  ziele_lauf "$TMP/$1.lyx" --std-path="$ROOT" -I "$TMP"
  for t in x86 arm64 riscv64; do
    eval "o=\$OUT_$t; rc=\$RC_$t"; o="$(echo $o)"
    [ "$o" = "$3" ] && [ "$rc" = "$4" ] && pass "$1 $t" || fail "$1 $t: rc=$rc [$o] $(grep -i error "$TMP/log_$t" | head -2)"
  done
}
M="Bereichstyp R: Wert ausserhalb von 0..10"
innen='PrintLn(f(k)); PrintLn(c.m(k)); PrintLn(g<int64>(1, k)); PrintLn(n(1,1,1,1,1,1,1,1,k)); var l := fn(x: R): int64 { return x; }; PrintLn(l(k)); PrintLn(w(z)); var lw := fn(x: W): int64 { return x; }; PrintLn(lw(z)); var s: S; s.a := k; PrintLn(s.a);'
pruefe innen "$innen" "1 7 7 7 7 7 3 3 7" 0
pruefe frei 'PrintLn(f(z));' "1" 1
pruefe methode 'PrintLn(c.m(z));' "1" 1
pruefe ctor 'var d: K := new K(z);' "1" 1
pruefe generisch 'PrintLn(g<int64>(1, z));' "1" 1
pruefe stapel 'PrintLn(n(1,1,1,1,1,1,1,1,z));' "1" 1
pruefe lambda 'var l := fn(x: R): int64 { return x; }; PrintLn(l(z));' "1" 1
pruefe feld 'var s: S; s.a := z; PrintLn(s.a);' "1" 1
# Die Meldung muss die des Bereichstyps sein, nicht irgendein Abbruch.
cat "$TMP/out_arm64" "$TMP/err_arm64" | grep -c "$M" >/dev/null && pass "Meldung arm64" || fail "Meldung arm64"
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
