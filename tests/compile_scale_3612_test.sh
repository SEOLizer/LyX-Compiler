#!/usr/bin/env bash
# tests/compile_scale_3612_test.sh — #3612: Uebersetzungszeit bei vielen
# Modul-Variablen und vielen Locals muss linear bleiben. Vor dem Fix kostete die
# Deklarationsprufung je Variable einen Durchlauf ueber alle Top-Level-Knoten
# (Codegen) bzw. ueber alle Symbole der Ebene (sema): bei 30000 Eintraegen
# brauchte der Fall 12 bis 37 Sekunden, danach Bruchteile einer Sekunde.
# Zeiturteil: steht in liste-seriell.txt, damit parallele Last es nicht verfaelscht.
#
# Aufruf: compile_scale_3612_test.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
N=30000
BUDGET_MS=5000     # je Uebersetzung; danach wird die Zeit als Fehler gewertet (nach dem Fix ~0,3 s)
PASS=0; FAIL=0

ok()   { echo "PASS $1"; PASS=$((PASS+1)); }
nok()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Fall NAME: erzeugt Quelle, uebersetzt unter Zeitbudget, prueft Ausgabe 29999.
fall() {
  local name="$1" src="$TMP/$1.lyx" bin="$TMP/$1.bin" t0 t1 ms
  case "$name" in
    glob) awk -v n=$N 'BEGIN{for(i=0;i<n;i++) printf "var g%d: int64 := %d;\n", i, i;
                         printf "fn main(): int64 { PrintLn(g0 + g%d); return 0; }\n", n-1}' > "$src" ;;
    loc)  awk -v n=$N 'BEGIN{print "fn main(): int64 {";
                         for(i=0;i<n;i++) printf "  var l%d: int64 := %d;\n", i, i;
                         printf "  PrintLn(l0 + l%d);\n  return 0;\n}\n", n-1}' > "$src" ;;
  esac
  t0=$(date +%s%N)
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$src" -o "$bin") >"$TMP/$name.log" 2>&1
  local rc=$?
  t1=$(date +%s%N); ms=$(( (t1 - t0) / 1000000 ))
  if [ $rc -ne 0 ]; then nok "$name" "uebersetzt nicht (rc=$rc)"; return; fi
  if [ $ms -gt $BUDGET_MS ]; then nok "$name" "Uebersetzung ${ms} ms > ${BUDGET_MS} ms (quadratisch?)"; return; fi
  local out; out="$("$bin" 2>/dev/null)"
  if [ "$out" = "29999" ]; then ok "$name (${ms} ms)"; else nok "$name" "Ausgabe '$out', erwartet 29999"; fi
}

fall glob
fall loc
echo "--- $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
