#!/usr/bin/env bash
# tests/dec_lauf_test.sh — #3694: erster Zielpfad x86-64 (Meilenstein Stufe 1).
# Sensorbeispiel mit precision 53 laeuft, der Schaltpfad ist der Ganzzahlvergleich
# (byteweise gleich `raw >= 203` von Hand, -O0 und Vorgabe), andere Profile DEC007.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# prog <datei> <numeric> <abs> <bedingungs-praefix> <bedingung>
prog() {
  cat > "$1" <<LYX
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: $3, rel: 0.0)
@numeric($2)
fn degrees(raw: Raw): f64 { var x: num := raw as num; var d: num := 10; return (x / d) as f64; }
fn lies(argv: pchar): int64 {
  var p: int64 := peek64(argv + 8);
  var neg: int64 := 0;
  var v: int64 := 0;
  if (peek8(p) == 45) { neg := 1; p := p + 1; }
  while (peek8(p) != 0) { v := v * 10 + peek8(p) - 48; p := p + 1; }
  if (neg == 1) { return 0 - v; }
  return v;
}
fn main(argc: int64, argv: pchar): int64 {
  var raw: Raw := lies(argv);
  $4 if ($5) { PrintStr("an"c); } else { PrintStr("aus"c); }
  return 0;
}
LYX
}
P53='mode: precision, bits: 53'
bau() { "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}" > "$TMP/bau.log" 2>&1; }
lauf() { local p="$1"; shift; local out=""; for r in "$@"; do out+="$("$p" "$r" 2>&1) "; done; echo "$out"; }

# 202/203/204 bei beiden Literalen; ohne Markierung bleibt der gewoehnliche Vergleich.
pruefe() { # <name> <praefix> <bedingung> <soll> [schalter]
  prog "$TMP/s.lyx" "$P53" 0.000001 "$2" "$3"
  if ! bau "$TMP/s.lyx" "$TMP/s" ${5:-}; then no "$1" "$(grep -E 'error|DEC' "$TMP/bau.log" | head -3)"; return; fi
  local ist; ist="$(lauf "$TMP/s" 202 203 204)"
  if [ "$ist" = "$4 " ]; then ok "$1"; else no "$1" "ist '$ist' soll '$4'"; fi
}
pruefe "20.3 exakt"                '@decision(exact)' 'degrees(raw) >= 20.3' "aus an an"
pruefe "20.300000000000001 exakt"  '@decision(exact)' 'degrees(raw) >= 20.300000000000001' "aus aus an"
pruefe "ohne Markierung (f64)"     ''                 'degrees(raw) >= 20.300000000000001' "aus an an"
pruefe "20.3 exakt, -O0"           '@decision(exact)' 'degrees(raw) >= 20.3' "aus an an" -O0
pruefe "> 20.3"                    '@decision(exact)' 'degrees(raw) > 20.3' "aus aus an"
pruefe "== 20.3"                   '@decision(exact)' 'degrees(raw) == 20.3' "aus an aus"
pruefe "!= 20.3"                   '@decision(exact)' 'degrees(raw) != 20.3' "an aus an"
# Alle sechs Operatoren mit und ohne Markierung (bei 20.3 stimmen beide ueberein).
for fall in ">=|aus an an" ">|aus aus an" "<=|an an aus" "<|an aus aus" "==|aus an aus" "!=|an aus an"; do
  for m in '@decision(exact)' ''; do pruefe "${fall%|*} 20.3 ${m:-ohne Markierung}" "$m" "degrees(raw) ${fall%|*} 20.3" "${fall#*|}"; done
done
pruefe "konstant falsch"           '@decision(exact)' 'degrees(raw) == 20.35' "aus aus aus"
pruefe "konstant wahr"             '@decision(exact)' 'degrees(raw) < 100.1' "an an an"

prog "$TMP/s.lyx" "$P53" 0.000001 '@decision(exact)' 'degrees(raw) >= -20.31'
if bau "$TMP/s.lyx" "$TMP/s" && [ "$(lauf "$TMP/s" -204 -203 -202)" = "aus an an " ]; then ok "negative Schwelle"; else no "negative Schwelle" "$(lauf "$TMP/s" -204 -203 -202)"; fi

