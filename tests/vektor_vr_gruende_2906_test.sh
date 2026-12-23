#!/usr/bin/env bash
# tests/vektor_vr_gruende_2906_test.sh -- #2906: der Reduktionserkenner
# (cg_vrErkennen) meldet seinen Ablehnungsgrund.
#
# Bis dahin stieg cg_vrErkennen an dreissig Stellen mit nacktem `return 0`
# aus; wer eine Summenschleife schrieb, die nicht auf den Vektorweg kam,
# erfuhr nicht, warum -- das Protokoll nannte nur den Grund des ABBILDUNGS-
# Erkenners, eine Aussage ueber ein anderes Muster, die wie eine Erklaerung
# aussieht und keine ist.
#
# Geprueft wird am Entscheidungsprotokoll (--compile-profile-level=detailed),
# je Fall EIN Programm, das genau an einer Stelle ausfaellt:
#   * der erwartete VR_-Grund steht da, und er ist der EINZIGE VR_-Grund --
#     vertauschte oder zusammengelegte Namen waeren die zu erwartende Fehlerart;
#   * der Gegenfall: eine Reduktion, die vektorisiert WIRD, meldet `applied`
#     (VR_APPLIED_SUM) und keinen VR_-Ablehnungsgrund;
#   * am Quelltext: in cg_vrErkennen steht kein nacktes `return 0;` mehr -- ein
#     uebersehener Ausstieg waere still, und das beendet dieses Issue gerade.
# Die Gruende aendern kein Byte des Erzeugnisses; das beweist der Selbstbau
# (gen2 == gen3) und der Vektortest vektor_reduktion_2335_test.sh.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
export LYXC
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

mach() { # $1 = Name, $2 = Schleife
  cat > "$TMP/$1.lyx" <<EOT
import std.io;

var gs: int64 := 0;
var gi: int64 := 0;

fn hilf(x: int64): int64 { return x + 1; }

fn main(): int64 {
  var n: int64 := 37;
  var a: int64 := alloc(512);
  var s: int64 := 0;
  var t: int64 := 0;
  var k: int64 := 1;
  var i: int64 := 0;
$2
  PrintStrLn("FERTIG"c);
  return 0;
}
EOT
}

gruende() { # $1 = Name -> "<outcome> <reason_code>" je Entscheidung des eigenen Programms
  ( cd "$TMP" && "$LYXC" --std-path="$ROOT" --compile-profile --compile-profile-level=detailed "$1.lyx" -o "$1" ) >"$TMP/$1.blog" 2>&1 || { echo "BAUFEHLER"; return; }
  python3 -I - "$TMP/$1.lyxc-profile.json" "$1.lyx" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
for x in d.get('decisions',[]):
    if x.get('pass_id')!='vectorize': continue
    f=(x.get('location') or {}).get('file') or ''
    if f.endswith(sys.argv[2]): print('%s %s' % (x.get('outcome'), x.get('reason_code')))
PY
}

pruefe() { # $1 = Name, $2 = erwarteter Grund, $3 = Schleife
  mach "$1" "$3"
  local G; G="$(gruende "$1")"
  if echo "$G" | grep -q BAUFEHLER; then no "$1" "uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/$1.blog")"; return; fi
  local vr; vr="$(echo "$G" | grep '^rejected VR_' | sort -u)"
  if [ "$vr" = "rejected $2" ]; then ok "$1 -> $2"
  else no "$1" "erwartet genau 'rejected $2', Profil nennt VR: $(echo "$vr" | tr '\n' ';')"; fi
}

