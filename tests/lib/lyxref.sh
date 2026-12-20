# tests/lib/lyxref.sh — Referenzinterpreter (#3466) bauen.
# Ressourcengrenze: LYXC ist beim Aufrufer schon durch tests/lib/lyxc_guard.sh
# umhuellt; der Seed bekommt hier unten dieselbe Art Deckel.
# lyxref_bauen ZIELDATEI [--target=...]; braucht ROOT und LYXC.
# Als Orakel baut ihn der eingecheckte Seed (lyxref_seed), nicht der gepruefte
# Compiler: dessen Codegen-Fehler steckte sonst auch im Orakel (#3466).
lyxref_bauen() {
  local aus="$1"; shift
  (cd "$ROOT" && ulimit -v 8000000 && timeout 300 "${LYXREF_BAUER:-$LYXC}" --std-path="$ROOT" "$@" src/tools/lyxref.lyx -o "$aus") >"$aus.log" 2>&1 ||
    { echo "FAIL lyxref uebersetzt nicht: $(grep -m3 -i error "$aus.log")"; return 1; }
}
lyxref_seed() { LYXREF_BAUER="$ROOT/src/lyxc_bootstrap" lyxref_bauen "$@"; }
