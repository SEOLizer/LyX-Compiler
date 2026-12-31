# tests/lib/lyxref.sh — Referenzinterpreter (#3466) bauen.
# Ressourcengrenze: LYXC ist beim Aufrufer schon durch tests/lib/lyxc_guard.sh
# umhuellt; der Seed bekommt hier unten dieselbe Art Deckel.
# lyxref_bauen ZIELDATEI [--target=...]; braucht ROOT und LYXC.
# Als Orakel baut ihn der Seed (lyxref_seed), nicht der gepruefte
# Compiler: dessen Codegen-Fehler steckte sonst auch im Orakel (#3466).
lyxref_bauen() {
  local aus="$1"; shift
  # #4031: der arm64-Bau von lyxref reisst unter Last die 60 s der lyxc_guard;
  # hier mindestens 280 s (unter den 300 s aussen und 900 s je Test).
  local frist="${LYXC_TIMEOUT:-0}"; [ "$frist" -ge 280 ] || frist=280
  (cd "$ROOT" && export LYXC_TIMEOUT="$frist" && ulimit -v 8000000 && timeout 300 "${LYXREF_BAUER:-$LYXC}" --std-path="$ROOT" "$@" src/tools/lyxref.lyx -o "$aus") >"$aus.log" 2>&1 ||
    { echo "FAIL lyxref uebersetzt nicht: $(grep -m3 -i error "$aus.log")"; return 1; }
}
lyxref_seed() { bash "$ROOT/tools/seed_holen.sh" || return 1; LYXREF_BAUER="$ROOT/src/lyxc_bootstrap" lyxref_bauen "$@"; }
