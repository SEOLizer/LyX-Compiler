#!/usr/bin/env bash
# tests/num_schutz_4104_test.sh — #4104: num mit @integrity und @redundant.
# Gemessen wird die WIRKUNG: ein ins Erzeugnis gepatchter Fehler wird erkannt
# (Lockstep: Abbruch; @redundant: ueberstimmt bzw. Abbruch; scrubbed: rc 135).
# @energy bleibt NUM005 (keine Pruefung, die dahinterstuende).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
bau() { (cd "$TMP" && timeout 120 "$LYXC" "$1" --std-path="$ROOT" -I "$TMP" -o "$2" "${@:3}") > "$TMP/log" 2>&1; }
fehlt() { grep -m3 -i -E 'error|NUM0' "$TMP/log"; }

P='@numeric(mode: precision, bits: 53)'
FX='@numeric(mode: fixed, width: 32, frac: 19)'
AD='@numeric(mode: adaptive, bits: 24, max_bits: 53)'
A='@accuracy(abs: 0.000001)'
T='type R = int64 range -1000..1000;'
# d(999) = 99.9; Exit 0 = richtig, 3 = falscher Wert. N Aufrufe (fuer den Sweep).
M() { printf 'fn main(): int64 { var i: int64 := 0; var f: int64 := 0; while (i < %s) { var v: f64 := d(999) - 99.9; if (v > 0.000001 || v < -0.000001) { f := 1; } i := i + 1; } if (f != 0) { return 3; } return 0; }\n' "$1"; }
# quelle <datei> <attribut> <profil> <dekl-praefix> <aufrufe>
quelle() { { echo "$T"; echo "$2"; echo "$A"; echo "$3"
  echo "fn d(raw: R): f64 { $4 var x: num := raw as num; $4 var t: num := 10; var y: num := x / t; return y as f64; }"
  M "$5"; } > "$TMP/$1"; }

# patch <ein> <aus> <art> ...: Exit 9 = Muster nicht da.
cat > "$TMP/patch.py" <<'PY'
import re, struct, sys
ein, aus, art = sys.argv[1:4]
d = bytearray(open(ein, 'rb').read())
if art in ('lit', 'bit'):   # mov rax, binary64(10.0); mov [rbp..] (num-Stelle): das LETZTE Vorkommen
    p = [m.start() for m in re.finditer(re.escape(b'\x48\xb8' + struct.pack('<d', 10.0)) + rb'(?=\x48\x89)', bytes(d))]
    if not p: sys.exit(9)
    if art == 'lit': d[p[-1] + 2:p[-1] + 10] = struct.pack('<d', 20.0)
    else: d[p[-1] + 2] ^= 1
    print(len(p))
elif art in ('a', 'ab'):    # Voter: mov rax,[rbp+A]; mov rdx,[rbp+B]; mov rcx,[rbp+C]
    p = [m.start() for m in re.finditer(rb'\x48\x8b\x85.{4}\x48\x8b\x95.{4}\x48\x8b\x8d.{4}', bytes(d), re.S)]
    if not p: sys.exit(9)
    for o in p:
        d[o:o+7] = b'\x48\xc7\xc0' + struct.pack('<i', 111)            # A := 111
        if art == 'ab': d[o+7:o+14] = b'\x48\xc7\xc2' + struct.pack('<i', 222)
    print(len(p))
elif art == 'tab':          # Kopf der Adaptiv-Tabelle (n=3, erg=2, Stufe 1): abs-Toleranz um 1 ulp
    p = bytes(d).find(struct.pack('<qqq', 3, 2, 1))
    if p < 0: sys.exit(9)
    d[p + 32] ^= 1
    print(1)
open(aus, 'wb').write(d)
PY
patch() { python3 "$TMP/patch.py" "$TMP/$1" "$TMP/$2" "$3" > "$TMP/anz" && chmod +x "$TMP/$2"; }
rc_von() { "$TMP/$1" > "$TMP/out" 2>&1; echo $?; }
erwarte() { local r; r=$(rc_von "$2"); [ "$r" = "$3" ] && { [ -z "${4:-}" ] || grep -q "$4" "$TMP/out"; } && ok "$1" || no "$1" "rc=$r $(head -1 "$TMP/out")"; }

