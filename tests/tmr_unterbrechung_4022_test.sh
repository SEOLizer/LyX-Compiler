#!/usr/bin/env bash
# tests/tmr_unterbrechung_4022_test.sh -- @redundant-Modulvariable und Unterbrechung (#4022).
# Echtes Signal (SIGALRM), zugestellt von gdb an jeder Befehlsgrenze, an der sich der Stand
# der Kopien aendert. Aufgezaehlt: Operation (Schreiben, Lesen, Sweep) x Behandler (liest,
# schreibt 3, Sweep) x --tmr-pruefbits x vorab gekippte Kopie (keine, A, B, C). Bei hoechstens
# einer gekippten Kopie darf ein Schreibzugriff des Behandlers nicht verloren gehen.
# #4044: auch die beiden frueher offenen Faelle. Ein Schreibzugriff ersetzt eine gekippte
# Kopie vorab (sonst Abbruch 1/1/1 beim lesenden Behandler); die CRC-Heilung zweier Kopien
# nutzt cmpxchg (sonst ging der Schreibzugriff des Behandlers verloren).
# Vor dem Fix rot: VerifyIntegrity und der CRC-Voter schrieben alle drei Kopien zurueck.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v gdb >/dev/null 2>&1 || { echo "SKIP: gdb fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

for bits in ohne mit; do
  SW=""; [ $bits = mit ] && SW="--tmr-pruefbits"
  for op in schreiben lesen sweep; do
    case $op in schreiben) OP='g := 2;';; lesen) OP='x := g;';; sweep) OP='VerifyIntegrity();';; esac
    for beh in lesen schreiben sweep; do
      case $beh in lesen) HB='y := g;';; schreiben) HB='g := 3;';; sweep) HB='VerifyIntegrity();';; esac
      for kipp in nein A B C AB; do
        [ $kipp = AB ] && [ $bits = ohne ] && continue   # zwei gekippte Kopien heilt nur der CRC
        case $kipp in nein) KP="";; A) KP='poke64(@g, 9);';; B) KP='poke64(@g + 4096, 9);';; C) KP='poke64(@g + 8192, 9);';; AB) KP='poke64(@g, 9); poke64(@g + 4096, 7);';; esac
        # Erlaubter Endwert: schreibt der Behandler, gilt 3 (beim unterbrochenen Schreiben auch 2).
        soll="1"; [ $op = schreiben ] && soll="2"
        [ $beh = schreiben ] && { soll="3"; [ $op = schreiben ] && soll="2|3"; }
        cat > "$TMP/p.lyx" <<LYX
unit main;
import std.io;
import std.signals;
@redundant var g: int64 := 1;
var x: int64 := 0;
var y: int64 := 0;
var marke: int64 := 0;
fn h(s: int64) { $HB }
fn main(): int64 {
  SignalSet(SIGALRM, h as int64);
  $KP
  SignalSendSelf(SIGTRAP);
  $OP
  marke := 74565;
  var i: int64 := 0;
  while (i < 100) { i := i + 1; }
  PrintLn(IntToStr(g));
  return 0;
}
LYX
        name="$bits/$op/beh=$beh/gekippt=$kipp"
        if ! "$LYXC" --std-path="$ROOT" $SW "$TMP/p.lyx" -o "$TMP/p" >"$TMP/cc" 2>&1; then
          echo "FAIL $name: Uebersetzung: $(grep -i error "$TMP/cc" | head -1)"; FAIL=$((FAIL+1)); continue
        fi
        # Spur: Befehle bis zur Marke. Nur hinter Zugriffen auf Modulvariablen (%rip) aendert
        # sich, was der Behandler sieht; die CRC-Schleife dazwischen ist gleichwertig.
        { echo 'run >/dev/null'; i=0; while [ $i -lt 4000 ]; do echo 'x/i $pc'; echo 'stepi'; i=$((i+1)); done; } > "$TMP/spur.gdb"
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
        gut="$(grep -cxE "$soll" "$TMP/erg")"
        if [ "$gut" = "$n" ] && [ $n -ge 2 ]; then
          echo "PASS $name ($n Verschraenkungen)"; PASS=$((PASS+1))
        else
          echo "FAIL $name: $((n-gut)) von $n Verschraenkungen falsch (soll $soll): $(paste -sd' ' "$TMP/erg")"; FAIL=$((FAIL+1))
        fi
      done
    done
  done
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
