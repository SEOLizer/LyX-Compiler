#!/usr/bin/env bash
# #3057, #3058, #3081 -- Diagnosekanaele und Schalterverhalten von lyxc.
#
# Gemeinsamer Nenner: was der Compiler nach aussen zusagt und was er tut.
# Geprueft wird der KANAL (nicht nur, dass etwas gemeldet wird), die WIRKUNG
# eines Diagnoseschalters (nicht nur, dass er angenommen wird) und die
# Aufrufbarkeit einer Projektdatei von aussen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-./lyxc}"
# Fuer die Faelle, die aus einem anderen Verzeichnis aufrufen muessen (.lpf,
# --compile-unit ohne -o), braucht es den Compiler als ABSOLUTEN Pfad -- sonst
# zeigt ein relatives ./lyxc nach dem cd ins Leere. Der Wert wird VOR dem
# Einbinden der Ressourcengrenze gelesen, weil die LYXC auf einen Wrapper
# umbiegt (#1294); und er nimmt ein gesetztes LYXC mit, sonst maesse die
# Alt/Neu-Gegenprobe an genau diesen Stellen still den neuen Compiler.
case "$LYXC" in
  /*) LYXC_ABS="$LYXC" ;;
  *)  LYXC_ABS="$ROOT/${LYXC#./}" ;;
esac
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

TMP="${TMPDIR:-/tmp}/lyxc_diagnosekanaele_3057.$$"
mkdir -p "$TMP" || exit 1
trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1${2:+ -- $2}"; }

# ── #3057: Diagnosen gehen auf stderr, nicht auf stdout ─────────────────────
# Gemessen wird beides: die Meldung MUSS auf stderr stehen UND darf nicht mehr
# auf stdout stehen. Ein Test, der nur stderr prueft, waere auch von einer
# Fassung erfuellt, die auf beide Kanaele schreibt.
printf 'unit main;\nfn main(): int64 { return NichtDa(); }\n' > "$TMP/sem.lyx"
printf 'unit main;\nfn main(): int64 { return 1;\n'           > "$TMP/par.lyx"
printf 'unit main;\nimport nicht.vorhanden;\nfn main(): int64 { return 0; }\n' > "$TMP/imp.lyx"

kanal() {   # kanal <name> <datei> <muster>
  local name="$1" datei="$2" muster="$3"
  local aus err
  aus="$("$LYXC" --std-path=. "$datei" -o "$TMP/out.bin" 2>"$TMP/err.txt")"
  err="$(cat "$TMP/err.txt")"
  if printf '%s' "$err" | grep -q "$muster"; then
    if printf '%s' "$aus" | grep -q "$muster"; then
      no "$name" "steht auf BEIDEN Kanaelen"
    else
      ok "$name (nur stderr)"
    fi
  else
    no "$name" "nicht auf stderr: $(printf '%s' "$aus" | grep -m1 "$muster")"
  fi
}
kanal "3057_sema_auf_stderr"   "$TMP/sem.lyx" "sema error"
kanal "3057_parse_auf_stderr"  "$TMP/par.lyx" "Parse error"
kanal "3057_import_auf_stderr" "$TMP/imp.lyx" "sema error"

# Gegenseite: das Versionsbanner ist KEINE Diagnose und bleibt auf stdout --
# sonst verschoebe dieser Fix nur die Verwechslung in die andere Richtung.
printf 'unit main;\nfn main(): int64 { return 0; }\n' > "$TMP/gut.lyx"
if "$LYXC" --std-path=. "$TMP/gut.lyx" -o "$TMP/gut.bin" 2>/dev/null | grep -q "Copyright"; then
  ok "3057_banner_bleibt_stdout"
else
  no "3057_banner_bleibt_stdout"
fi

# Gegenseite: eine fehlerfreie Uebersetzung meldet keinen Fehler -- auf
# keinem der beiden Kanaele. Das LCBS-Audit steht weiterhin auf stderr; es ist
# ein Bericht und keine Diagnose, und genau diese Aufteilung beschreibt #3057
# als die richtige. Geprueft wird deshalb auf FEHLERzeilen, nicht auf Stille.
"$LYXC" --std-path=. "$TMP/gut.lyx" -o "$TMP/gut.bin" >/dev/null 2>"$TMP/leer.txt"
if ! grep -qiE "sema error|Parse error|^error:" "$TMP/leer.txt"; then
  ok "3057_kein_fehler_bei_gutem_programm"
else
  no "3057_kein_fehler_bei_gutem_programm" "$(grep -im1 -E "error" "$TMP/leer.txt")"
fi

# ── #3058.1: --compile-unit ohne -o meldet, statt a.out zu schreiben ────────
printf 'unit rechnen;\npub fn Add(a: int64, b: int64): int64 { return a + b; }\n' > "$TMP/rechnen.lyx"
( cd "$TMP" && rm -f a.out
  "$LYXC_ABS" --std-path="$ROOT" --compile-unit rechnen.lyx >stdout.txt 2>stderr.txt )
rc=$?
if [ $rc -ne 0 ] && [ ! -f "$TMP/a.out" ] && grep -q "compile-unit" "$TMP/stderr.txt"; then
  ok "3058_compile_unit_ohne_o_meldet"
else
  no "3058_compile_unit_ohne_o_meldet" "rc=$rc, a.out vorhanden: $([ -f "$TMP/a.out" ] && echo ja || echo nein)"
fi

# Gegenseite: MIT -o arbeitet --compile-unit unveraendert und erzeugt eine
# lesbare .lyu -- gemessen an --unit-info, nicht am blossen Dasein der Datei.
if "$LYXC" --std-path=. --compile-unit "$TMP/rechnen.lyx" -o "$TMP/rechnen.lyu" >/dev/null 2>&1 \
   && [ -s "$TMP/rechnen.lyu" ] \
   && "$LYXC" --unit-info "$TMP/rechnen.lyu" 2>&1 | grep -qi "Add"; then
  ok "3058_compile_unit_mit_o_ok"
else
  no "3058_compile_unit_mit_o_ok"
fi

# ── #3058.2: --dump-ir und --ir-source-map geben wirklich IR aus ────────────
# Die Zaehlung war die Falle: instrLen ist die Satzanzahl, dump() teilte noch
# einmal durch die Satzgroesse. Deshalb wird hier die ANZAHL der Befehlszeilen
# gemessen und nicht, dass der Schalter angenommen wird.
printf 'unit main;\nfn main(): int64 { var a: int64 := 2; return a + 3; }\n' > "$TMP/m.lyx"
n=$("$LYXC" --std-path=. --dump-ir "$TMP/m.lyx" -o "$TMP/m.bin" 2>/dev/null | grep -cE '^[0-9]+: ir')
if [ "$n" -ge 5 ]; then
  ok "3058_dump_ir_zeigt_befehle ($n)"
else
  no "3058_dump_ir_zeigt_befehle" "nur $n Befehlszeilen"
fi
if "$LYXC" --std-path=. --ir-source-map "$TMP/m.lyx" -o "$TMP/m2.bin" 2>/dev/null | grep -qE '^[0-9]+: ir'; then
  ok "3058_ir_source_map_zeigt_befehle"
else
  no "3058_ir_source_map_zeigt_befehle"
fi

# Gegenseite aus #1523: der Diagnoseschalter darf das Erzeugnis nicht
# beschaedigen -- das Programm muss danach LAUFEN und seinen Wert liefern.
"$LYXC" --std-path=. --dump-ir "$TMP/m.lyx" -o "$TMP/m.bin" >/dev/null 2>&1
"$TMP/m.bin"; rc=$?
if [ $rc -eq 5 ]; then
  ok "3058_dump_ir_laesst_programm_heil (rc=5)"
else
  no "3058_dump_ir_laesst_programm_heil" "rc=$rc statt 5"
fi

# ── #3058.3: --help nennt die Schalter, die es gibt ─────────────────────────
# Beide Richtungen: jeder in --help genannte Schalter wird auch angenommen,
# und jeder im Quelltext behandelte Schalter steht in --help.
"$LYXC" --help 2>&1 | grep -oE '^[[:space:]]+--[a-z0-9-]+' | tr -d ' ' | sort -u > "$TMP/help.txt"
grep -oE 'StrCmp\(arg, "--[a-z0-9-]+"c\)|StrStartsWith\(arg, "--[a-z0-9-]+' src/lyxc.lyx \
  | grep -oE '\-\-[a-z0-9-]+' | grep -vE '^--(dump-sema|list)$' | sort -u > "$TMP/real.txt"   # #3340: angenommen, aber abgewiesen und nicht in --help
fehlend="$(comm -13 "$TMP/help.txt" "$TMP/real.txt")"
if [ -z "$fehlend" ]; then
  ok "3058_help_nennt_alle_schalter ($(wc -l < "$TMP/real.txt") Stueck)"
else
  no "3058_help_nennt_alle_schalter" "fehlen: $(printf '%s' "$fehlend" | tr '\n' ' ')"
fi
# Nur die Schalter OHNE Argument lassen sich so pruefen: `--arch` allein ist
# zu Recht ein Fehler, das sagt nichts ueber seine Existenz. Welche ein
# Argument nehmen, steht in der Hilfezeile selbst ('=' oder '<...>' dahinter).
erfunden=""
for f in $(cat "$TMP/help.txt"); do
  case "$f" in --help|--version|--build-info|--config) continue ;; esac
  if "$LYXC" --help 2>&1 | grep -qE "^[[:space:]]+$f(=|[[:space:]]+<)"; then continue; fi
  if "$LYXC" "$f" --std-path=. "$TMP/gut.lyx" -o "$TMP/h.bin" 2>&1 | grep -qi "unbekannter Schalter"; then
    erfunden="$erfunden $f"
  fi
done
if [ -z "$erfunden" ]; then
  ok "3058_help_nennt_nichts_erfundenes"
else
  no "3058_help_nennt_nichts_erfundenes" "abgewiesen:$erfunden"
fi

# ── #3081: .lpf mit relativer ausgabe von aussen aufrufbar ──────────────────
mkdir -p "$TMP/p/build" "$TMP/woanders" "$TMP/p/unten"
printf 'unit main;\nfn main(): int64 { return 0; }\n' > "$TMP/p/einfach.lyx"
printf '[projekt]\nquelle = "einfach.lyx"\nausgabe = "build/r_out"\n' > "$TMP/p/t.lpf"

( cd "$TMP/p" && "$LYXC_ABS" t.lpf >/dev/null 2>&1 )
if [ $? -eq 0 ] && [ -f "$TMP/p/build/r_out" ]; then
  ok "3081_lpf_von_innen"
else
  no "3081_lpf_von_innen"
fi

rm -f "$TMP/p/build/r_out"
( cd "$TMP/woanders" && "$LYXC_ABS" ../p/t.lpf >/dev/null 2>"$TMP/aussen.txt" )
rc=$?
if [ $rc -eq 0 ] && [ -f "$TMP/p/build/r_out" ]; then
  ok "3081_lpf_von_aussen"
else
  no "3081_lpf_von_aussen" "rc=$rc: $(head -1 "$TMP/aussen.txt")"
fi

rm -f "$TMP/p/build/r_out"
( cd "$TMP/p/unten" && "$LYXC_ABS" ../t.lpf >/dev/null 2>"$TMP/unten.txt" )
rc=$?
if [ $rc -eq 0 ] && [ -f "$TMP/p/build/r_out" ]; then
  ok "3081_lpf_aus_unterverzeichnis"
else
  no "3081_lpf_aus_unterverzeichnis" "rc=$rc: $(head -1 "$TMP/unten.txt")"
fi

# Gegenseite 1: die Sperre bleibt, wo sie gemeint war -- `-o ../x` am Aufruf.
if "$LYXC" --std-path=. "$TMP/gut.lyx" -o "../ausbruch" 2>&1 | grep -q "ungueltiger Ausgabepfad"; then
  ok "3081_o_mit_elternteil_bleibt_gesperrt"
else
  no "3081_o_mit_elternteil_bleibt_gesperrt"
fi

# Gegenseite 2: und sie ist ueber eine Projektdatei NICHT zu umgehen.
printf '[projekt]\nquelle = "einfach.lyx"\nausgabe = "../../ausbruch"\n' > "$TMP/p/boese.lpf"
( cd "$TMP/p" && "$LYXC_ABS" boese.lpf >/dev/null 2>"$TMP/boese.txt" )
rc=$?
if [ $rc -ne 0 ] && grep -q "ausgabe" "$TMP/boese.txt"; then
  ok "3081_lpf_mit_elternteil_abgewiesen"
else
  no "3081_lpf_mit_elternteil_abgewiesen" "rc=$rc: $(head -1 "$TMP/boese.txt")"
fi

# Gegenseite 3: ein Name wie `a..b` ist KEIN Elternverweis und bleibt erlaubt.
if "$LYXC" --std-path=. "$TMP/gut.lyx" -o "$TMP/a..b" >/dev/null 2>&1 && [ -f "$TMP/a..b" ]; then
  ok "3081_punkte_im_namen_erlaubt"
else
  no "3081_punkte_im_namen_erlaubt"
fi

echo ""
echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
