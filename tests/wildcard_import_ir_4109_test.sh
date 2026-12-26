#!/usr/bin/env bash
# tests/wildcard_import_ir_4109_test.sh -- #4109: der IR-Weg las `import w.*;` als Datei w.lyx
# ("Import nicht lesbar"); Funktionen, Typen, con und pub var der Units fehlten.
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
mkdir -p "$TMP/w/tief"
cat > "$TMP/w/a.lyx" <<'EOF2'
unit w.a;
pub type S = struct { a: int64; };
pub con K: int64 := 5;
pub var v: int64 := 2;
pub type C = class { n: int64; fn Get(): int64 { return self.n; } };
pub fn fa(): int64 { return 1; }
EOF2
printf 'unit w.b;\nimport w.a;\npub fn fb(): int64 { return fa() + 1; }\n' > "$TMP/w/b.lyx"
printf 'unit w.tief.c;\npub fn fc(): int64 { return 3; }\n' > "$TMP/w/tief/c.lyx"
# Eine zweite Unit, die den Wildcard selbst weiterfuehrt.
printf 'unit m;\nimport w.*;\npub fn summe(): int64 { return fa() + fb() * 10 + fc() * 100; }\n' > "$TMP/m.lyx"
cat > "$TMP/p.lyx" <<'EOF2'
import w.*;
fn main(): int64 {
  var s: S; s.a := 3; var c: C := new C(); c.n := 4; v := v + 4;
  PrintLn(fa() + fb() * 10 + fc() * 100 + s.a * 1000 + c.Get() * 10000 + K * 100000 + v * 1000000);
  return 0;
}
EOF2
printf 'import m;\nfn main(): int64 { PrintLn(summe()); return 0; }\n' > "$TMP/t.lyx"
for f in "p 6543321" "t 321"; do
  set -- $f
  ziele_lauf "$TMP/$1.lyx" --std-path="$ROOT" -I "$TMP"
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z; rc=\$RC_$z"
    [ "$o" = "$2" ] && [ "$rc" = 0 ] && ! grep -q "nicht lesbar" "$TMP/log_$z" && pass "$1 $z" || fail "$1 $z: rc=$rc [$o] $(grep -iE "error|warn" "$TMP/log_$z" | head -2)"
  done
done
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
