#!/usr/bin/env bash
# tests/edp_mutation_3757_test.sh -- #3757: entfernte Pruefungen und geaenderte
# Metadaten muessen rot werden. Baut Mutanten von lyxc (Selbstbau: seriell).
# Ein Mutant zaehlt nur, wenn die Ersetzung genau einmal griff, er baut und
# die Pruefung aus dem erwarteten GRUND rot wird.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Mutationen nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# ersetze <datei> <alt> <neu>: genau ein Treffer
ersetze() {
  python3 -I -c 'import sys
p,a,n=sys.argv[1:4]; t=open(p).read()
if t.count(a)!=1: sys.exit("%d Treffer fuer %r" % (t.count(a), a))
open(p,"w").write(t.replace(a,n))' "$1" "$2" "$3"
}

# ── 1. Pruefungen der Freigabe entfernen ──────────────────────────────────
G="$ROOT/tools/evidence_check.py"
T="$ROOT/tests/edp_freigabe_3756_test.sh"
if LYXC="$LYXC" timeout 600 bash "$T" > "$TMP/basis.log" 2>&1; then ok; else no "Freigabetest ohne Mutation gruen" "$(tail -3 "$TMP/basis.log")"; fi
gate() { # name alt neu fall (der rot werden muss)
  cp "$G" "$TMP/m.py"
  ersetze "$TMP/m.py" "$2" "$3" || { no "Mutation $1" "Ersetzung griff nicht"; return; }
  if LYXC="$LYXC" LYXC_PRUEFER="$TMP/m.py" timeout 600 bash "$T" > "$TMP/m.log" 2>&1; then no "Mutation $1" "nicht erkannt"
  elif grep -qF "FAIL $4:" "$TMP/m.log"; then ok; else no "Mutation $1" "rot ohne Grund: $(tail -3 "$TMP/m.log")"; fi
}
gate "Neubauvergleich"      'if sha(erzeugnis) != neu_sha or b != neu:' 'if False:' "Grenze geaendert"
gate "Standpruefung"        'if alt:' 'if False:' "fremde Compiler-Version"
gate "synthetisch"          'if "synthetic" in b:' 'if False:' "synthetisch"
gate "Zielprofil"           'if b["target_profile"].get("name") != r["target_profile"]:' 'if False:' "Zielprofil"
gate "verlangte Kennung"    'for v in r["required"] if v not in ids]' 'for v in [] if v]' "verlangte Verpflichtung fehlt"
gate "Status"               'if p["status"] != "PASS":
            maengel' 'if False:
            maengel' "UNPROVEN sperrt"
gate "Nachweisart"          'elif p["evidence_kind"] not in HART:' 'elif False:' "ESTIMATED sperrt"
gate "Annahmen"             'for x in p["assumptions"] if x not in akzeptiert]' 'for x in [] if x]' "Annahme nicht akzeptiert"
gate "Ablauf"               'if ende < datetime.date.today():' 'if False:' "abgelaufene Ausnahme"
gate "FAIL nicht ausnehmbar" 'and p["status"] in ("PASS", "UNPROVEN", "UNSUPPORTED"):' ':' "FAIL nicht ausnehmbar"
gate "Platzhalter"          'if "*" in a["id"] or "?" in a["id"]:' 'if False:' "Ausnahme mit Platzhalter"

# ── 2. Pruefungen im Compiler entfernen: die Aufzaehlung wird rot ─────────
if command -v strace >/dev/null && strace -o /dev/null true 2>/dev/null; then
  mkdir -p "$TMP/baum" && cp -r "$ROOT/src" "$ROOT/std" "$TMP/baum/"
  mutant() { # name datei alt neu
    cp "$ROOT/$2" "$TMP/baum/$2"
    ersetze "$TMP/baum/$2" "$3" "$4" || { no "Mutant $1" "Ersetzung griff nicht"; return; }
    rm -f "$TMP/mut"
    local brc=0
    (cd "$TMP/baum" && ulimit -v 8000000 && timeout 600 "$LYXC" src/lyxc.lyx -o "$TMP/mut" > "$TMP/m.log" 2>&1) || brc=$?
    if [ "$brc" -ne 0 ] || [ ! -x "$TMP/mut" ]; then
      no "Mutant $1" "baut nicht (rc=$brc): $(grep -v '^warning' "$TMP/m.log" | grep -m2 -i -A2 'error'; tail -3 "$TMP/m.log")"
    else
      rm -rf "$TMP/auf"; mkdir "$TMP/auf"
      if timeout 900 python3 -I "$ROOT/tests/lib/edp_aufzaehlung.py" "$TMP/mut" "$ROOT" "$TMP/auf" > "$TMP/m.log" 2>&1; then no "Mutant $1" "nicht erkannt"
      elif grep -q "UNBERECHTIGTES PASS $5" "$TMP/m.log"; then ok; else no "Mutant $1" "rot ohne Grund: $(tail -3 "$TMP/m.log")"; fi
    fi
    cp "$ROOT/$2" "$TMP/baum/$2"
  }
  F=src/frontend/pc_pruefen.lyx
  mutant "no_heap ohne Pruefung" $F 'if (StrLen(pfad) > 0) {
        PfErgebnis(i, PF_FAIL' 'if (false) {
        PfErgebnis(i, PF_FAIL' no_heap
  mutant "no_network ohne Pruefung" $F '} else if (StrEquals(art, "no_network"c)) {' '} else if (StrEquals(art, "no_network"c)) { PfErgebnis(i, PF_PASS, PF_STATIC_BOUND, "x"c); } else if (false) {' no_network
  mutant "wcet ohne Nachweis" src/lyxc.lyx 'astRoot, wcCuFlag) != 0 {' 'astRoot, wcCuFlag) != 0 && false {' wcet
else
  echo "HINWEIS: strace fehlt, Compiler-Mutanten nicht gelaufen"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
