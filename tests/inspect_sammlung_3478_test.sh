#!/usr/bin/env bash
# tests/inspect_sammlung_3478_test.sh -- #3478: Inspect eines dynamischen Arrays bzw.
# einer Map gibt den Inhalt typgerecht aus statt `<Adresse N>` (x86-64, arm64, riscv64).
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/i.lyx" <<'EOL'
var g: array<int64>;
var gm: Map<int64, int64>;
fn show(p: array<pchar>, m: Map<int64, int64>) { Inspect(p); Inspect(m); }
fn main(): int64 {
  var a: array<int64>; push(a, 4); push(a, 5);
  var s: array<pchar>; push(s, "x"c); push(s, "y"c);
  var f: array<f64>; push(f, 1.5);
  var b: array<bool>; push(b, true); push(b, false);
  var n: array<int8>; push(n, 0 - 1);
  var e: array<int64>;
  var m: Map<int64, pchar>; m[3] := "drei"c;
  var k: Map<pchar, f64>; k["a"c] := 2.5;
  var sl := ["u"c, "v"c];
  Inspect(a); Inspect(s); Inspect(f); Inspect(b); Inspect(n); Inspect(e); Inspect(m); Inspect(k); Inspect(sl);
  show(s, gm);
  var na: array<array<int64> >; var nb: array<int64>; push(na, nb); Inspect(na);
  push(g, 1); gm[4] := 5; gm[9] := 6;
  Inspect(g); Inspect(gm);
  return 0;
}
EOL
cat > "$T/soll" <<'EOL'
[Inspect:a] [4, 5]
[Inspect:s] [x, y]
[Inspect:f] [1.500000]
[Inspect:b] [true, false]
[Inspect:n] [-1]
[Inspect:e] []
[Inspect:m] {3: drei}
[Inspect:k] {a: 2.500000}
[Inspect:sl] [u, v]
[Inspect:p] [x, y]
[Inspect:m] {}
[Inspect:na] <Adresse>
[Inspect:g] [1]
[Inspect:gm] {4: 5, 9: 6}
EOL
for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -z "$q" ] && [ "$(uname -m)" != x86_64 ] && continue
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; [ -n "$q" ] && opt=--target=$ziel
    "$LYXC" --std-path=. $opt "$T/i.lyx" -o "$T/i.$ziel" > "$T/log" 2>&1 || { nok "$ziel Bau" "$(tail -3 "$T/log")"; continue; }
    $q "$T/i.$ziel" 2>&1 | sed 's/<Adresse [0-9]*>/<Adresse>/' > "$T/aus"
    cmp -s "$T/aus" "$T/soll" && ok "$ziel" || nok "$ziel" "$(diff "$T/soll" "$T/aus" | head -8)"
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
