#!/usr/bin/env bash
# PQC gegen die NIST-ACVP-Vektoren (#3021, #3022, #3023) und die vollen
# SLH-DSA-Parametersaetze (#3026). Eigenes Skript statt Suite-Eintrag, weil
# SLH-DSA-256s laenger rechnet als der 30-Sekunden-Deckel von run_lyx_suite.sh.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
fail=0
for t in pqc_kat_mlkem_test pqc_kat_mldsa_test pqc_kat_slhdsa_test pqc_slhdsa_voll_test; do
  if ! timeout 120 "$LYXC" --std-path="$PWD" "tests/$t.lyx" -o "$TMP/$t" >"$TMP/$t.build" 2>&1; then
    echo "FAIL $t uebersetzt nicht"; tail -5 "$TMP/$t.build"; fail=1; continue
  fi
  timeout 600 "$TMP/$t" >"$TMP/$t.out" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ] && grep -q '^ALL PASS' "$TMP/$t.out" && ! grep -q '^FAIL' "$TMP/$t.out"; then
    echo "PASS $t"
  else
    echo "FAIL $t (rc=$rc)"; grep -m10 'FAIL' "$TMP/$t.out"; fail=1
  fi
done
# #3027: der angreifbare Eigenbau ist ueber die Fassade nicht erreichbar.
printf 'unit p;\nimport std.crypto.pqc.pqc;\nfn main(): int64 { return DADQ_PK_LEN; }\n' > "$TMP/p.lyx"
if timeout 120 "$LYXC" --std-path="$PWD" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/p.build" 2>&1; then
  echo "FAIL DADQ ist ueber std.crypto.pqc.pqc sichtbar"; fail=1
elif grep -q 'DADQ_PK_LEN' "$TMP/p.build"; then
  echo "PASS DADQ ist ueber std.crypto.pqc.pqc nicht erreichbar"
else
  echo "FAIL Sonde scheiterte aus anderem Grund"; tail -3 "$TMP/p.build"; fail=1
fi
exit $fail