pruefe bed_le      VR_COND_NOT_LT         '  while (i <= n) { s := s + peek32(a + i * 4); i := i + 1; }'
pruefe schranke    VR_BOUND_NOT_LOCAL     '  while (i < 10) { s := s + peek32(a + i * 4); i := i + 1; }'
pruefe schritt2    VR_STEP_NOT_ONE        '  while (i < n) { s := s + peek32(a + i * 4); i := i + 2; }'
pruefe summe_links VR_SUM_LEFT_NOT_ACC    '  while (i < n) { s := t + peek32(a + i * 4); i := i + 1; }'
pruefe minus       VR_SUM_NOT_PLUS        '  while (i < n) { s := s - peek32(a + i * 4); i := i + 1; }'
pruefe kein_aufruf VR_ADDEND_NOT_CALL     '  while (i < n) { s := s + i; i := i + 1; }'
pruefe kein_peek   VR_ADDEND_NOT_PEEK     '  while (i < n) { s := s + hilf(i); i := i + 1; }'
pruefe maske_breit VR_MASK_WRONG_FOR_WIDTH '  while (i < n) { s := s + (peek32(a + i * 4) & 0xFF); i := i + 1; }'
pruefe zu_lang     VR_BODY_TOO_LONG       '  while (i < n) { s := s + peek32(a + i * 4); t := t + 1; i := i + 1; }'
pruefe zaehler_n    VR_COUNTER_IS_BOUND    '  while (i < i) { s := s + peek32(a + i * 4); i := i + 1; }'
pruefe schritt_minus VR_STEP_NOT_PLUS      '  while (i < n) { s := s + peek32(a + i * 4); i := i - 1; }'
pruefe schritt_var  VR_STEP_NOT_LITERAL    '  while (i < n) { s := s + peek32(a + i * 4); i := i + k; }'
pruefe schritt_n    VR_STEP_NOT_FROM_COUNTER '  while (i < n) { s := s + peek32(a + i * 4); i := n + 1; }'
pruefe schritt_ziel VR_STEP_TARGET_NOT_COUNTER '  while (i < n) { s := s + peek32(a + i * 4); t := t + 1; }'
pruefe beginnt_if   VR_FIRST_NOT_ASSIGN    '  while (i < n) { if (i > 3) { s := 1; } i := i + 1; }'
pruefe ein_stmt     VR_SECOND_NOT_ASSIGN   '  while (i < n) { s := s + peek8(a + i); }'
pruefe sammler_i    VR_ACC_IS_COUNTER      '  while (i < n) { i := i + peek8(a + i); i := i + 1; }'
pruefe sammler_n    VR_ACC_IS_BOUND        '  while (i < n) { n := n + peek8(a + i); i := i + 1; }'
pruefe maske_null   VR_MASK_ZERO           '  while (i < n) { s := s + (peek32(a + i * 4) & 0); i := i + 1; }'
pruefe maske_var    VR_MASK_NOT_LITERAL    '  while (i < n) { s := s + (peek32(a + i * 4) & k); i := i + 1; }'
pruefe basis_n      VR_BASE_IS_BOUND       '  while (i < n) { s := s + peek8(n + i); i := i + 1; }'
pruefe basis_s      VR_BASE_IS_ACC         '  while (i < n) { s := s + peek8(s + i); i := i + 1; }'
pruefe helfer_kein_binop VR_HELPER_INIT_NOT_BINOP '  while (i < n) { var o: int64 := 5; s := s + peek8(a + o); i := i + 1; }'
pruefe helfer_plus  VR_HELPER_INIT_NOT_MUL '  while (i < n) { var o: int64 := i + 1; s := s + peek8(a + o); i := i + 1; }'
pruefe helfer_t     VR_HELPER_INIT_NOT_COUNTER '  while (i < n) { var o: int64 := t * 4; s := s + peek32(a + o); i := i + 1; }'
pruefe helfer_kvar  VR_HELPER_FACTOR_NOT_LITERAL '  while (i < n) { var o: int64 := i * k; s := s + peek32(a + o); i := i + 1; }'
pruefe helfer_drei  VR_HELPER_FACTOR_NOT_1_2_4 '  while (i < n) { var o: int64 := i * 3; s := s + peek32(a + o); i := i + 1; }'
pruefe helfer_breit VR_PEEK_WIDTH_NOT_FACTOR '  while (i < n) { var o: int64 := i * 2; s := s + peek32(a + o); i := i + 1; }'
pruefe summe_aufruf VR_SUM_NOT_BINOP       '  while (i < n) { s := peek8(a + i); i := i + 1; }'
pruefe schritt_konst VR_STEP_NOT_BINOP     '  while (i < n) { s := s + peek8(a + i); i := 5; }'
pruefe basis_i      VR_BASE_NOT_LOCAL_PLUS_I '  while (i < n) { s := s + peek8(i); i := i + 1; }'