# ── software_lockstep ──
for prof in "$P" "$FX" "$AD"; do
  quelle l.lyx '@integrity(mode: software_lockstep)' "$prof" "" 1
  if bau l.lyx l; then erwarte "lockstep $prof: Wert" l 0; else no "lockstep Bau $prof" "$(fehlt)"; fi
done
quelle l.lyx '@integrity(mode: software_lockstep)' "$P" "" 1; bau l.lyx l
quelle n.lyx '' "$P" "" 1; bau n.lyx n
if patch l lp lit && [ "$(cat "$TMP/anz")" = 2 ]; then erwarte "lockstep: verfaelschte zweite Rechnung bricht ab" lp 133 software_lockstep
else no "lockstep: zwei Rechnungen im Erzeugnis" "$(cat "$TMP/anz" 2>/dev/null)"; fi
if patch n np lit && [ "$(cat "$TMP/anz")" = 1 ]; then erwarte "Gegenprobe ohne Lockstep: derselbe Fehler bleibt still" np 3; else no "Gegenprobe lockstep" "Muster"; fi
{ echo 'unit ul;'; echo 'pub type R = int64 range -1000..1000;'; echo '@integrity(mode: software_lockstep)'; echo "$A"; echo "$P"
  echo 'pub fn d(raw: R): f64 { var x: num := raw as num; var t: num := 10; return (x / t) as f64; }'; } > "$TMP/ul.lyx"
{ echo 'import ul;'; M 1; } > "$TMP/m.lyx"
if bau m.lyx m && patch m mp lit; then erwarte "lockstep in importierter Unit" mp 133 software_lockstep; else no "lockstep Unit" "$(fehlt)"; fi
{ echo "$T"; echo '@integrity(mode: software_lockstep)'; echo '@wcet(12)'; echo "$A"; echo "$AD"
  echo 'fn d(raw: R): f64 { var x: num := raw as num; var t: num := 10; return (x / t) as f64; }'; M 1; } > "$TMP/w.lyx"
bau w.lyx w; grep -q 'benoetigt: @wcet(28)' "$TMP/log" && ok "wcet zaehlt beide Lockstep-Durchlaeufe" || no "wcet lockstep" "$(fehlt)"

# ── @redundant ──
for prof in "$P" "$FX" "$AD"; do
  quelle r.lyx '' "$prof" "@redundant" 1
  if ! bau r.lyx r; then no "redundant Bau $prof" "$(fehlt)"; continue; fi
  erwarte "redundant $prof: Wert" r 0
  if patch r ra a; then erwarte "redundant $prof: eine verfaelschte Kopie wird ueberstimmt" ra 0; else no "redundant Voter $prof" "kein Voter im Erzeugnis"; fi
  if patch r rb ab; then r=$(rc_von rb); [ "$r" != 0 ] && grep -q 'ohne Mehrheit' "$TMP/out" && ok "redundant $prof: drei verschiedene Kopien brechen ab" || no "redundant ohne Mehrheit $prof" "rc=$r"; else no "redundant $prof" "Muster"; fi
done
{ echo "$T"; echo "$A"; echo "$P"; echo 'fn d(raw: R): f64 { @redundant var x: num := 0; x := raw as num; var t: num := 10; return (x / t) as f64; }'; M 1; } > "$TMP/z.lyx"
if bau z.lyx z && patch z za a && [ "$(cat "$TMP/anz")" -ge 1 ]; then erwarte "redundant nach Zuweisung" za 0; else no "redundant Zuweisung" "$(fehlt)"; fi
bau n.lyx n; patch n na a && no "Gegenprobe: Voter ohne @redundant" || ok "Gegenprobe: ohne @redundant kein Voter"
{ echo "$T"; echo "$A"; echo "$P"; echo 'fn d(raw: R): f64 { @redundant(register) var x: num := raw as num; return x as f64; }'; M 1; } > "$TMP/g.lyx"
bau g.lyx g; grep -q NUM005 "$TMP/log" && ok "@redundant(register) bleibt NUM005" || no "redundant register" "$(fehlt)"