# Schaltpfad: byteweise dasselbe Erzeugnis wie der Ganzzahlvergleich von Hand,
# also keine Gleitkommadivision und kein Aufruf der Wertfunktion an der Stelle.
for stufe in -O0 -O2; do
  for fall in ">= 20.3|raw >= 203" "> 20.3|raw > 203" "<= -20.31|raw <= -204"; do
    d="degrees(raw) ${fall%|*}"; h="${fall#*|}"
    # -O0 faltet `-204` von Hand nicht; der negative Fall zaehlt mit Optimierung.
    if [ "$stufe" = -O0 ] && [ "${h#*-}" != "$h" ]; then continue; fi
    prog "$TMP/a.lyx" "$P53" 0.000001 '@decision(exact)' "$d"; prog "$TMP/b.lyx" "$P53" 0.000001 '' "$h"
    if bau "$TMP/a.lyx" "$TMP/a" $stufe && bau "$TMP/b.lyx" "$TMP/b" $stufe && cmp -s "$TMP/a" "$TMP/b"; then
      ok "Erzeugnis wie '$h' ($stufe)"
    else
      no "Erzeugnis wie '$h' ($stufe)" "$(cmp "$TMP/a" "$TMP/b" 2>&1 | head -1)"
    fi
  done
done
# Gegenprobe des Vergleichs: die f64-Fassung ist ein anderes Erzeugnis.
prog "$TMP/c.lyx" "$P53" 0.000001 '' 'degrees(raw) >= 20.3'
prog "$TMP/a.lyx" "$P53" 0.000001 '@decision(exact)' 'degrees(raw) >= 20.3'
if bau "$TMP/c.lyx" "$TMP/c" && bau "$TMP/a.lyx" "$TMP/a" && ! cmp -s "$TMP/a" "$TMP/c"; then ok "f64-Vergleich ist ein anderes Erzeugnis"; else no "Gegenprobe Erzeugnis"; fi
# Disassembly: vorzeichenbehafteter Vergleich mit 203 (jl/jge, nicht jb/jae).
if command -v objdump > /dev/null; then
  dis="$(objdump -D -z -b binary -mi386:x86-64 --no-show-raw-insn "$TMP/a")"
  if grep -A2 -E 'cmp +\$0xcb,' <<<"$dis" | grep -qE '\b(jl|jge)\b'; then ok "cmp \$0xcb mit vorzeichenbehaftetem Sprung"
  else no "Disassembly" "$(grep -A2 -E '\$0xcb' <<<"$dis" | head -6)"; fi
else echo "SKIP objdump fehlt"; fi

# Bereich aus #3691: int64 = 5000 bleibt abgelehnt, die Zuweisung an Raw prueft.
cat > "$TMP/r.lyx" <<'LYX'
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
fn main(): int64 {
  var v: int64 := 5000;
  var raw: Raw := v;
  @decision(exact) if (degrees(raw) >= 20.3) { PrintStr("an"c); }
  return 0;
}
LYX
if bau "$TMP/r.lyx" "$TMP/r"; then
  out="$("$TMP/r" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && grep -q 'Bereichstyp Raw' <<<"$out" && ! grep -qx an <<<"$out"; then ok "Bereichspruefung bleibt"; else no "Bereichspruefung" "rc=$rc $out"; fi
else no "Bereichsprogramm" "$(tail -3 "$TMP/bau.log")"; fi

# Zweiter Verbraucher des Anzeigewerts, ein Sensorzugriff, ein Aufruf je Zweig.
cat > "$TMP/e.lyx" <<'LYX'
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
var zugriffe: int64 := 0;
var kuehlen: int64 := 0;
fn sensor(): int64 { zugriffe := zugriffe + 1; return 203; }
fn cool() { kuehlen := kuehlen + 1; }
fn main(): int64 {
  var raw: Raw := sensor();
  var anzeige: f64 := degrees(raw);
  @decision(exact) if (degrees(raw) >= 20.3) { cool(); }
  @decision(exact) if (degrees(raw) >= 20.300000000000001) { cool(); }
  PrintInt(zugriffe); PrintStr(" "c); PrintInt(kuehlen); PrintStr(" "c);
  PrintInt((anzeige * 1000000.0) as int64);
  return 0;
}
LYX
if bau "$TMP/e.lyx" "$TMP/e" && [ "$("$TMP/e")" = "1 1 20300000" ]; then ok "Anzeige, Zugriffe und Aufrufe"; else no "Effekte" "$(tail -3 "$TMP/bau.log") $("$TMP/e" 2>&1)"; fi

# @overflow_check(false) hebt nichts auf.
prog "$TMP/s.lyx" "$P53" 0.000001 '@decision(exact)' 'degrees(raw) >= 20.300000000000001'
sed -i 's/^fn main/@overflow_check(false);\nfn main/' "$TMP/s.lyx"
if bau "$TMP/s.lyx" "$TMP/s" && [ "$(lauf "$TMP/s" 203 204)" = "aus an " ]; then ok "@overflow_check(false)"; else no "@overflow_check(false)" "$(grep -E 'error|DEC' "$TMP/bau.log" | head -3)"; fi