# #3895: die uebrigen erreichbaren Gruende
pruefe sammler_global VR_ACC_NOT_LOCAL      '  while (i < n) { gs := gs + peek8(a + i); i := i + 1; }'
pruefe basis_zaehler  VR_BASE_IS_COUNTER    '  while (i < n) { s := s + peek8(i + i); i := i + 1; }'
pruefe zaehler_global VR_COUNTER_NOT_LOCAL  '  while (gi < n) { s := s + peek8(a + gi); gi := gi + 1; }'
pruefe helfer_n       VR_HELPER_NAME_IS_BOUND   '  while (i < n) { var n: int64 := i * 1; s := s + peek8(a + n); i := i + 1; }'
pruefe helfer_i       VR_HELPER_NAME_IS_COUNTER '  while (i < n) { var i: int64 := i * 1; s := s + peek8(a + i); i := i + 1; }'
# VR_COND_NOT_BINOP und VR_DEBUG_MODE stehen OHNE Ortsangabe im Profil (die stdlib liefert
# selbst welche): darum gegen ein Programm ohne die Schleife gezaehlt.
zahl() { # $1 = Grund, $2 = Vorspann, $3 = Rumpf
  printf '%bimport std.io;\nfn main(): int64 { var a: int64 := alloc(64); var n: int64 := 4; var i: int64 := 0; var s: int64 := 0; %s return 0; }\n' "$2" "$3" > "$TMP/z.lyx"
  (cd "$TMP" && "$LYXC" --std-path="$ROOT" --compile-profile --compile-profile-level=detailed z.lyx -o z >z.log 2>&1) || { echo BAUFEHLER; return; }
  grep -o "$1\"" "$TMP/z.lyxc-profile.json" | wc -l
}
ohne="$(zahl VR_COND_NOT_BINOP "" "")"; mit="$(zahl VR_COND_NOT_BINOP "" "var w: bool := false; while (w) { i := i + 1; }")"
[ "$mit" -gt "$ohne" ] 2>/dev/null && ok "bed_name -> VR_COND_NOT_BINOP" || no "bed_name" "ohne=$ohne mit=$mit"
ohne="$(zahl VR_DEBUG_MODE "" "while (i < n) { s := s + peek8(a + i); i := i + 1; }")"
mit="$(zahl VR_DEBUG_MODE '@debug_info(true)\n' "while (i < n) { s := s + peek8(a + i); i := i + 1; }")"
[ "$ohne" = 0 ] && [ "$mit" -gt 0 ] 2>/dev/null && ok "debug_info -> VR_DEBUG_MODE" || no "debug_info" "ohne=$ohne mit=$mit"
# Ohne Probe: VR_BODY_NOT_BLOCK (der Parser verlangt `{`), VR_PEEK_ARGS_NOT_ONE (sema weist
# `peek8(a, i)` ab), VR_HELPER_NAME_EMPTY, VR_MASKED_OPERAND_MISSING, VR_SUM_RIGHT_MISSING
# (Abwehr gegen Baeume, die der Parser nicht erzeugt).

# Gegenfall: wird vektorisiert -> applied, und KEIN VR_-Ablehnungsgrund
mach positiv '  while (i < n) { s := s + peek8(a + i); i := i + 1; }'
G="$(gruende positiv)"
if echo "$G" | grep -qx 'applied VR_APPLIED_SUM' && ! echo "$G" | grep -q '^rejected VR_'; then
  ok "Positivfall meldet applied VR_APPLIED_SUM und keinen VR_-Ablehnungsgrund"
else
  no "Positivfall" "Profil: $(echo "$G" | tr '\n' ';')"
fi

# Quelltext: kein nacktes `return 0;` in cg_vrErkennen, und die Namen sind verschieden.
n_nackt="$(awk '/fn cg_vrErkennen/{f=1} f&&/return 0;/{c++} f&&/return 1;/{exit} END{print c+0}' "$ROOT/src/codegen_x86.lyx")"
if [ "$n_nackt" = 0 ]; then ok "cg_vrErkennen: kein nacktes return 0"; else no "nacktes return 0" "$n_nackt Ausstiege ohne Grund"; fi
dopp="$(awk '/fn cg_vrErkennen/{f=1} f&&/_vrNein/{print} f&&/return 1;/{exit}' "$ROOT/src/codegen_x86.lyx" | grep -o '"VR_[A-Z_0-9]*"c' | sort | uniq -d)"
if [ -z "$dopp" ]; then ok "jeder Grund steht an genau einer Stelle"; else no "doppelter Grund" "$dopp"; fi

echo "=== PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
