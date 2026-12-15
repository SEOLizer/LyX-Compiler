#!/usr/bin/env bash
# tests/bmi_2863_test.sh — BMI1/BMI2-Builtins andn, blsi, blsr, blsmsk, pext,
# pdep (IDs 790..795, #2863) und ihre Zusage ueber @cpu(bmi1|bmi2) und
# --target-cpu=bmi1,bmi2.
#
# Gemessen wird:
#   1. der WERT je Builtin, ueber Randfaelle (0, 1, -1, INT64_MIN, Einzelbits)
#      und feste Zufallseingaben, gegen eine unabhaengige Referenz in Python.
#      Mit Zusage (Befehl) und ohne (ausgerechneter Rueckfall) dieselben Werte.
#   2. BEIDSEITIG am Erzeugnis (#1823): mit Zusage stehen die VEX-Befehle, ohne
#      Zusage NICHT, dort steht der Rueckfall (bts/bt-Schleifen).
#   3. Die Zusage zusammen mit mehreren Stufen wird abgewiesen (Verteiler kennt
#      keine Laufzeitpruefung auf BMI), und die Ziele ohne Befehl brechen laut ab.
#
# Hardware und Rueckfall stehen in GETRENNTEN Programmen: die Zusage einer
# Funktion gilt fuer die folgenden weiter (Bereichsstand der obersten Ebene,
# dieselbe Semantik wie bei @cpu(sse4)).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Eingaben und Erwartungen. Lyx-Literale: negative Werte als (0 - n), INT64_MIN
# als (0 - 9223372036854775807 - 1).
python3 -I - "$TMP" <<'PY'
import random, sys, os
T = sys.argv[1]
M = (1 << 64) - 1
def s64(v):
    v &= M
    return v - (1 << 64) if v >> 63 else v
def lit(v):
    if v == -(1 << 63): return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)
def pext(x, m):
    r = 0; k = 0
    for i in range(64):
        if (m >> i) & 1:
            if (x >> i) & 1: r |= 1 << k
            k += 1
    return r
def pdep(x, m):
    r = 0; k = 0
    for i in range(64):
        if (m >> i) & 1:
            if (x >> k) & 1: r |= 1 << i
            k += 1
    return r
rnd = random.Random(2863)
edge = [0, 1, -1, 2, 3, 0x10, 0x8000, 0xF0F0, 0x1234, -(1 << 63), (1 << 62), 0xFF00FF00FF00FF00 - (1 << 64)]
pairs = [(a, b) for a in edge for b in edge[:6]]
pairs += [(rnd.getrandbits(64) - (1 << 63), rnd.getrandbits(64) - (1 << 63)) for _ in range(12)]
pairs = [(s64(a), s64(b)) for a, b in pairs]
# Je Eingabepaar sechs Ergebnisse, Reihenfolge: andn, blsi, blsr, blsmsk, pext, pdep
ref = []
ops_l = []
for a, b in pairs:
    ua, ub = a & M, b & M
    ref += [s64(~ua & ub), s64(ua & (-ua) & M), s64(ua & ((ua - 1) & M)), s64((ua ^ ((ua - 1) & M)) & M),
            s64(pext(ua, ub)), s64(pdep(ua, ub))]
    ops_l.append((lit(a), lit(b)))
for name, body in [("main_hw.lyx", None), ("main_sw.lyx", None)]:
    pass
def prog(cpu_prefix):
    fns = f"""{cpu_prefix}fn o_andn(a: int64, b: int64): int64 {{ return andn(a, b); }}
{cpu_prefix}fn o_blsi(x: int64): int64 {{ return blsi(x); }}
{cpu_prefix}fn o_blsr(x: int64): int64 {{ return blsr(x); }}
{cpu_prefix}fn o_blsmsk(x: int64): int64 {{ return blsmsk(x); }}
{cpu_prefix}fn o_pext(x: int64, m: int64): int64 {{ return pext(x, m); }}
{cpu_prefix}fn o_pdep(x: int64, m: int64): int64 {{ return pdep(x, m); }}
"""
    body = ["  var a: int64 := 0; var b: int64 := 0;"]
    for a, b in ops_l:
        body.append(f"  a := {a}; b := {b};")
        body.append("  PrintLn(o_andn(a, b)); PrintLn(o_blsi(a)); PrintLn(o_blsr(a)); PrintLn(o_blsmsk(a));")
        body.append("  PrintLn(o_pext(a, b)); PrintLn(o_pdep(a, b));")
    return "import src.std.io;\n" + fns + "fn main(): int64 {\n" + "\n".join(body) + "\n  return 0;\n}\n"
open(os.path.join(T, "hw.lyx"), "w").write(prog("@cpu(bmi1, bmi2)\n"))
open(os.path.join(T, "sw.lyx"), "w").write(prog(""))
open(os.path.join(T, "ref.txt"), "w").write("\n".join(str(v) for v in ref) + "\n")
print(len(pairs), "Paare,", len(ref), "Ergebnisse")
PY

