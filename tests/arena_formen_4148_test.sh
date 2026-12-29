#!/usr/bin/env bash
# tests/arena_formen_4148_test.sh -- #4148: je Form, in der ein Wert-Struct oder ein
# Element kopierend bzw. nur ueber Felder benutzt wird, darf der Spitzenspeicher mit
# der Zahl der Durchlaeufe nicht wachsen. Die Gegenseite (Werte ueberleben) prueft
# tests/arena_alias_4148_test.sh.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/kopf.lyx" <<'LYX'
import std.io;
type I = struct { v: int64; w: int64; };
type O = struct { sub: I; k: int64; };
type A = struct { f: [8]int64; k: int64; };
type M = struct { x: int64; y: int64; z: int64; w: int64; fn get(): int64 { return self.x; } };
type P = struct { x: int64; y: int64; z: int64; w: int64; };
fn g(p: P): int64 { return p.x; }
fn gm(p: M): int64 { return p.x; }
LYX
form() { printf '%s\n' "$2" > "$TMP/f_$1"; }
form aggO 'fn f(i: int64): int64 { var o: O; o.sub.v := i; o.k := 1; return o.sub.v + o.k; }'
form aggA 'fn f(i: int64): int64 { var o: A; o.f[3] := i; o.k := 1; return o.f[3] + o.k; }'
form arrO 'fn f(i: int64): int64 { var a: [4]O; a[1].sub.v := i; a[1].k := 1; return a[1].sub.v + a[1].k; }'
form meth 'fn f(i: int64): int64 { var a: [4]M; a[1].x := i; return a[1].get() + 1; }'
form arg  'fn f(i: int64): int64 { var a: [4]P; a[1].x := i; return g(a[1]) + 1; }'
form argm 'fn f(i: int64): int64 { var a: [4]M; a[1].x := i; return gm(a[1]) + 1; }'
form ret  'fn e(i: int64): P { var a: [4]P; a[1].x := i; return a[1]; }
fn f(i: int64): int64 { var q: P := e(i); return q.x + 1; }'
form zuw  'fn f(i: int64): int64 { var z: P; var a: [4]P; a[2].x := i; z := a[2]; return z.x + 1; }'
form elem 'fn f(i: int64): int64 { var a: [4]P; a[0].x := i; a[1] := a[0]; return a[1].x + 1; }'
for z in x86_64 arm64 riscv64; do
  case $z in x86_64) r=""; mf="" ;; arm64) r="$QEMU_ARM64"; mf="--target=$z" ;; riscv64) r="$QEMU_RISCV64"; mf="--target=$z" ;; esac
  [ $z = x86_64 ] || [ -n "$r" ] || { echo "SKIP $z: qemu fehlt"; continue; }
  for d in "$TMP"/f_*; do
    n=${d##*/f_}; k=""
    for c in 2000 200000; do
      { cat "$TMP/kopf.lyx" "$d"; echo "fn main(): int64 { var i: int64 := 0; var bad: int64 := 0; while (i < $c) { if (f(i) != i + 1) { bad := bad + 1; } i := i + 1; } PrintInt(bad); return 0; }"; } > "$TMP/m.lyx"
      (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$TMP/m.lyx" $mf -o "$TMP/m") >"$TMP/log" 2>&1 \
        || { echo "FAIL $n $z: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; FAIL=1; break; }
      out=$( (ulimit -c 0 -v 4000000; /usr/bin/time -f %M -o "$TMP/rss" timeout 60 $r "$TMP/m") 2>&1 ); rc=$?
      [ "$rc:$out" = "0:0" ] || { echo "FAIL $n $z N=$c: rc=$rc Ausgabe=$out"; FAIL=1; break; }
      rss=$(tail -1 "$TMP/rss")
      if [ -z "$k" ]; then k=$rss
      elif [ $((rss - k)) -lt 2000 ]; then echo "PASS $n $z: $k -> $rss KB"
      else echo "FAIL $n $z: Speicher waechst $k -> $rss KB"; FAIL=1; fi
    done
  done
done
exit $FAIL
