#!/usr/bin/env bash
# tests/win_arm64_printf_3380_test.sh — #3380: Printf("%f") auf win-arm64 druckt
# FloatToStr(x, 6) wie der gemeinsame Formatierer (a64FloatToStr, #3300).
#
# Vorher: der Helfer wab_emitPrintfFullHelper zerlegte den Wert in ganzen Teil
# und abgeschnittenen Bruchteil (0.9999999 -> "0.999999", 0.000123 -> "0.123")
# und hatte zusaetzlich ein FABS mit falscher Kodierung (0x1E608108 ist kein
# Befehl): der Aufruf endete mit SIGILL. Gemessen wird am ERZEUGNIS, nicht am
# Gefuehl:
#   1. das win-arm64-PE entsteht; die Helferbytes stehen darin;
#   2. die Helferbytes laufen unter qemu-aarch64 (der Trampolin ersetzt nur das
#      Schreiben, Windows-WriteFile gibt es hier nicht) und liefern fuer 25
#      Werte (Rundung, Uebertrag, Exponent, -0.0, nan, inf, -inf) dieselbe
#      Zeile wie FloatToStr(x, 6) auf linux-arm64 unter qemu.
# Ein ARM64-PE laeuft sonst nirgends (kein Geraet, kein wine-arm64).
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 || [ -z "${QEMU_ARM64:-}" ]; then
  echo "SKIP: aarch64-linux-gnu-gcc oder qemu-aarch64 fehlt -- Helferbytes nicht ausfuehrbar"
  echo "0 PASS, 0 FAIL"; exit 0
fi

# ---- 1. PE mit Printf("%f") bauen; Helfer im Erzeugnis finden
printf 'import src.std.io;\nfn main(): int64 {\n  Printf("%%f\\n"c, 0.9999999);\n  return 0;\n}\n' > "$TMP/pf.lyx"
if ! "$LYXC" --std-path=. --target=windows-arm64 "$TMP/pf.lyx" -o "$TMP/pf.exe" > "$TMP/pf.log" 2>&1; then
  bad "windows-arm64-Bau: $(head -c 300 "$TMP/pf.log")"
  echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
python3 -I - "$TMP/pf.exe" "$TMP/blob.bin" <<'PY' || { bad "Helferbytes nicht gefunden"; echo "$PASS PASS, $FAIL FAIL"; exit 1; }
import struct, sys
d = open(sys.argv[1], 'rb').read()
pf = struct.pack('<I', 0xA9B953F3)   # Prolog Printf-Vollhelfer (stp x19,x20,[sp,#-112]!)
fm = struct.pack('<I', 0xA9B67BFD)   # Prolog F64FMT (stp x29,x30,[sp,#-160]!)
pfs = [i for i in range(len(d) - 3) if d[i:i+4] == pf]
fms = [i for i in range(len(d) - 3) if d[i:i+4] == fm]
if len(pfs) != 1 or len(fms) != 1 or fms[0] - pfs[0] != 1248 - 820:
    sys.exit(1)
base = pfs[0] - 820                  # Helfer 0 (wab_printstr) liegt bei base
open(sys.argv[2], 'wb').write(d[base:base + 1692])
PY
ok "PE mit Printf(\"%f\") gebaut; Helfer (Printf 820, F64FMT 1248) im Erzeugnis"

# ---- 2. Werte: Referenz = FloatToStr(x,6) auf linux-arm64 unter qemu
VALS="0.9999999 1.5 0.000123 -0.5 2.0000005 0.0 -0.0 0.0000001 999999.9999999 123.456 -123.4567895 9000000000000000000.0 15000000000000000000.0 0.0000005 2.5 1000000000000000000.0 0.1 1234567.0000005 -0.000000001 4500000000000000000.0 8999999900000000000.0 -9500000000000000000.0"
python3 -I - "$TMP" $VALS <<'PY'
import struct, sys
tmp = sys.argv[1]; vals = sys.argv[2:]
with open(tmp + '/vals.txt', 'w') as f:
    for v in vals:
        f.write(format(struct.unpack('>Q', struct.pack('>d', float(v)))[0], '016x') + '\n')
    for b in ['7ff0000000000000', 'fff0000000000000', '7ff8000000000000']:
        f.write(b + '\n')
