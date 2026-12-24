#!/usr/bin/env bash
# tests/regex_threads_3915_test.sh — die Maschine hat Modulzustand; ohne Schloss
# geben sich zwei Threads gegenseitig Stapel und Programm frei (Folge von #3915:
# vorher lief die Muster-API ohne geteilte Puffer).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.thread;
import std.regex;

var falsch: int64 := 0;

fn arbeiter(idx: int64): int64 {
  var pr: pchar := alloc(1000) as pchar;
  var l: int64 := RegexCompile("(a|b)+c"c, pr, 1000);
  var i: int64 := 0;
  while (i < 3000) {
    if (RegexSearch("x+(y|z)*w"c, "aaaaxxxyzyzw"c) != 4) { atomic_fetch_add(@falsch, 1); }
    if (RegexSearchCompiled(pr, l, "zzababc"c) != 2) { atomic_fetch_add(@falsch, 1); }
    i += 1;
  }
  return 0;
}

pub fn main(): int64 {
  var a: Thread := ThreadCreate(arbeiter as int64, 0);
  var b: Thread := ThreadCreate(arbeiter as int64, 1);
  var c: Thread := ThreadCreate(arbeiter as int64, 2);
  var d: Thread := ThreadCreate(arbeiter as int64, 3);
  ThreadJoin(a); ThreadJoin(b); ThreadJoin(c); ThreadJoin(d);
  PrintStr("falsch="c); PrintInt(atomic_load(@falsch)); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 2000000; timeout 60 "$TMP/p")"; rc=$?
echo "$out"
[ "$rc" = 0 ] && [ "$out" = "falsch=0" ] || { echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
