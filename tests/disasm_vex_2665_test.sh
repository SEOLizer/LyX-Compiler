#!/usr/bin/env bash
# tests/disasm_vex_2665_test.sh — #2665: der eigene Disassembler kannte weder
# VEX noch EVEX.
#
# Der Codegen emittiert beides: VEX seit #2205 (256-Bit-Pfad), VEX-kodierte
# VAES-Formen seit #2393, EVEX seit #2404. Der Disassembler aus #1370 kannte
# keines der drei Praefixe. Traf er eines, deutete er dessen erstes Byte als
# Ein-Byte-Opcode -- 0xC4 ist `les`, 0xC5 `lds`, 0x62 `bound`, in 64 Bit alle
# ungueltig -- und verlor damit die BEFEHLSGRENZE. Alles danach verschob sich.
#
# GEMESSEN VOR DEM FIX, an dem Kern unten, gegen objdump:
#
#   --target-cpu=avx2     88 abweichende Grenzen (21598 Befehle statt 21534)
#   --target-cpu=avx512   136 abweichende Grenzen (21585 statt 21481)
#
# Das ist dieselbe Klasse Fehler, die bei #1370 947 scheinbare Abweichungen
# erzeugt hat: eine falsche Laenge verschiebt alles danach, und die Auflistung
# ist dann nicht unvollstaendig, sondern IRREFUEHREND.
#
# tests/disasm_test.sh ist davon nicht beruehrt und war zu Recht gruen: er
# liest den Standardpfad, und der ist SSE. Diese Luecke lag in einer Dimension,
# die kein Waechter abgedeckt hat.
#
# WIE HIER GEMESSEN WIRD: an den Befehlsgrenzen gegen objdump, wie im
# Nachbartest. Dazu zwei Dinge, die ein reiner Grenzvergleich NICHT zeigt:
#   * dass im Erzeugnis ueberhaupt VEX steht -- sonst waere der Vergleich auch
#     ohne jede Vektorform gruen, und der Test bewiese nichts (#2578-Klasse:
#     eine Invariante allein ist blind);
#   * dass keine Form ungedeutet bleibt. Eine neue Form, die der Codegen
#     spaeter emittiert, wird dann hier LAUT und nicht als verschobene Liste.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }

if ! command -v objdump >/dev/null 2>&1; then
  echo "SKIP: objdump fehlt — ohne Gegenstueck misst der Vergleich nichts"
  echo "--- 0 PASS, 0 FAIL"
  exit 0
fi

# Array-Arithmetik ist der Ausloeser des Vektorpfads -- NICHT eine
# Elementschleife. Wortgleich uebernommen aus tests/evex_avx512_2404_test.sh,
# damit beide Tests dieselbe Emission messen und nicht zwei verschiedene.
cat > "$TMP/k.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var n: int64 := 300;
  var a: parallel Array<f32> := parallel Array<f32>(n);
  var b: parallel Array<f32> := parallel Array<f32>(n);
  var p: parallel Array<f64> := parallel Array<f64>(n);
  var q: parallel Array<f64> := parallel Array<f64>(n);
  var i: int64 := 0;
  while (i < n) {
    a[i] := (i % 97 + 1) as f64; b[i] := (i % 31 + 2) as f64;
    p[i] := (i % 89 + 3) as f64; q[i] := (i % 17 + 5) as f64;
    i += 1;
  }
  var c: parallel Array<f32> := a + b;
  var d: parallel Array<f32> := a * b;
  var r: parallel Array<f64> := p + q;
  var s: parallel Array<f64> := p * q;
  var summe: int64 := 0;
  i := 0;
  while (i < n) {
    summe := summe + (c[i] as int64) + (d[i] as int64) * 3
                   + (r[i] as int64) * 5 + (s[i] as int64) * 7;
    i += 1;
  }
  PrintStr("summe="c); PrintLn(summe);
  return 0;
}
LYX

# Uebersetzt, disassembliert und vergleicht die Befehlsanfaenge mit objdump.
grenzen() {
  local cpu="$1"
  if ! ( cd "$TMP" && timeout 900 "$LYXC" --std-path="$ROOT" --target-cpu="$cpu" \
           --map-file --dump-asm k.lyx -o "k_$cpu" ) > "$TMP/k_$cpu.asm" 2>"$TMP/k_$cpu.err"; then
    no "$cpu uebersetzt" "$(grep -im1 error "$TMP/k_$cpu.err")"; return 1
  fi
  local len
  len="$(grep -A3 '^Sektionen' "$TMP/k_$cpu.map" 2>/dev/null | grep '\.text' | awk '{print $3}')"
  if [ -z "$len" ]; then no "$cpu" "keine .text-Laenge in der Karte"; return 1; fi
  python3 - "$TMP/k_$cpu" "$len" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
n = int(sys.argv[2])
open(sys.argv[1] + '.text', 'wb').write(d[176:176+n])
PY
  # -z und --no-show-raw-insn sind Pflicht: ohne -z kuerzt objdump Nullfolgen
  # mit "..." ab und disassembliert den Rest nicht, ohne --no-show-raw-insn
  # zaehlen die Byte-Folgezeilen langer Befehle als eigene Befehle. Beides hat
  # den Vergleich bei #1370 schon einmal verfaelscht -- und ein VEX-Befehl ist
  # lang genug, dass es hier besonders zaehlt.
  objdump -D -z -b binary -m i386:x86-64 -M intel --no-show-raw-insn \
          --adjust-vma=0x4000b0 "$TMP/k_$cpu.text" 2>/dev/null \
    | awk '/^ /{sub(":","",$1); print $1}' > "$TMP/$cpu.od"
  grep -oE '^  [0-9a-f]{16}' "$TMP/k_$cpu.asm" | sed 's/^  //;s/^0*//' > "$TMP/$cpu.my"
  local o m d2
  o="$(wc -l < "$TMP/$cpu.od")"; m="$(wc -l < "$TMP/$cpu.my")"
  d2="$(diff "$TMP/$cpu.od" "$TMP/$cpu.my" | grep -c '^[<>]')"
  if [ "$o" -lt 1000 ]; then no "$cpu" "objdump lieferte nur $o Befehle — Vergleich waere aussagelos"; return 1; fi
  if [ "$d2" -eq 0 ]; then
    ok "$cpu: $o Befehlsgrenzen deckungsgleich mit objdump"
  else
    no "$cpu" "$d2 abweichende Grenzen (objdump $o, Lyx $m) — erste: $(diff "$TMP/$cpu.od" "$TMP/$cpu.my" | grep -m1 '^[<>]')"
  fi
  return 0
}

