#!/usr/bin/env bash
# tests/reichweite_32bit_4026_test.sh — Spruenge/Aufrufe jenseits der Befehls-
# reichweite brechen auf arm-cm4/xtensa LAUT ab (#4026, Folge aus #3831):
# J (128 KB), CALL0 (512 KB), L32R (256 KB), B<cond>.W (1 MB).
# Vor #4026 nie ausgeloest, also nie belegt. Gegenprobe: dieselbe Form klein
# uebersetzt fehlerfrei.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0

schreibe() { # faktor
python3 - "$TMP" "$1" <<'PY'
import sys
d, f = sys.argv[1], int(sys.argv[2])
def body(n): return "  x := x + 123456789012345;\n" * max(1, n // f)
def w(name, text): open("%s/%s.lyx" % (d, name), "w").write(text)
kopf = "fn main(): int64 {\n var x: int64 := 0;\n"
w("j", kopf + " if (x == 1) {\n" + body(3000) + " }\n return 0;\n}\n")
w("call", "".join("fn f%d(x: int64): int64 {\n%s return x;\n}\n" % (i, body(1500)) for i in range(8))
          + kopf + "".join(" x := f%d(x);\n" % i for i in range(8)) + " return 0;\n}\n")
w("l32r", "var g: int64 := 0;\n" + kopf + body(4000) + " x := g;\n return 0;\n}\n")
w("b", kopf + " if (x == 1) {\n" + body(30000) + " }\n return 0;\n}\n")
PY
}
bau() { (cd "$TMP" && ulimit -v 8000000 && timeout 300 "$LYXC" --std-path="$ROOT" "$1.lyx" --target="$2" -o "$1.elf" >"$TMP/$1.log" 2>&1); }

for p in "j esp32 Sprung weiter als 128 KB" "call esp32 Aufruf weiter als 512 KB" \
         "l32r esp32 L32R erreicht den Literal-Pool nicht" "b arm-cm4 bedingter Sprung weiter als 1 MB"; do
  read -r n z text <<<"$p"
  schreibe 1000
  if bau "$n" "$z"; then echo "PASS $n klein uebersetzt"; PASS=$((PASS+1)); else echo "FAIL $n klein: $(grep -m1 -i error "$TMP/$n.log")"; FAIL=$((FAIL+1)); fi
  schreibe 1; rm -f "$TMP/$n.elf"
  bau "$n" "$z"; rc=$?
  if [ $rc -ne 0 ] && [ ! -e "$TMP/$n.elf" ] && grep -qF "$text" "$TMP/$n.log"; then echo "PASS $n abgewiesen"; PASS=$((PASS+1)); else echo "FAIL $n: rc=$rc $(grep -m1 -i error "$TMP/$n.log")"; FAIL=$((FAIL+1)); fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
