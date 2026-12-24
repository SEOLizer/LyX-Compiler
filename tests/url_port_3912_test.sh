#!/usr/bin/env bash
# tests/url_port_3912_test.sh — #3912: Build mit Port > 0 starb mit SIGSEGV (mmap
# ohne MAP_PRIVATE). Werte fuer mehrere Ports, Port 0, 100000 Aufrufe unter
# knappem Speicherdeckel.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.url;

fn z(port: int64, o: pchar): void {
  var n: int64 := Build("http"c, "h.com"c, port, "/p"c, o);
  PrintInt(n); PrintStr(" "c); PrintStr(o); PrintStr("\n"c);
}
pub fn main(): int64 {
  var o: pchar := alloc(300) as pchar;
  z(0, o); z(1, o); z(80, o); z(8080, o); z(65535, o);
  var i: int64 := 0;
  while (i < 100000) { Build("http"c, "h.com"c, 8080, "/p"c, o); i := i + 1; }
  PrintStr(URLBuild("http"c, "h"c, 1234567890, ""c, ""c, ""c)); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 40000; timeout 30 "$TMP/p")"; rc=$?
soll="14 http://h.com/p
16 http://h.com:1/p
17 http://h.com:80/p
19 http://h.com:8080/p
20 http://h.com:65535/p
http://h:1234567890"
[ "$rc" = 0 ] && [ "$out" = "$soll" ] || { echo "$out"; echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
