#!/usr/bin/env bash
# tests/adresse_weitergereicht_4106_test.sh -- #4106: ein lokales [N]T, dessen Elementadresse an eine
# lesende Funktion ging, wurde auf arm64/riscv64 nie freigegeben. Gemessen wird der Speicher
# (ulimit) UND die Gegenprobe: behaelt der Gerufene die Adresse, bleibt der Block.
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
cat > "$TMP/leck.lyx" <<'EOF2'
fn h(p: int64, n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + peek64(p + i * 8); i += 1; } return s; }
fn durch(p: int64): int64 { poke64(p + 8, 2); return h(p, 6); }
fn f(i: int64): int64 { var par: int64[6]; par[0] := i; return durch(@par[0]); }
fn main(): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 200000) { s := s + f(i); i := i + 1; } PrintLn(s); return 0; }
EOF2
# Hoechststand in KB: ohne Freigabe rund 20000, mit rund 7300 (qemu selbst).
for z in arm64 riscv64; do
  q="$QEMU_ARM64"; [ "$z" = riscv64 ] && q="$QEMU_RISCV64"
  "$LYXC" "$TMP/leck.lyx" --target="$z" -o "$TMP/leck.$z" > "$TMP/log" 2>&1 || { fail "$z: Bau"; continue; }
  o="$(/usr/bin/time -f %M -o "$TMP/kb" timeout 60 "$q" "$TMP/leck.$z")"; kb="$(tail -1 "$TMP/kb")"
  [ "$o" = 20000300000 ] && pass "$z: Wert" || fail "$z: Wert [$o]"
  [ "$kb" -lt 12000 ] && pass "$z: Speicher ${kb} KB" || fail "$z: Speicher ${kb} KB"
done
# Gegenproben: die Adresse ueberlebt den Aufruf -- ein zweites Array darf sie nicht ueberschreiben.
cat > "$TMP/behalt.lyx" <<'EOF2'
var g: int64 := 0;
var ablage: int64 := 0;
fn zurueck(p: int64): int64 { return p; }
fn global(p: int64) { g := p; }
fn ablegen(p: int64) { poke64(@ablage, p); }
fn indirekt(p: int64) { global(p + 0); }
fn a(): int64 { var x: int64[6]; x[0] := 11; return zurueck(@x[0]); }
fn b() { var x: int64[6]; x[0] := 22; global(@x[0]); }
fn c() { var x: int64[6]; x[0] := 33; ablegen(@x[0]); }
fn d() { var x: int64[6]; x[0] := 44; indirekt(@x[0]); }
fn muell() { var y: int64[6]; y[0] := 99; PrintLn(y[0]); }
fn main(): int64 {
  var r: int64 := a(); muell(); PrintLn(peek64(r));
  b(); muell(); PrintLn(peek64(g));
  c(); muell(); PrintLn(peek64(ablage));
  d(); muell(); PrintLn(peek64(g));
  return 0;
}
EOF2
ziele_lauf "$TMP/behalt.lyx" --std-path="$ROOT"
for z in arm64 riscv64; do
  eval "o=\$OUT_$z; rc=\$RC_$z"; o="$(echo $o)"
  [ "$o" = "99 11 99 22 99 33 99 44" ] && [ "$rc" = 0 ] && pass "$z: behaltene Adresse bleibt" || fail "$z: rc=$rc [$o] $(grep -i error "$TMP/log_$z" | head -2)"
done
# Der Ruf meint NICHT die gleichnamige freie Funktion: Import neben Methode, verdeckendes Local,
# verdeckender Parameter; dazu defer (Freigabe erst danach).
mkdir -p "$TMP/q"
printf 'unit q.z;\nvar g: int64 := 0;\npub fn h(p: int64) { g := p; }\npub fn lies(): int64 { return peek64(g); }\n' > "$TMP/q/z.lyx"
M='fn muell() { var y: int64[6]; y[0] := 99; PrintLn(y[0]); }'
printf 'import q.z;\ntype K = class { fn h(p: int64): int64 { return peek64(p); } };\nfn a() { var x: int64[6]; x[0] := 11; h(@x[0]); }\n%s\nfn main(): int64 { a(); muell(); PrintLn(lies()); return 0; }\n' "$M" > "$TMP/n1.lyx"
printf 'fn h(p: int64): int64 { return peek64(p); }\nfn zurueck(p: int64): int64 { return p; }\nfn a(): int64 { var x: int64[6]; x[0] := 22; var h := zurueck; return h(@x[0]); }\n%s\nfn main(): int64 { var r: int64 := a(); muell(); PrintLn(peek64(r)); return 0; }\n' "$M" > "$TMP/n2.lyx"
printf 'fn k(p: int64): int64 { return peek64(p); }\nfn zurueck(p: int64): int64 { return p; }\nfn h(p: int64, k: fn(int64): int64): int64 { return k(p); }\nfn a(): int64 { var x: int64[6]; x[0] := 33; return h(@x[0], zurueck); }\n%s\nfn main(): int64 { var r: int64 := a(); muell(); PrintLn(peek64(r)); return 0; }\n' "$M" > "$TMP/n3.lyx"
printf 'fn h(p: int64) { PrintLn(peek64(p)); }\nfn a() { var x: int64[6]; x[0] := 44; defer h(@x[0]); muell(); }\n%s\nfn main(): int64 { a(); return 0; }\n' "$M" > "$TMP/n4.lyx"
for f in "n1 99 11" "n2 99 22" "n3 99 33" "n4 99 44"; do
  set -- $f
  ziele_lauf "$TMP/$1.lyx" --std-path="$ROOT" -I "$TMP"
  for z in arm64 riscv64; do
    eval "o=\$OUT_$z; rc=\$RC_$z"; o="$(echo $o)"
    [ "$o" = "$2 $3" ] && [ "$rc" = 0 ] && pass "$1 $z" || fail "$1 $z: rc=$rc [$o] $(grep -i error "$TMP/log_$z" | head -2)"
  done
done
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
