#!/usr/bin/env bash
# tests/num_attribute_3661_test.sh — #3661: @wcet, @stack_limit, @flight_crit,
# @dal mit num. Je Attribut: zugelassen nur mit wirkender Pruefung
# (sonst rot), Gegenbeispiel abgewiesen. @energy bleibt NUM005 (#4104: @integrity/@redundant sind zugelassen).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
CSV="$ROOT/tests/data/num/degrees.csv"
bau() { printf '%s\n' "$1" > "$TMP/f.lyx"; rm -f "$TMP/a"; timeout 90 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -o "$TMP/a" "${@:2}" > "$TMP/log" 2>&1; }
fehlt() { grep -i 'error\|num' "$TMP/log" | head -3; }
baut() { local n="$1"; if bau "$2" "${@:3}"; then ok "$n"; else no "$n" "$(fehlt)"; fi; }
weist() { local n="$1" t="$2"; bau "$3" "${@:4}"; local rc=$?
  if [ $rc -ne 0 ] && [ ! -e "$TMP/a" ] && grep -qF -- "$t" "$TMP/log"; then ok "$n"; else no "$n" "rc=$rc $(fehlt)"; fi; }
lauf() { "$TMP/a" > "$TMP/o" 2>&1; local rc=$?; [ $rc -eq "$2" ] && ok "$1" || no "$1" "rc=$rc statt $2 $(head -2 "$TMP/o")"; }

A='@accuracy(abs: 0.000001, rel: 0.0)'
P='@numeric(mode: precision, bits: 53)'
AD='@numeric(mode: adaptive, bits: 24, max_bits: 53)'
FX='@numeric(mode: fixed, width: 32, frac: 19)'
F='fn d(raw: int8): f64 { var x: num := raw as num; var t: num := 10; return (x / t) as f64; }'
M='fn main(): int64 { if (d(5) == 0.5) { return 42; } return 1; }'

# ── @wcet ────────────────────────────────────────────────────────────────
for p in "$P" "$FX"; do
  if bau "$A $p @wcet(1) $F"$'\n'"$M"; then ok "wcet statisch ($p)"; lauf "wcet statisch Wert" 42; else no "wcet statisch" "$(fehlt)"; fi
done
# adaptiv: n = 3 Operationen, 1 Division -> 2 x (3 + 4) = 14
weist "wcet adaptiv 13 zu klein" "@wcet(14)" "$A $AD @wcet(13) $F"$'\n'"$M"
if bau "$A $AD @wcet(14) $F"$'\n'"$M"; then ok "wcet adaptiv 14"; lauf "wcet adaptiv Wert" 42; else no "wcet adaptiv 14" "$(fehlt)"; fi
baut "wcet-Aufrufer zaehlt die num-Schranke" "$A $AD @wcet(14) $F"$'\n''@wcet(15) fn main(): int64 { if (d(5) == 0.5) { return 42; } return 1; }'
weist "wcet-Aufrufer zu klein" "@wcet" "$A $AD @wcet(14) $F"$'\n''@wcet(5) fn main(): int64 { if (d(5) == 0.5) { return 42; } return 1; }'

# ── @stack_limit ─────────────────────────────────────────────────────────
belegt() { sed -n 's/.*belegt \([0-9]*\) Byte.*/\1/p' "$TMP/log" | head -1; }
bau "$A $P @stack_limit(16) $F"$'\n'"$M"; grep -q 'stack_limit(16) verletzt' "$TMP/log" && ok "stack_limit zu klein statisch" || no "stack klein" "$(fehlt)"
for p in "$P" "$AD"; do
  bau "$A $p @stack_limit(16) $F"$'\n'"$M"
  # Rahmenmeldung bzw. Kettenmeldung: die kleinste zulaessige Schranke durch Verdoppeln suchen.
  lo=16; hi=65536
  while [ $((hi - lo)) -gt 1 ]; do mid=$(((lo + hi) / 2)); if bau "$A $p @stack_limit($mid) $F"$'\n'"$M"; then hi=$mid; else lo=$mid; fi; done
  if [ "$p" = "$P" ]; then stat=$hi; else adapt=$hi; fi
