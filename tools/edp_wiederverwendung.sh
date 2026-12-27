#!/usr/bin/env bash
# #3764: Kennzahl Wiederverwendung gegen Neupruefung. Festes Programm mit acht
# Funktionen (@no_heap); vier rufen den Helfer h1, vier h2. Je Aenderung die
# Summenzeile von tools/evidence_graph.py.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
{
  echo "con K: int64 := 3;"
  echo "fn h1(x: int64): int64 { return x * K; }"
  echo "fn h2(x: int64): int64 { return x + K; }"
  for i in 1 2 3 4 5 6 7 8; do echo "@no_heap fn f$i(a: int64): int64 { return h$((i > 4 ? 2 : 1))(a) + $i; }"; done
  echo "fn main(): int64 { return (f1(0)+f2(0)+f3(0)+f4(0)+f5(0)+f6(0)+f7(0)+f8(0)) * 0; }"
} > basis.lyx
bau() { timeout 120 "$LYXC" "--std-path=$ROOT" p.lyx -o p --evidence-report "$1" >/dev/null 2>&1 || { echo "Bau gescheitert"; exit 1; }; }
cp basis.lyx p.lyx; bau alt.json
while IFS='|' read -r name sed; do
  cp basis.lyx p.lyx; sed -i "$sed" p.lyx; bau neu.json
  echo "$name: $(timeout 60 python3 -I "$ROOT/tools/evidence_graph.py" alt.json neu.json | tail -1)"
done <<'LISTE'
ohne Aenderung|s/^$//
Kommentar|s/^con K/\/\/ neu\ncon K/
ein Helfer|s/return x \* K;/return K * x;/
eine Vertragsfunktion|s/return h1(a) + 1;/return h1(a) + 11;/
Konstante|s/:= 3;/:= 4;/
LISTE