lines = ['import src.std.io;', 'fn main(): int64 {']
lines += [f'  PrintLn(FloatToStr({v}, 6));' for v in vals]
lines += ['  var z: f64 := 0.0;', '  var pinf: f64 := 1.0 / z;', '  var ninf: f64 := 0.0 - pinf;',
          '  var nn: f64 := z / z;', '  PrintLn(FloatToStr(pinf, 6));', '  PrintLn(FloatToStr(ninf, 6));',
          '  PrintLn(FloatToStr(nn, 6));', '  return 0;', '}']
open(tmp + '/ref.lyx', 'w').write('\n'.join(lines) + '\n')
PY
if ! ( "$LYXC" --std-path=. --target=arm64 "$TMP/ref.lyx" -o "$TMP/ref.arm" > "$TMP/ref.log" 2>&1 ) ; then
  bad "Referenz-Bau linux-arm64: $(head -c 300 "$TMP/ref.log")"
  echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
( cd "$TMP" && "$QEMU_ARM64" -L /usr/aarch64-linux-gnu ./ref.arm > "$TMP/ref.out" 2>/dev/null )

# ---- 3. Helferbytes unter qemu ausfuehren (Trampolin fuer das Schreiben)
cat > "$TMP/blobh.c" <<'CEOF'
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <sys/mman.h>
typedef void (*printf_fn)(const char *fmt, uint64_t a1, uint64_t a2, uint64_t a3);
static void harness_printstr(const char *p, long n) { fwrite(p, 1, (size_t)n, stdout); }
int main(int argc, char **argv) {
  static unsigned char blob[1692];
  FILE *f = fopen(argv[1], "rb");
  if (!f || fread(blob, 1, sizeof blob, f) != sizeof blob) return 2;
  fclose(f);
  unsigned char *m = mmap(NULL, 4096, PROT_READ|PROT_WRITE|PROT_EXEC, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
  if (m == MAP_FAILED) return 3;
  memcpy(m, blob, sizeof blob);
  uint32_t t0 = 0x58000050, t1 = 0xD61F0200;      /* LDR x16,#8 ; BR x16 */
  uint64_t addr = (uint64_t)(uintptr_t)harness_printstr;
  memcpy(m, &t0, 4); memcpy(m + 4, &t1, 4); memcpy(m + 8, &addr, 8);
  printf_fn pf = (printf_fn)(void *)(m + 820);
  char line[64];
  while (fgets(line, sizeof line, stdin)) {
    pf("%f\n", strtoull(line, NULL, 16), 0, 0);
  }
  return 0;
}
CEOF
if ! aarch64-linux-gnu-gcc -static -O0 -o "$TMP/blobh" "$TMP/blobh.c" > "$TMP/gcc.log" 2>&1; then
  bad "Harness-Bau: $(head -c 200 "$TMP/gcc.log")"
  echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
( cd "$TMP" && "$QEMU_ARM64" -L /usr/aarch64-linux-gnu ./blobh blob.bin < vals.txt > win.out 2>/dev/null ); rc=$?
if [ "$rc" -ne 0 ]; then
  bad "Helferbytes laufen nicht durch (rc=$rc; 132 = SIGILL)"
elif diff -q "$TMP/ref.out" "$TMP/win.out" >/dev/null; then
  ok "win-arm64-Helfer == FloatToStr(x,6) auf linux-arm64, $(wc -l < "$TMP/win.out") Werte"
else
  bad "Werte weichen ab: $(diff "$TMP/ref.out" "$TMP/win.out" | head -c 300)"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
