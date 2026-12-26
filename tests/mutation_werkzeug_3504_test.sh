#!/usr/bin/env bash
# tests/mutation_werkzeug_3504_test.sh — #3504: ordnet tools/lint_mutation.sh
# bekannte, von Hand eingebaute Compilerfehler richtig ein?
#
# Gegenproben in EINEM Lauf an cg_foldConst:
#   * `*` faltet als `+`            -> GETOETET (der Test sieht 13 statt 42)
#   * `<<` faltet als `>>`          -> UEBERLEBT (der Test prueft keine Schiebung,
#                                      der Korpus sieht die Aenderung)
#   * `ni < 0` -> `ni <= -1`        -> OHNE_WIRKUNG (gleichwertig, bytegleich)
# Dazu: -w begrenzt auf die Funktion, und der Baum bleibt unveraendert.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="${TMPDIR:-/tmp}/mw3504.$$"; mkdir -p "$T/korpus"; trap 'rm -rf "$T"' EXIT
baum() { find "$ROOT/src" -type f -newer "$T/marke" | head -3; }
: > "$T/marke"
vorher="$(sha256sum "$ROOT/src/codegen_x86.lyx")"

# Funktionsgrenze: alle Mutanten liegen im Rumpf von cg_foldConst
aus="$(bash "$ROOT/tools/lint_mutation.sh" -w -l "$ROOT/src/codegen_x86.lyx" -f cg_foldConstRoh -o "$T/w" 2>&1)"
grenze="$(printf '%s\n' "$aus" | sed -n 's/^Bereich cg_foldConstRoh: Zeilen //p')"
if [ -n "$grenze" ] && awk -F'\t' -v a="${grenze%:*}" -v b="${grenze#*:}" '$3 < a || $3 > b { x = 1 } { n[$2] = 1 }
     END { exit !(x == 0 && n["ROR"] && n["RET"] && n["BED"] && n["ARI"]) }' "$T/w/mutanten.tsv"; then
  ok funktionsgrenze
else no funktionsgrenze "$aus"; fi

# Seit #3174 rechnet EINE Tabelle (LyxKonstBinop/-Unop); die Handmutanten stehen an deren Aufrufen.
printf 'self.foldBuf := LyxKonstBinop(bop, lv, rv);\tself.foldBuf := LyxKonstBinop(bop, lv + 1, rv);\nif (LyxKonstUnBekannt(uop) != 0) {\tif (0 != 0) {\nif (ni < 0) { return 0; }\tif (ni <= -1) { return 0; }\n' > "$T/hand.tsv"
cat > "$T/k.lyx" <<'LYX'
fn main(): int64 { PrintInt(6 * 7); return 0; }
LYX
cat > "$T/korpus/s.lyx" <<'LYX'
fn main(): int64 { PrintInt(6 * 7); PrintInt(5 << 2); PrintInt(-(3 + 2)); return 0; }
LYX
cat > "$T/faltung.sh" <<EOT
"\$LYXC" --std-path="$ROOT" "$T/k.lyx" -o "$T/k.bin.\$\$" >/dev/null 2>&1 && [ "\$("$T/k.bin.\$\$")" = 42 ]
EOT

# Die Grundlinie ist ein Selbstbau: mehr als die 60 s/4 GB des Guards (#1294).
aus="$(HOST="$LYXC" LYXC_TIMEOUT=300 LYXC_VM_KB=8000000 bash "$ROOT/tools/lint_mutation.sh" -l "$ROOT/src/codegen_x86.lyx" -f cg_foldConstRoh -m "$T/hand.tsv" \
       -t "$T/faltung.sh" -c "$T/korpus" -S -j 2 -o "$T/l" 2>&1)" || no lauf "$aus"
urteil() { awk -F'\t' -v n="$1" '$1 == n { print $5 }' "$T/l/ergebnis.tsv"; }
for f in "1 GETOETET mul_getoetet" "2 UEBERLEBT shl_ueberlebt" "3 OHNE_WIRKUNG gleichwertig_ohne_wirkung"; do
  set -- $f
  if [ "$(urteil "$1")" = "$2" ]; then ok "$3"; else no "$3" "erwartet $2, bekommen '$(urteil "$1")' -- $aus"; fi
done

if [ "$(sha256sum "$ROOT/src/codegen_x86.lyx")" = "$vorher" ] && [ -z "$(baum)" ]; then
  ok baum_unveraendert
else no baum_unveraendert "$(baum)"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
