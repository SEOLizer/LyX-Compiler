#!/usr/bin/env bash
# tests/regex_leck_3266_test.sh — #3266.
#
# regexRunAt legte je Aufruf drei Stapelpuffer und je Schleifendurchlauf einen
# caps-Puffer an und gab keinen frei. Ein Filter ueber viele Texte wuchs ohne
# Grenze (gemessen 16 Seiten je Suche, bei 20000 Suchen 313667 Seiten).
#
# Gemessen wird der residente Speicher (/proc/self/statm) ueber viele Suchen
# desselben kompilierten Musters, und der WERT der Treffer: die Freigabe darf
# die Ergebnisse nicht veraendern.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

cat > "$TMP/rx.lyx" <<'LYX'
import std.io;
import std.regex;

fn rss(): int64 {
  var fd: int64 := open("/proc/self/statm", 0, 0);
  var bb: int64 := alloc(256);
  var n: int64 := read(fd, bb, 255);
  close(fd);
  poke8(bb + n, 0);
  var i: int64 := 0;
  while (peek8(bb + i) != 32) { i := i + 1; }
  i := i + 1;
  var v: int64 := 0;
  while (peek8(bb + i) >= 48 && peek8(bb + i) <= 57) { v := v * 10 + peek8(bb + i) - 48; i := i + 1; }
  free(bb, 256);
  return v;
}

fn main(): int64 {
  var prog: int64 := alloc(8192);
  var n: int64 := RegexCompile("x", prog as pchar, 8192);
  // Treffer und Nichttreffer muessen gleich bleiben, egal wie oft gesucht wird
  var treffer: int64 := RegexSearchCompiledEx(prog as pchar, n, "datei.txt", 1);
  var kein: int64 := RegexSearchCompiledEx(prog as pchar, n, "abc", 1);
  PrintStr("treffer="); PrintIntLn(treffer);
  PrintStr("kein="); PrintIntLn(kein);
  var r: int64 := 0;
  var base: int64 := 0;
  while (r < 2000) {
    RegexSearchCompiledEx(prog as pchar, n, "datei.txt", 1);
    if (r == 100) { base := rss(); }
    r := r + 1;
  }
  PrintStr("zuwachs="); PrintIntLn(rss() - base);
  return 0;
}
LYX

( cd "$ROOT" && "$LYXC" "$TMP/rx.lyx" --std-path=. -o "$TMP/rx" ) > "$TMP/b.log" 2>&1
if [ ! -s "$TMP/rx" ]; then
  no "uebersetzt nicht" "$(grep -i error "$TMP/b.log" | head -1)"
else
  ( cd "$TMP" && ulimit -v 8000000; timeout 120 "$TMP/rx" ) > "$TMP/o.txt" 2>&1
  rc=$?
  if [ $rc -ge 128 ]; then no "Lauf: Absturz rc=$rc" "$(tr '\n' ' ' < "$TMP/o.txt")"
  elif [ $rc -ne 0 ]; then no "Lauf: rc=$rc"
  else
    ist=$(grep '^treffer=' "$TMP/o.txt" | cut -d= -f2)
    if [ "$ist" = "7" ]; then ok "Treffer bleibt: Position 7 nach 'datei.txt'"; else no "Treffer" "ist '$ist', erwartet 7"; fi
    ist=$(grep '^kein=' "$TMP/o.txt" | cut -d= -f2)
    if [ "$ist" = "-1" ]; then ok "Kein Treffer bleibt -1"; else no "Kein Treffer" "ist '$ist', erwartet -1"; fi
    # Vor dem Fix: rund 16 Seiten je Suche, also ~33000 bei 2000 Suchen.
    # Nach dem Fix bleibt der Zuwachs im Rauschen des Laufzeitsystems.
    zuwachs=$(grep '^zuwachs=' "$TMP/o.txt" | cut -d= -f2)
    if [ -n "$zuwachs" ] && [ "$zuwachs" -le 64 ]; then
      ok "2000 Suchen, residenter Zuwachs $zuwachs Seiten (Grenze 64; vorher ~33000)"
    else
      no "2000 Suchen: residenter Zuwachs" "$zuwachs Seiten (Grenze 64)"
    fi
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