done
bau "$A $AD @stack_limit($adapt) $F"$'\n'"$M" && { ok "stack_limit adaptiv $adapt"; lauf "stack_limit adaptiv Wert" 42; } || no "stack adaptiv" "$(fehlt)"
# Die Laufzeitpruefung traegt zwei Felder int64[256]: zusammen mehr als 4096 Byte.
[ "$adapt" -ge $((stat + 4096)) ] && ok "stack_limit zaehlt die Helfer (statisch $stat, adaptiv $adapt)" || no "Helfer fehlen" "statisch $stat adaptiv $adapt"
# Deklarationen VOR der num-Funktion: die Helfer duerfen nicht verloren gehen.
weist "stack_limit zaehlt die Helfer auch hinter anderen Deklarationen" "die Aufrufkette belegt" 'type Raw = int64 range -9..9;'$'\n'"$A $AD @stack_limit(200) $F"$'\n'"$M"
# #4087: dieselbe Kettensumme auf den IR-Zielen, samt Laufzeithelfern der adaptiven Fassung.
for z in arm64 riscv64 lyxos; do
  bau "$A $AD @stack_limit(65536) $F"$'\n'"$M" --target=$z && ok "stack_limit adaptiv $z grosszuegig" || no "stack $z gross" "$(fehlt)"
  bau "$A $AD @stack_limit(200) $F"$'\n'"$M" --target=$z; grep -q '@stack_limit(200) verletzt' "$TMP/log" && ok "stack_limit adaptiv $z zu klein" || no "stack $z klein" "$(fehlt)"
  bau "$A $AD @stack_limit(4096) $F"$'\n'"$M" --target=$z; grep -q 'die Aufrufkette belegt' "$TMP/log" && ok "stack_limit zaehlt die Helfer ($z)" || no "Helfer fehlen $z" "$(fehlt)"
done

# ── @flight_crit ─────────────────────────────────────────────────────────
for p in "$P" "$FX"; do
  if bau "$A $p @flight_crit $F"$'\n'"$M"; then ok "flight_crit statisch"; lauf "flight_crit Wert" 42; else no "flight_crit" "$(fehlt)"; fi
done
weist "flight_crit adaptiv" "NUM005" "$A $AD @flight_crit $F"$'\n'"$M"
weist "flight_crit ruft adaptive" "adaptive num-Funktionen" "$A $AD $F"$'\n''@flight_crit fn g(): f64 { return d(5); }'$'\n''fn main(): int64 { return 0; }'
baut "flight_crit ruft statische" "$A $P $F"$'\n''@flight_crit fn g(): f64 { return d(5); }'$'\n''fn main(): int64 { return 0; }'
# nachgewiesene Pruefung bleibt: Divisor null bricht ab, kein ungepruefter Wert.
bau "$A $P @flight_crit fn d(a: int8): f64 { var x: num := a as num; var t: num := 1; return (t / x) as f64; }"$'\n''fn main(): int64 { var y: f64 := d(0); return 3; }' \
  && { "$TMP/a" > "$TMP/o" 2>&1; rc=$?; [ $rc -ne 3 ] && [ $rc -ne 0 ] && ok "flight_crit Divisor null bricht ab (rc $rc)" || no "Divisor" "rc=$rc"; } || no "Divisor Bau" "$(fehlt)"
# Keine verdeckte Allokation: kein mmap waehrend der num-Funktion.
if command -v strace >/dev/null; then
  bau "$A $P @flight_crit $F"$'\n''fn main(): int64 { var i: int64 := 0; var s: f64 := 0.0; while (i < 2000) { s := s + d(5); i := i + 1; } return 0; }' \
    && { strace -f -e trace=execve,mmap,brk "$TMP/a" > "$TMP/st" 2>&1; n=$(grep -c '^mmap(\|^brk(' "$TMP/st"); grep -q '^execve(' "$TMP/st" && [ "$n" -le 3 ] && ok "flight_crit ohne Allokation ($n mmap/brk)" || no "Allokation" "$n"; } || no "Bau strace" "$(fehlt)"
fi