# Andere NUM-Profile (hier mit erfuellbarem Vertrag) bleiben DEC007.
for prof in 'mode: precision, bits: 24' 'mode: adaptive, bits: 24, max_bits: 53' 'mode: fixed, width: 32, frac: 19'; do
  prog "$TMP/s.lyx" "$prof" 0.001 '@decision(exact)' 'degrees(raw) >= 20.3'
  rm -f "$TMP/s"
  if ! bau "$TMP/s.lyx" "$TMP/s" && grep -q DEC007 "$TMP/bau.log" && [ ! -e "$TMP/s" ]; then ok "DEC007 $prof"
  else no "DEC007 $prof" "$(grep -E 'error|DEC|NUM' "$TMP/bau.log" | head -3)"; fi
done

# Weite Grenzen am Erzeugnis: int64 bis +-2^53 (mehr weist NUM002 ab)/uint32, Schwellen jenseits von 32 und 63 Bit,
# Konstante ab 2^63 in der Funktion (steht als umgebrochenes int64 im Knoten).
cat > "$TMP/w.lyx" <<'LYX'
import std.io;
type Weit = int64 range -9007199254740992..9007199254740992;
@accuracy(abs: 0.000001, rel: 1.0)
@numeric(mode: precision, bits: 53)
fn gleich(x: Weit): f64 { var y: num := x as num; return y as f64; }
@accuracy(abs: 0.000001, rel: 1.0)
@numeric(mode: precision, bits: 53)
fn minus(x: Weit): f64 { var y: num := x as num; var n: num := -y; return n as f64; }
@accuracy(abs: 0.000001, rel: 1.0)
@numeric(mode: precision, bits: 53)
fn breit(x: uint32): f64 { var y: num := x as num; return (y / 10) as f64; }
type Eins = int64 range -1..1;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn winzig(r: Eins): f64 { var y: num := r as num; return (y / 10000000000000000000) as f64; }
fn a(x: Weit) {
  @decision(exact) if (gleich(x) >= 2147483648) { PrintStr("1"c); } else { PrintStr("0"c); }
  @decision(exact) if (gleich(x) >= 5000000000) { PrintStr("1"c); } else { PrintStr("0"c); }
  @decision(exact) if (gleich(x) >= -5000000000) { PrintStr("1"c); } else { PrintStr("0"c); }
  @decision(exact) if (gleich(x) >= 9007199254740992) { PrintStr("1"c); } else { PrintStr("0"c); }
  @decision(exact) if (gleich(x) >= 9223372036854775808) { PrintStr("1"c); } else { PrintStr("0"c); }
  @decision(exact) if (minus(x) >= 9223372036854775808) { PrintStr("1"c); } else { PrintStr("0"c); }
  PrintStr(" "c);
}
fn u(v: uint32) { @decision(exact) if (breit(v) > 300000000.0) { PrintStr("1"c); } else { PrintStr("0"c); } }
fn w(r: Eins) { @decision(exact) if (winzig(r) > 0) { PrintStr("1"c); } else { PrintStr("0"c); } }
fn main(): int64 {
  a(-9007199254740992); a(-5000000001); a(-5000000000); a(2147483647); a(2147483648); a(5000000000); a(9007199254740992);
  var k: uint32 := 3000000000; u(k); k := 3000000001; u(k); k := 4294967295; u(k);
  w(-1); w(0); w(1);
  return 0;
}
LYX
SOLL="000000 000000 001000 001000 101000 111000 111100 011001"
for o in -O0 ""; do
  if bau "$TMP/w.lyx" "$TMP/w" $o && [ "$("$TMP/w")" = "$SOLL" ]; then ok "weite Grenzen $o"
  else no "weite Grenzen $o" "$(grep -E 'error|DEC|NUM' "$TMP/bau.log" | head -3) $("$TMP/w" 2>&1)"; fi
done

# Linter: die Stelle zaehlt als Verwendung; Warnungen im Zweig bleiben.
cat > "$TMP/l.lyx" <<'LYX'
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
fn main(): int64 {
  var raw: Raw := 203;
  @decision(exact) if (degrees(raw) >= 20.3) { var unbenutzt: int64 := 1; }
  return 0;
}
LYX
if bau "$TMP/l.lyx" "$TMP/l" --lint && grep -q "W001 unused variable 'unbenutzt'" "$TMP/bau.log" && ! grep -E "W00[12].*(raw|degrees)" "$TMP/bau.log"; then ok "Linter kennt die Stelle"
else no "Linter" "$(grep -E 'W0|error' "$TMP/bau.log" | head -5)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