grenzen avx2   || true
grenzen avx512 || true

# ── Steht ueberhaupt VEX im Erzeugnis?
#
# Ohne diese Pruefung waere der Grenzvergleich auch von einem Erzeugnis OHNE
# jede Vektorform erfuellt -- und genau so war der Nachbartest jahrelang gruen,
# ohne diese Luecke zu sehen.
if [ -f "$TMP/k_avx2.asm" ]; then
  nv="$(grep -cE '^\s+[0-9a-f]{16}.*\b(vmovups|vaddps|vmulps|vaddpd|vmulpd)\b +ymm' "$TMP/k_avx2.asm")"
  if [ "${nv:-0}" -ge 4 ]; then
    ok "avx2: $nv 256-Bit-Formen gedeutet (vmovups/vaddps/… ymm)"
  else
    no "avx2" "nur ${nv:-0} ymm-Formen — im Erzeugnis steht kein VEX, der Vergleich belegt nichts"
  fi
  if grep -qE '\bvzeroupper\b' "$TMP/k_avx2.asm"; then
    ok "avx2: vzeroupper gedeutet (die einzige VEX-Form OHNE ModRM-Byte)"
  else
    no "avx2" "kein vzeroupper gedeutet — es ist die Form, bei der ein Byte zu viel gezaehlt wird"
  fi
  # #2404: ohne Zusage KEIN 512-Bit-Register. Ein EVEX-Befehl auf einer CPU
  # ohne AVX-512 endet in SIGILL, und zwar beim Anwender.
  if grep -qE '\bzmm[0-9]' "$TMP/k_avx2.asm"; then
    no "avx2" "zmm-Register in einem avx2-Erzeugnis gedeutet — entweder emittiert der Codegen EVEX ohne Zusage, oder der Dekoder liest L falsch"
  else
    ok "avx2: kein zmm — L wird richtig gelesen und der Codegen haelt die Stufe"
  fi
fi

if [ -f "$TMP/k_avx512.asm" ]; then
  nz="$(grep -cE '\b(vmovups|vaddps|vmulps|vaddpd|vmulpd)\b +zmm' "$TMP/k_avx512.asm")"
  ny="$(grep -cE '\b(vmovups|vaddps|vmulps|vaddpd|vmulpd)\b +ymm' "$TMP/k_avx512.asm")"
  nx="$(grep -cE '\b(vmovups|vaddps|vmulps|vaddpd|vmulpd)\b +xmm' "$TMP/k_avx512.asm")"
  if [ "${nz:-0}" -ge 4 ]; then
    ok "avx512: $nz 512-Bit-Formen gedeutet (EVEX, L'L aus dem DRITTEN Praefixbyte)"
  else
    no "avx512" "nur ${nz:-0} zmm-Formen — EVEX wird nicht gedeutet"
  fi
  # Die Treppe 512 -> 256 -> 128 muss vollstaendig lesbar sein, sonst ist
  # unklar, ob der Dekoder L'L nur zufaellig bei 512 richtig trifft.
  if [ "${ny:-0}" -ge 1 ] && [ "${nx:-0}" -ge 1 ]; then
    ok "avx512: die Treppe ist lesbar (zmm $nz, ymm $ny, xmm $nx)"
  else
    no "avx512" "Treppe unvollstaendig gedeutet (zmm ${nz:-0}, ymm ${ny:-0}, xmm ${nx:-0})"
  fi
fi

# ── Keine ungedeutete Form
#
# Der Dekoder meldet eine unbekannte VEX-Form als "(vex... Laenge steht)" und
# ueberspringt sie mit RICHTIGER Laenge -- die Auflistung bleibt also in der
# Spur. Trotzdem soll das hier rot werden: emittiert der Codegen eine neue
# Form, gehoert ihr Name in die Tabelle, und zwar bevor jemand die Auflistung
# zum Nachsehen benutzt.
offen=0
for cpu in avx2 avx512; do
  [ -f "$TMP/k_$cpu.asm" ] || continue
  n="$(grep -cE '\((e?vex)\.[0-9]+\.0f' "$TMP/k_$cpu.asm")"
  offen=$((offen + ${n:-0}))
done
if [ "$offen" -eq 0 ]; then
  ok "keine ungedeutete VEX/EVEX-Form in beiden Erzeugnissen"
else
  no "ungedeutete Formen" "$offen Stellen melden '(vex... Laenge steht)' — Namen nachtragen in dis_vexBefehl"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: VEX und EVEX werden gelesen, die Befehlsgrenzen bleiben deckungsgleich (#2665)"