# Importierte Unit: dieselben Schranken, sonst gelten sie nur in der Wurzel.
cd "$TMP"   # Importe werden im Arbeitsverzeichnis gesucht
unit() { printf '%s\n' "unit $1;" "$2" > "$TMP/$1.lyx"; }
unit us "$A $AD @stack_limit(200) pub fn dS(a: int8): f64 { var x: num := a as num; return (x / 10) as f64; }"
weist "stack_limit adaptiv in importierter Unit" "NUM005" 'import us;'$'\n''fn main(): int64 { var y: f64 := dS(5); return 0; }'
unit uf "$A $AD fn dF(a: int8): f64 { var x: num := a as num; return (x / 10) as f64; }"$'\n''@flight_crit pub fn g(): f64 { return dF(5); }'
weist "flight_crit ruft adaptive in importierter Unit" "adaptive num-Funktionen" 'import uf;'$'\n''fn main(): int64 { var y: f64 := g(); return 0; }'
cd "$ROOT"
weist "NUM001 nennt die Funktion" "Funktion: ohneprofil" "$A fn ohneprofil(a: int8): f64 { var x: num := a as num; return x as f64; }"$'\n''fn main(): int64 { return 0; }'

# ── @energy: keine eigene Pruefung, also NUM005 ─────────────────────────
for p in "$P" "$FX" "$AD"; do weist "energy an num" "NUM005" "$A $p @energy(1) $F"$'\n'"$M"; done
weist "energy unit-weit" "NUM005" '@energy(1);'$'\n'"$A $P $F"$'\n'"$M"

# #4136: die Optimierungsschalter koennen einen num-Rumpf nicht erreichen.
for o in '@fp_contract(true)' '@fp_reassoc(true)'; do weist "$o an num" "NUM005" "$A $P $o $F"$'\n'"$M"; done

# ── @dal ─────────────────────────────────────────────────────────────────
N='@dal(B) @accuracy(abs: 0.000001) @numeric(mode: precision, bits: 53)'
baut "dal statisch" "$N $F"$'\n''@dal(B) fn main(): int64 { if (d(5) == 0.5) { return 42; } return 1; }'
weist "dal-Aufruf in schwaechere Stufe" "weniger streng eingestuft" "@dal(C) $A $P $F"$'\n''@dal(A) fn main(): int64 { if (d(5) == 0.5) { return 42; } return 1; }'
weist "dal adaptiv" "NUM005" "@dal(C) $A $AD $F"$'\n'"$M"

# ── @flight_crit, @wcet ueber alle 2001 Eingaben ────────────────
lang() { # <attribute> <profil> <m> <e>
  sed -e "s/@PROFIL@/$1 $2/" -e "s/@M@/$3/" -e "s/@E@/$4/" "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/lang.lyx"
  "$LYXC" "$TMP/lang.lyx" --std-path="$ROOT" -o "$TMP/lang" > "$TMP/log" 2>&1 && "$TMP/lang" "$CSV" 2>&1 | tail -1; }
[ "$(lang "@flight_crit @wcet(1)" "$P" 6 'f[7]')" = "zeilen 2001 falsch 0" ] && ok "flight_crit+wcet 2001 Werte" || no "2001" "$(fehlt)"

# main(argc, argv) unter @flight_crit und @integrity(mode: scrubbed): der Handler-Einbau
# in main ueberschrieb rdi/rsi.
printf '%s\n' 'import std.io;' '@flight_crit fn f(a: f64): f64 { return a; }' \
  'fn main(argc: int64, argv: pchar): int64 { PrintInt(argc); PrintStr(" "c); PrintStr(peek64(argv + 8) as pchar); return 0; }' > "$TMP/arg.lyx"
printf '%s\n' '@integrity(mode: scrubbed, interval: 100)' 'unit sc;' 'import std.io;' \
  'fn main(argc: int64, argv: pchar): int64 { PrintInt(argc); PrintStr(" "c); PrintStr(peek64(argv + 8) as pchar); return 0; }' > "$TMP/sc.lyx"
for q in arg sc; do
  "$LYXC" "$TMP/$q.lyx" --std-path="$ROOT" -o "$TMP/$q" > "$TMP/log" 2>&1 && [ "$("$TMP/$q" hallo)" = "2 hallo" ] && ok "argv $q" || no "argv $q" "$(fehlt)"
done

# ── bleibt abgewiesen ────────────────────────────────────────────────────
weist "redundant(register) an num-Variable" "NUM005" "$A $P fn d(raw: int8): f64 { @redundant(register) var x: num := raw as num; return x as f64; }"$'\n'"$M"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
