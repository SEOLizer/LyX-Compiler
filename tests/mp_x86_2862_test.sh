#!/usr/bin/env bash
# tests/mp_x86_2862_test.sh — #2862: Mehrwortarithmetik auf x86-64 (mp_add 593,
# mp_sub 594, mp_mul_add 595), Basisweg ADC/SBB/MUL und ADX-Weg (MULX + ADCX/ADOX).
#
# Gemessen: der WERT (Ergebniswort fuer Wort, Uebertrag/Unterlauf) gegen
# Python-Bigints ueber Laengen 1, 2, 3, 8, 17 mit Zufalls- und Randwerten
# (0, 2^64-1). Ausgefuehrt auf dem Host (Basis und ADX, CPU hat adx und bmi2)
# und unter qemu-x86_64 -cpu max (qemu fuehrt MULX und ADCX/ADOX aus, gemessen).
# BEIDSEITIG am Erzeugnis (#1823): MULX/ADCX/ADOX nur mit +adx,+bmi2; ohne
# diese Zusagen nur der Basisweg (MUL). Zusage nur +adx ohne +bmi2 ergibt
# ebenfalls den Basisweg (MULX braucht BMI2).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

python3 -I - "$TMP" <<'PY'
import random, sys, os
T = sys.argv[1]
rnd = random.Random(2862)
M64 = (1 << 64) - 1
def s64(v):
    v &= M64
    return v - (1 << 64) if v >> 63 else v
def lit(v):
    v = s64(v)
    if v == -(1 << 63): return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)
def words_to_int(ws): return sum(w << (64 * i) for i, w in enumerate(ws))
def int_to_words(x, n): return [(x >> (64 * i)) & M64 for i in range(n)]
L = ["import std.alloc;", "fn main(): int64 {", "  var d: int64 := 0;", "  var a: int64 := 0;",
     "  var b: int64 := 0;", "  var c: int64 := 0;"]
exp = []
def arr(name, ws):
    out = [f"  {name} := alloc({8 * len(ws)});"]
    for i, w in enumerate(ws): out.append(f"  poke64({name} + {8 * i}, {lit(w)});")
    return out
for n in (1, 2, 3, 8, 17):
    def rw():
        r = rnd.random()
        if r < 0.15: return 0
        if r < 0.3:  return M64
        return rnd.getrandbits(64)
    A = [rw() for _ in range(n)]; B = [rw() for _ in range(n)]; D0 = [rw() for _ in range(n)]
    W = rw()
    L += arr("a", A) + arr("b", B) + arr("d", D0)
    # mp_add
    L += [f"  c := mp_add(d, a, b, {n});", "  PrintLn(c);"]
    L += [f"  PrintLn(peek64(d + {8*i}));" for i in range(n)]
    s = words_to_int(A) + words_to_int(B)
    exp.append(s >> (64 * n))
    exp += [s64(w) for w in int_to_words(s, n)]
    # mp_sub
    L += [f"  c := mp_sub(d, a, b, {n});", "  PrintLn(c);"]
    L += [f"  PrintLn(peek64(d + {8*i}));" for i in range(n)]
    s = words_to_int(A) - words_to_int(B)
    exp.append(1 if s < 0 else 0)
    exp += [s64(w) for w in int_to_words(s % (1 << (64 * n)), n)]
    # mp_mul_add(d, a, n, w): d := d + a*w, Rueckgabe = Uebertrag
    L += arr("d", D0)
    L += [f"  c := mp_mul_add(d, a, {n}, {lit(W)});", "  PrintLn(c);"]
    L += [f"  PrintLn(peek64(d + {8*i}));" for i in range(n)]
    t = words_to_int(D0) + words_to_int(A) * W
    exp.append(t >> (64 * n))
    exp += [s64(w) for w in int_to_words(t, n)]
