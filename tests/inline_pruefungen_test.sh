#!/usr/bin/env bash
# tests/inline_pruefungen_test.sh — die 26 Pruefungen, die bis 1.2.56C direkt
# im Rezept des Ziels `test` standen.
#
# Sie hatten dort die Form
#
#     ./lyxc <optionen> <quelle> -o /tmp/lyxc_<name>_test
#     @/tmp/lyxc_<name>_test [> /dev/null]
#     @rm -f /tmp/lyxc_<name>_test
#
# und waren damit die einzigen Pruefungen des Ziels, die einen FESTEN Pfad unter
# /tmp belegten: zwei gleichzeitige Laeufe haetten sich die Erzeugnisse
# gegenseitig ueberschrieben. Hier liegen sie unter `mktemp` und koennen damit
# nebenlaeufig laufen wie die uebrigen 641 Tests.
#
# Das Urteil ist unveraendert: rot, sobald das Uebersetzen ODER der Lauf einen
# Rueckgabewert ungleich 0 liefert. Genau so hat Make geurteilt.
#
# Die Liste ist mechanisch aus dem alten Rezept erzeugt, nicht abgeschrieben.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-./lyxc}"
# #1294: jeder lyxc-Aufruf laeuft unter einer Ressourcengrenze (ulimit -v,
# timeout). tests/lyxc_guard_coverage_test.sh prueft, dass kein Testskript das
# vergisst -- und hat dieses hier beim ersten Lauf genau dafuer rot gemeldet.
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/inline-pruefungen-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

P=0; F=0
pruefe() {
  local optionen="$1" quelle="$2" still="$3"
  local name; name="$(basename "$quelle" .lyx)"
  local bin="$TMP/$name"
  if ! $LYXC $optionen "$quelle" -o "$bin" > "$TMP/uebersetzen.log" 2>&1; then
    echo "FAIL $name: uebersetzt nicht"; sed 's/^/     /' "$TMP/uebersetzen.log" | tail -5
    F=$((F+1)); return
  fi
  if [ "$still" = "still" ]; then
    "$bin" > /dev/null 2>&1
  else
    "$bin" > "$TMP/lauf.log" 2>&1
  fi
  local rc=$?
  if [ $rc -ne 0 ]; then
    echo "FAIL $name: Lauf endet mit rc=$rc"
    [ "$still" = "still" ] || sed 's/^/     /' "$TMP/lauf.log" | tail -5
    F=$((F+1)); return
  fi
  echo "PASS $name"
  P=$((P+1))
}

pruefe ""                 "examples/basics/hello.lyx"                    laut
pruefe ""                 "tests/lx25_block_header_test.lyx"             laut
pruefe ""                 "tests/lx26_genesis_test.lyx"                  laut
pruefe ""                 "tests/lx27_tlv_test.lyx"                      laut
pruefe ""                 "tests/lx28_sections_test.lyx"                 laut
pruefe ""                 "tests/lx29_security_test.lyx"                 laut
pruefe ""                 "tests/lx30_lbf_backend_test.lyx"              laut
pruefe ""                 "tests/lx31_lbf_loader_test.lyx"               laut
pruefe ""                 "tests/lx32_lbf_import_test.lyx"               laut
pruefe ""                 "tests/lx33_dep_resolver_test.lyx"             laut
pruefe ""                 "tests/lx35_lbf_dump_test.lyx"                 laut
pruefe ""                 "tests/lbf_run_test.lyx"                       laut
pruefe "--std-path=."     "tests/sys_file_syscalls_test.lyx"             still
pruefe "--std-path=."     "tests/select_poll_test.lyx"                   still
pruefe "--std-path=."     "tests/indirect_call_test.lyx"                 still
pruefe "--std-path=std"   "tests/nested_fn_test.lyx"                     still
pruefe "--std-path=std"   "tests/method_result_dispatch_test.lyx"        still
pruefe "--std-path=std"   "tests/nested_call_stackargs_test.lyx"         still
pruefe "--std-path=std"   "tests/static_method_codegen_test.lyx"         still
pruefe "--std-path=std"   "tests/process_unit_test.lyx"                  still
pruefe "--std-path=std"   "tests/geom_units_test.lyx"                    still
pruefe "--std-path=."     "tests/lx36_lifecycle_test.lyx"                laut
pruefe "--std-path=."     "tests/net_frame_test.lyx"                     laut
pruefe "--std-path=."     "tests/sec_wp26_alloc_test.lyx"                laut
pruefe "--std-path=."     "tests/sec_wp29_ed25519_test.lyx"              laut
pruefe "--std-path=."     "tests/sec_wp30_crlf_test.lyx"                 laut

echo "--- $P PASS, $F FAIL"
[ "$F" -eq 0 ]