# ── scrubbed ──
for f in "$P|bit|5000000" "$AD|tab|100000"; do
  IFS='|' read -r prof art n <<< "$f"
  quelle s.lyx '@integrity(mode: scrubbed, interval: 5)' "$prof" "" "$n"; quelle q.lyx '' "$prof" "" "$n"
  if bau s.lyx s && bau q.lyx q; then
    erwarte "scrubbed $prof: Wert" s 0
    if patch s sp $art; then erwarte "scrubbed $prof: gekipptes Bit ($art) wird erkannt" sp 135; else no "scrubbed Muster $art" ""; fi
    if patch q qp $art; then erwarte "Gegenprobe ohne scrubbed $prof: Bit bleibt still" qp 0; else no "Gegenprobe Muster $art" ""; fi
  else no "scrubbed Bau $prof" "$(fehlt)"; fi
done

# ── num-Funktion mit @integrity im @if (Wurzel, Unit, Unit aus der Wurzel-Unit) ──
imif() { sed '/^@integrity/i @if (1 == 1) {
/^pub fn d(\|^fn d(/a }' "$1" > "$2"; }
quelle l.lyx '@integrity(mode: software_lockstep)' "$P" "" 1; imif "$TMP/l.lyx" "$TMP/li.lyx"
if bau li.lyx li && patch li lp lit; then erwarte "@if lockstep: Abbruch" lp 133 software_lockstep; else no "@if lockstep" "$(fehlt)"; fi
quelle s.lyx '@integrity(mode: scrubbed, interval: 5)' "$P" "" 5000000; imif "$TMP/s.lyx" "$TMP/si.lyx"
if bau si.lyx si && patch si sp bit; then erwarte "@if scrubbed: gekipptes Bit wird erkannt" sp 135; else no "@if scrubbed" "$(fehlt)"; fi
cp "$TMP/ul.lyx" "$TMP/ul.orig"; imif "$TMP/ul.orig" "$TMP/ul.lyx"
if bau m.lyx m && patch m mp lit; then erwarte "@if lockstep in importierter Unit" mp 133 software_lockstep; else no "@if lockstep Unit" "$(fehlt)"; fi
sed 's/software_lockstep/scrubbed, interval: 5/' "$TMP/ul.orig" > "$TMP/us.lyx"; sed -i 's/^unit ul;/unit us;/' "$TMP/us.lyx"
{ echo 'import us;'; M 5000000; } > "$TMP/ms.lyx"
if bau ms.lyx ms && patch ms msp bit; then erwarte "scrubbed in importierter Unit" msp 135; else no "scrubbed Unit" "$(fehlt)"; fi

# ── IR-Ziele: @redundant rechnet, @integrity wird abgewiesen ──
for z in "arm64 ${QEMU_ARM64:-}" "riscv ${QEMU_RISCV64:-}"; do
  set -- $z
  for prof in "$P" "$FX" "$AD"; do
    quelle r.lyx '' "$prof" "@redundant" 1
    if ! bau r.lyx r --target=$1; then no "$1 redundant Bau $prof" "$(fehlt)"; continue; fi
    grep -q 'ohne Mehrheit' "$TMP/r" && ok "$1 $prof: Voter im Erzeugnis" || no "$1 Voter $prof"
    if [ -n "${2:-}" ]; then $2 "$TMP/r"; rc=$?; [ $rc -eq 0 ] && ok "$1 $prof: Wert" || no "$1 Wert $prof" "rc=$rc"; else echo "SKIP $1"; fi
  done
done
quelle l.lyx '@integrity(mode: software_lockstep)' "$P" "" 1
bau l.lyx l --target=arm64; [ $? -ne 0 ] && grep -q integrity "$TMP/log" && ok "arm64: @integrity abgewiesen" || no "arm64 integrity" "$(fehlt)"
bau m.lyx m --target=arm64; grep -q NUM005 "$TMP/log" && ok "arm64: @integrity in Unit abgewiesen" || no "arm64 integrity Unit" "$(fehlt)"

# ── @energy ──
quelle e.lyx '@energy(1)' "$P" "" 1; bau e.lyx e; grep -q NUM005 "$TMP/log" && ok "@energy bleibt NUM005" || no "energy" "$(fehlt)"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
