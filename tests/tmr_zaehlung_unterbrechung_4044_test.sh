#!/usr/bin/env bash
# tests/tmr_zaehlung_unterbrechung_4044_test.sh -- #4044: ein Signalbehandler, der mitten in
# einem Schreibzugriff auf eine @redundant-Modulvariable liest oder VerifyIntegrity() ruft,
# zaehlt keine Heilung (nichts war verfaelscht). gdb stellt SIGALRM an jeder Befehlsgrenze
# hinter einem Modulvariablen-Zugriff zu. Gegenseite: eine echte Verfaelschung zaehlt 1.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
command -v gdb >/dev/null 2>&1 || { echo "SKIP: gdb fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
for bits in "" --tmr-pruefbits; do
  for beh in 'y := g;' 'VerifyIntegrity();'; do
    for kipp in "" 'poke64(@g + 4096, 9);'; do
      cat > "$TMP/p.lyx" <<LYX
unit main;
import std.io;
import std.signals;
import std.safety;
@redundant var g: int64 := 1;
var y: int64 := 0;
var marke: int64 := 0;
fn h(s: int64) { $beh }
fn main(): int64 {
  SignalSet(SIGALRM, h as int64);
  SignalSendSelf(SIGTRAP);
  g := 2;
  marke := 74565;
  var i: int64 := 0;
  while (i < 100) { i := i + 1; }
  $kipp
  y := g;
  PrintLn(tmr_korrigiert());
  return 0;
}
LYX
      soll=0; [ -n "$kipp" ] && soll=1
      name="${bits:-ohne-bits}/$beh/${kipp:+verfaelscht}"
      if ! "$LYXC" --std-path="$ROOT" $bits "$TMP/p.lyx" -o "$TMP/p" >"$TMP/cc" 2>&1; then
        echo "FAIL $name: $(grep -i error "$TMP/cc" | head -1)"; FAIL=$((FAIL+1)); continue
      fi
      { echo 'run >/dev/null'; i=0; while [ $i -lt 3000 ]; do echo 'x/i $pc'; echo 'stepi'; i=$((i+1)); done; } > "$TMP/spur.gdb"
      ( ulimit -v 3000000; timeout 300 gdb -batch -nx -x "$TMP/spur.gdb" "$TMP/p" >"$TMP/spur" 2>&1 )
      ks="$(grep '^=> ' "$TMP/spur" | awk 'BEGIN{n=0; print 0} /\$0x12345/{gef=1; exit} {n++; if ($0 ~ /\(%rip\)/) print n} END{if(!gef) print "OHNE_MARKE"}')"
      case "$ks" in *OHNE_MARKE*) echo "FAIL $name: Marke nicht erreicht"; FAIL=$((FAIL+1)); continue;; esac
      : > "$TMP/erg"; n=0
      for k in $ks; do
        echo "run >>$TMP/erg"
        [ $k -gt 0 ] && echo "stepi $k"
        echo 'signal SIGALRM'; n=$((n+1))
      done > "$TMP/lauf.gdb"
      ( ulimit -v 3000000; timeout 300 gdb -batch -nx -x "$TMP/lauf.gdb" "$TMP/p" >"$TMP/log" 2>&1 )
      gut="$(grep -cx "$soll" "$TMP/erg")"
      if [ "$gut" = "$n" ] && [ $n -ge 2 ]; then echo "PASS $name ($n Verschraenkungen)"; PASS=$((PASS+1))
      else echo "FAIL $name: $((n-gut)) von $n falsch (soll $soll): $(paste -sd' ' "$TMP/erg")"; FAIL=$((FAIL+1)); fi
    done
  done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
