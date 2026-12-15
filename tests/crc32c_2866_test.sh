#!/usr/bin/env bash
# tests/crc32c_2866_test.sh — crc32c (CRC-32C, Castagnoli) als Builtin 787 (#2866).
#
# Gemessen werden drei Dinge:
#
#   1. Der WERT. Die Hardware-Fassung (sse4, CRC32 je Byte) und der Rueckfall
#      ohne Zusage rechnen gegen eine unabhaengige Referenz (Python, bitweise)
#      ueber 41 Praefixlaengen (0..40, also auch 0,1,7,8,9,15,16,17) sowie den
#      Pruefvektor "123456789" -> 0xE3069283. Ein reiner Invariantentest waere
#      hier blind (#1829).
#
#   2. Beidseitig am ERZEUGNIS (#1823): mit Zusage steht der Befehl
#      CRC32 eax, cl (F2 0F 38 F0 C1) im Code, ohne Zusage steht er NICHT drin,
#      dort liegt dafuer die Polynommaske des Rueckfalls (81 E1 78 3B F6 82).
#
#   3. Die Ziele ohne Emitter-Zweig brechen LAUT ab (arm64, riscv64, lyxos).
#
# Die beiden Fassungen stehen in GETRENNTEN Programmen. Eine Zusage an einer
# Funktion laeuft in die naechste ohne @cpu hinein (vorbestehend, popcount hat
# es ebenso; Folge-Issue, siehe Bericht) -- ein gemeinsames Programm wuerde den
# Rueckfall-Fall also gar nicht erzeugen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Gemeinsamer Programmrumpf: fuellt einen Puffer und gibt je Praefixlaenge
# 0..40 den CRC aus, dazu den Pruefvektor.
kopf() {
  cat <<'LYX'
import src.std.io;
fn main(): int64 {
  var buf: int64 := alloc(64);
  poke8(buf + 0, 49); poke8(buf + 1, 50); poke8(buf + 2, 51); poke8(buf + 3, 52);
  poke8(buf + 4, 53); poke8(buf + 5, 54); poke8(buf + 6, 55); poke8(buf + 7, 56);
  poke8(buf + 8, 57);
  var pv: int64 := crc32c(buf, 9);
  PrintLn(pv);
  var i: int64 := 0;
  while (i < 64) { poke8(buf + i, (i * 37 + 11) & 255); i := i + 1; }
  var n: int64 := 0;
  while (n <= 40) {
    var r: int64 := crc32c(buf, n);
    PrintLn(r);
    n := n + 1;
  }
  return 0;
}
LYX
}

# Hardware-Fassung: nur diese Funktion traegt die Zusage, und sie ist das
# einzige, was crc32c aufruft -- die Zusage kann so nicht in den Rueckfall
# hineinlaufen.
{ echo '@cpu(sse4)'; echo 'fn crc32c_zu(a: int64, n: int64): int64 { return crc32c(a, n); }'; } > "$TMP/zu_fn.lyx"
kopf | sed 's/var r: int64 := crc32c(buf, n);/var r: int64 := crc32c_zu(buf, n);/; s/var pv: int64 := crc32c(buf, 9);/var pv: int64 := crc32c_zu(buf, 9);/' > "$TMP/zu_main.lyx"
{ sed -n '1p' "$TMP/zu_main.lyx"; cat "$TMP/zu_fn.lyx"; sed -n '2,$p' "$TMP/zu_main.lyx"; } > "$TMP/hw.lyx"
# Rueckfall: keine Zusage, direkt crc32c.
kopf > "$TMP/sw.lyx"

# Referenz, unabhaengig von Lyx: bitweise CRC-32C.
python3 -I - > "$TMP/ref.txt" <<'PY'
def c32c(b):
    c = 0xFFFFFFFF
    for x in b:
        c ^= x
        for _ in range(8):
            c = (c >> 1) ^ (0x82F63B78 if c & 1 else 0)
    return c ^ 0xFFFFFFFF
print(c32c(b"123456789"))
buf = bytes(((i * 37 + 11) & 255) for i in range(64))
for n in range(41):
    print(c32c(buf[:n]))
PY

for v in hw sw; do
  if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/$v.lyx" -o "$TMP/$v" >"$TMP/$v.log" 2>&1); then
    ( ulimit -c 0; "$TMP/$v" > "$TMP/$v.out" ); rc=$?
    if [ "$rc" -eq 0 ] && cmp -s "$TMP/$v.out" "$TMP/ref.txt"; then
      ok "crc32c $v-Fassung: 41 Praefixlaengen und Pruefvektor 0xE3069283 stimmen mit der Referenz ueberein"
    else
      no "crc32c $v-Fassung weicht ab (rc=$rc)"; diff "$TMP/$v.out" "$TMP/ref.txt" | head -4
    fi
  else
    no "crc32c $v-Fassung uebersetzt nicht"; sed -n '1,4p' "$TMP/$v.log"
  fi
done

# Beidseitig am Erzeugnis.
hwc=$(python3 -I -c "import sys;print(open(sys.argv[1],'rb').read().count(bytes.fromhex('f20f38f0c1')))" "$TMP/hw")
swc=$(python3 -I -c "import sys;print(open(sys.argv[1],'rb').read().count(bytes.fromhex('f20f38f0c1')))" "$TMP/sw")
swm=$(python3 -I -c "import sys;print(open(sys.argv[1],'rb').read().count(bytes.fromhex('81e1783bf682')))" "$TMP/sw")
if [ "$hwc" -ge 1 ]; then ok "mit sse4-Zusage steht CRC32 im Erzeugnis ($hwc Stelle(n))"; else no "mit sse4-Zusage fehlt CRC32 im Erzeugnis"; fi
if [ "$swc" -eq 0 ] && [ "$swm" -ge 1 ]; then ok "ohne Zusage kein CRC32, dafuer die Rueckfall-Polynommaske ($swm Stelle(n))"; else no "ohne Zusage: CRC32=$swc Polynommaske=$swm"; fi

# Ziele ohne Zweig: laut, mit der ID im Wortlaut.
for t in arm64 riscv64 lyxos; do
  if (cd "$ROOT" && timeout 200 "$LYXC" --target=$t --std-path="$ROOT" "$TMP/sw.lyx" -o "$TMP/x_$t" >"$TMP/x_$t.log" 2>&1); then
    no "--target=$t uebersetzt crc32c still"
  elif grep -q "Builtin-ID 787 (crc32c)" "$TMP/x_$t.log"; then
    ok "--target=$t bricht laut ab (Builtin-ID 787)"
  else
    no "--target=$t scheitert ohne die Meldung zur ID 787"
  fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