L += ["  return 0;", "}"]
open(os.path.join(T, "mp.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
PY
build() { local n=$1; shift; ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/mp.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import sys
b=open(sys.argv[1],'rb').read()
import re
pats={'mulx':rb'\xc4[\x00-\xff]\xfb\xf6',   # VEX: R/X/B-Bits abhaengig von den Registern
        'adcx':rb'\x66[\x40-\x4f]\x0f\x38\xf6',
        'adox':rb'\xf3[\x40-\x4f]\x0f\x38\xf6',
        'mul':rb'[\x40-\x4f]\xf7[\xe0-\xe7]'}
print(len(re.findall(pats[sys.argv[2]], b)))" "$1" "$2"; }
if build base; then
  ( ulimit -c 0; "$TMP/base" > "$TMP/base.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/base.out" "$TMP/exp.txt"; then ok "Basisweg (ADC/SBB/MUL) auf dem Host: alle Worte und Uebertraege gegen Python-Bigint"; else no "Basisweg weicht ab (rc=$rc)"; diff "$TMP/base.out" "$TMP/exp.txt" | head -4; fi
else no "Basisweg uebersetzt nicht"; sed -n 1,3p "$TMP/base.log"; fi
if build adx --target-cpu=bmi2,adx; then
  ( ulimit -c 0; "$TMP/adx" > "$TMP/adx.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/adx.out" "$TMP/exp.txt"; then ok "ADX-Weg (MULX + ADCX/ADOX) auf dem Host: dieselben Werte wie der Basisweg"; else no "ADX-Weg weicht ab (rc=$rc)"; diff "$TMP/adx.out" "$TMP/exp.txt" | head -4; fi
  if [ "$(cnt "$TMP/adx" mulx)" -ge 1 ] && [ "$(cnt "$TMP/adx" adcx)" -ge 1 ] && [ "$(cnt "$TMP/adx" adox)" -ge 1 ]; then ok "Erzeugnis mit +adx,+bmi2: MULX $(cnt "$TMP/adx" mulx), ADCX $(cnt "$TMP/adx" adcx), ADOX $(cnt "$TMP/adx" adox)"; else no "Erzeugnis mit Zusage ohne MULX/ADCX/ADOX"; fi
else no "ADX-Weg uebersetzt nicht"; sed -n 1,3p "$TMP/adx.log"; fi
if [ "$(cnt "$TMP/base" mulx)" -eq 0 ] && [ "$(cnt "$TMP/base" adcx)" -eq 0 ] && [ "$(cnt "$TMP/base" adox)" -eq 0 ] && [ "$(cnt "$TMP/base" mul)" -ge 1 ]; then ok "Erzeugnis ohne Zusage: kein MULX/ADCX/ADOX, MUL vorhanden ($(cnt "$TMP/base" mul))"; else no "Erzeugnis ohne Zusage: MULX $(cnt "$TMP/base" mulx), ADCX $(cnt "$TMP/base" adcx), ADOX $(cnt "$TMP/base" adox), MUL $(cnt "$TMP/base" mul)"; fi
if build only_adx --target-cpu=adx; then
  if [ "$(cnt "$TMP/only_adx" mulx)" -eq 0 ] && [ "$(cnt "$TMP/only_adx" adcx)" -eq 0 ]; then ok "+adx ohne +bmi2: Basisweg, kein MULX (MULX braucht BMI2)"; else no "+adx allein erzeugt MULX/ADCX"; fi
else no "+adx allein uebersetzt nicht"; fi
if ( ulimit -c 0; QEMU_X=$(command -v qemu-x86_64); [ -n "$QEMU_X" ] && "$QEMU_X" -cpu max "$TMP/adx" > "$TMP/adx_q.out" ); rc=$?; [ "$rc" -eq 0 ] && cmp -s "$TMP/adx_q.out" "$TMP/exp.txt"; then ok "ADX-Weg unter qemu-x86_64 -cpu max: dieselben Werte"; else no "ADX-Weg unter qemu-x86_64 weicht ab (rc=$rc)"; fi
printf 'import std.alloc;\n@cpu(sse4, avx2, adx)\nfn f(d: int64, a: int64, n: int64, w: int64): int64 { return mp_mul_add(d, a, n, w); }\nfn main(): int64 { return 0; }\n' > "$TMP/mix.lyx"
if ( cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/mix.lyx" -o "$TMP/mix" ) >"$TMP/mix.log" 2>&1; then no "@cpu(sse4, avx2, adx) wird nicht abgewiesen"
elif grep -q "bmi1/bmi2/adx zusammen mit mehr als einer Stufe" "$TMP/mix.log"; then ok "@cpu(sse4, avx2, adx) wird abgewiesen"
else no "@cpu(sse4, avx2, adx): Abweisung ohne die erwartete Meldung"; sed -n 1,2p "$TMP/mix.log"; fi
if build arm_cm --target=arm64; then ok "arm64 uebersetzt weiter (mp_* dort seit #2874)"; else no "arm64 Uebersetzung kaputt"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
