#!/usr/bin/env bash
# tests/ir_opcode_erzeuger_3354_test.sh — #3354: Opcode -> Erzeuger in ir_lower.
#
# Warum: die `opBehandelt`-Listen der Backends fuehren jeden IRO_*, zu dem es einen
# Zweig gibt -- auch die, die KEIN Lowerer je erzeugt. Damit zeigen sie Abdeckung, die
# es nicht gibt: der Zweig ist nie gelaufen und wird nie gemessen. Dieser Waechter haelt
# die Liste der Opcodes OHNE Erzeuger offen aus (tests/ir-opcode-ohne-erzeuger.txt):
#   * ein Opcode ohne Erzeuger, der nicht auf der Liste steht  -> rot (neuer toter Opcode,
#     oder der Erzeuger wurde entfernt);
#   * ein Opcode auf der Liste, der inzwischen einen Erzeuger hat -> rot (Eintrag streichen,
#     sonst verrottet die Liste).
#
# Erzeuger = ein Vorkommen von IRO_X in src/ir_lower.lyx oder src/ir_optimize.lyx ausserhalb
# von Kommentaren, das kein Vergleich (`== IRO_X`, `!= IRO_X`) ist. Das ist eine Naeherung
# (ein Opcode, der nur ueber eine berechnete Zahl entsteht, wuerde als erzeugerlos gelten);
# ein falscher Alarm wird mit Beleg in die Liste eingetragen, nicht still weggefiltert.
# Zeilen der Liste: `IRO_NAME<TAB>Zahl der Backend-Vorkommen` (nur zur Information).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LISTE="$ROOT/tests/ir-opcode-ohne-erzeuger.txt"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat "$ROOT/src/ir_lower.lyx" "$ROOT/src/ir_optimize.lyx" | sed 's,//.*,,' > "$TMP/erzeuger.txt"
( cd "$ROOT" && find src/backend -name '*.lyx' ; echo src/codegen_x86.lyx ) | while read -r f; do sed 's,//.*,,' "$ROOT/$f"; done > "$TMP/backends.txt"

grep -oE '^pub con IRO_[A-Z0-9_]+' "$ROOT/src/ir.lyx" | awk '{print $3}' > "$TMP/ops.txt"
gesamt=$(wc -l < "$TMP/ops.txt")
: > "$TMP/ohne.txt"
while read -r op; do
  if ! grep -E "\\b$op\\b" "$TMP/erzeuger.txt" | grep -vE "(==|!=)[[:space:]]*$op\\b|\\b$op[[:space:]]*(==|!=)" | grep -q .; then
    echo "$op" >> "$TMP/ohne.txt"
  fi
done < "$TMP/ops.txt"
ohne=$(wc -l < "$TMP/ohne.txt")
echo "IRO_*: $gesamt, davon ohne Erzeuger in ir_lower/ir_optimize: $ohne"

grep -vE '^\s*(#|$)' "$LISTE" | awk '{print $1}' | sort > "$TMP/liste.txt"
sort "$TMP/ohne.txt" > "$TMP/ohne.s"

neu=$(comm -13 "$TMP/liste.txt" "$TMP/ohne.s" | tr '\n' ' ')
if [ -z "$neu" ]; then ok "kein Opcode ohne Erzeuger ausserhalb der Liste"; else no "Opcodes ohne Erzeuger, nicht in der Liste" "$neu"; fi
alt=$(comm -23 "$TMP/liste.txt" "$TMP/ohne.s" | tr '\n' ' ')
if [ -z "$alt" ]; then ok "jeder Listeneintrag ist weiterhin erzeugerlos"; else no "Eintraege mit inzwischen vorhandenem Erzeuger (streichen)" "$alt"; fi
unbekannt=$(comm -23 "$TMP/liste.txt" <(sort "$TMP/ops.txt") | tr '\n' ' ')
if [ -z "$unbekannt" ]; then ok "jeder Listeneintrag ist ein IRO_* aus ir.lyx"; else no "Listeneintrag ohne Opcode in ir.lyx" "$unbekannt"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
