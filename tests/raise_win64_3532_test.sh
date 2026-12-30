#!/usr/bin/env bash
# tests/raise_win64_3532_test.sh -- #3532: std.os raise(sig) win64 (wine) wie Linux.
# raise ist unit-intern (Weg dahin: abort()); der Test macht es in einer KOPIE von std pub.
set -uo pipefail
# Unter nohup und `&` sind SIGHUP/INT/QUIT ignoriert; die Linux-Gegenseite erbt das, wine nicht.
[ -n "${RAISE_SIG:-}" ] || RAISE_SIG=1 exec env --default-signal=HUP,INT,QUIT bash "$0" "$@"
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
command -v wine >/dev/null 2>&1 || { echo "SKIP wine nicht vorhanden -- win64 raise NICHT gemessen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/root"; cp -r "$ROOT/std" "$TMP/root/std"; ln -s "$ROOT/src" "$TMP/root/src"
sed -i 's/^fn raise/pub fn raise/' "$TMP/root/std/os.lyx"
cat > "$TMP/r.lyx" <<'LYX'
import std.os;
import std.io;
fn main(): int64 {
  var c: int64 := GetArg(1) as int64;
  var v: int64 := 1;
  var s: int64 := 0;
  if (peek8(c) == 45) { v := 0 - 1; c := c + 1; }
  while (peek8(c) != 0) { s := s * 10 + peek8(c) - 48; c := c + 1; }
  var r: int64 := raise(v * s);
  PrintStr("ret "c); PrintInt(r); PrintStr("\n"c);
  return 7;
}
LYX
( cd "$TMP" && timeout 300 "$LYXC" --std-path="$TMP/root" r.lyx -o r_l && timeout 300 "$LYXC" --std-path="$TMP/root" --target=win64 r.lyx -o r.exe ) >"$TMP/bau.log" 2>&1 \
  || { echo "FAIL Bau: $(grep -m3 error "$TMP/bau.log")"; exit 1; }
PASS=0; FAIL=0
win() { W="$(cd "$TMP" && WINEDEBUG=-all timeout 60 wine r.exe "$1" 2>/dev/null | tr -d '\r'; exit "${PIPESTATUS[0]}")"; WR=$?; }
gleich() { if [ "$2" = "$3" ]; then echo "PASS raise($1): $2"; PASS=$((PASS+1)); else echo "FAIL raise($1): '$2' statt '$3'"; FAIL=$((FAIL+1)); fi; }
for s in 0 1 2 6 9 15 17 18 23 28 34 64 65 999 -1; do
  L="$(timeout 10 "$TMP/r_l" "$s" 2>/dev/null)"; LR=$?
  win "$s"
  gleich "$s" "$WR $W" "$LR $L"
done
# Halt-Signale (19-22): Linux haelt an, Windows kann das nicht -- Fehler statt Prozessende.
for s in 19 20 21 22; do win "$s"; gleich "$s" "$WR $W" "7 ret -1"; done
echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