for v in hw sw; do
  if (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$v.lyx" -o "$TMP/$v" >"$TMP/$v.log" 2>&1); then
    ( ulimit -c 0; "$TMP/$v" > "$TMP/$v.out" ); rc=$?
    if [ "$rc" -eq 0 ] && cmp -s "$TMP/$v.out" "$TMP/ref.txt"; then
      ok "BMI-Werte $v-Fassung: $(wc -l < "$TMP/ref.txt") Ergebnisse gegen die Referenz"
    else
      no "BMI-Werte $v-Fassung weichen ab (rc=$rc)"; diff "$TMP/$v.out" "$TMP/ref.txt" | head -6
    fi
  else
    no "$v-Fassung uebersetzt nicht"; sed -n '1,5p' "$TMP/$v.log"
  fi
done
if cmp -s "$TMP/hw.out" "$TMP/sw.out"; then ok "Zusage und Rueckfall liefern bitgleich dieselben Werte"; else no "Zusage und Rueckfall unterscheiden sich"; fi

# Erzeugnis, beidseitig: VEX-Kodierungen mit Zusage, nicht ohne.
cnt() { python3 -I -c "import sys;print(open(sys.argv[1],'rb').read().count(bytes.fromhex(sys.argv[2])))" "$1" "$2"; }
vex_ok=1; vex_list=""
for pat in c4e2c0f2c6 c4e2f8f3df c4e2f8f3cf c4e2f8f3d7 c4e2c2f5c6 c4e2c3f5c6; do
  h=$(cnt "$TMP/hw" $pat); s=$(cnt "$TMP/sw" $pat)
  vex_list="$vex_list $pat=$h/$s"
  if [ "$h" -lt 1 ] || [ "$s" -ne 0 ]; then vex_ok=0; fi
done
if [ "$vex_ok" -eq 1 ]; then ok "VEX-Befehle: mit Zusage je mindestens einmal, ohne Zusage nie ($vex_list)"; else no "VEX-Befehle nicht beidseitig korrekt ($vex_list)"; fi
rk_b=$(cnt "$TMP/sw" 480fabd0); rk_c=$(cnt "$TMP/sw" 480fabc8)
if [ "$rk_b" -ge 1 ] && [ "$rk_c" -ge 1 ]; then ok "ohne Zusage stehen die Rueckfall-Schleifen (bts rax,rdx $rk_b; bts rax,rcx $rk_c)"; else no "Rueckfall-Schleifen fehlen (bts $rk_b/$rk_c)"; fi

# --target-cpu=bmi1,bmi2 ohne @cpu: die Zusage wirkt global.
sed -e 's/^@cpu(bmi1, bmi2)$//' "$TMP/sw.lyx" > "$TMP/cli.lyx"
if (cd "$ROOT" && timeout 300 "$LYXC" --target-cpu=bmi1,bmi2 --std-path="$ROOT" "$TMP/cli.lyx" -o "$TMP/cli" >"$TMP/cli.log" 2>&1); then
  ( ulimit -c 0; "$TMP/cli" > "$TMP/cli.out" ); rc=$?
  cli_h=$(cnt "$TMP/cli" c4e2c2f5c6)
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/cli.out" "$TMP/ref.txt" && [ "$cli_h" -ge 1 ]; then ok "--target-cpu=bmi1,bmi2 setzt den Befehl global (pext: $cli_h Stelle(n)) und liefert die Referenzwerte"; else no "--target-cpu=bmi1,bmi2: rc=$rc pext=$cli_h"; fi
else
  no "--target-cpu=bmi1,bmi2 uebersetzt nicht"; sed -n '1,4p' "$TMP/cli.log"
fi

# Zusage mit mehr als einer Stufe: abgewiesen, mit Begruendung.
printf 'import src.std.io;\n@cpu(sse4, avx2, bmi2)\nfn f(m: int64, x: int64): int64 { return pext(x, m); }\nfn main(): int64 { return 0; }\n' > "$TMP/mix.lyx"
if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/mix.lyx" -o "$TMP/mix" >"$TMP/mix.log" 2>&1); then
  no "@cpu(sse4, avx2, bmi2) wird nicht abgewiesen"
elif grep -q "bmi1/bmi2/adx zusammen mit mehr als einer Stufe" "$TMP/mix.log"; then
  ok "@cpu(sse4, avx2, bmi2) wird abgewiesen (Verteiler ohne Laufzeitpruefung)"
else
  no "@cpu(sse4, avx2, bmi2): Abweisung ohne die erwartete Meldung"; sed -n '1,3p' "$TMP/mix.log"
fi

# Ziele ohne Befehl: laut.
for t in arm64 riscv64 lyxos; do
  if (cd "$ROOT" && timeout 300 "$LYXC" --target=$t --std-path="$ROOT" "$TMP/sw.lyx" -o "$TMP/x_$t" >"$TMP/x_$t.log" 2>&1); then
    no "--target=$t uebersetzt BMI-Builtins still"
  elif grep -q "Builtin-ID 79[0-5]" "$TMP/x_$t.log"; then
    ok "--target=$t bricht laut ab (BMI-Builtin-ID)"
  else
    no "--target=$t scheitert ohne Meldung zur BMI-ID"
  fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
