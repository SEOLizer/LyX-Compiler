#!/usr/bin/env bash
# tests/cdc_forbid_3667_test.sh -- #3667: Grammatik und Position von @forbid.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
M='fn main(): int64 { return 0; }'
uebersetze() { printf '%b\n' "$1" > "$TMP/p.lyx"; rm -f "$TMP/p"
  (cd "$TMP" && timeout 60 "$LYXC" p.lyx --std-path="$ROOT" -o p > o.txt 2>&1); }
gut() { if uebersetze "$2"; then ok "$1"; else nok "$1: $(grep -a error "$TMP/o.txt" | head -2)"; fi }
schlecht() { # Name, Quelle, Meldungsteil
  if uebersetze "$2"; then nok "$1: uebersetzt"; return; fi
  if grep -aqF -- "$3" "$TMP/o.txt" && [ ! -e "$TMP/p" ]; then ok "$1"; else nok "$1: $(head -3 "$TMP/o.txt")"; fi }

gut liste          "@forbid([network, fs.write])\n$M"
gut vor_import     "@capabilities([fs.read])\n@forbid([network])\nimport std.io;\n$M"
gut vor_cap        "@forbid([network])\n@capabilities([fs.read])\n$M"
gut nach_unit      "unit p;\n@forbid([network])\n$M"
schlecht vor_unit     "@forbid([network])\nunit p;\n$M" "nach \`unit\`"
schlecht leer         "@forbid([])\n$M" "CDC005"
schlecht ohne_liste   "@forbid(network)\n$M" "Listenform"
schlecht ohne_rund    "@forbid [fs.write]\n$M" "Listenform"
schlecht unbekannt    "@forbid([netz])\n$M" "unbekannte Capability in @forbid"
schlecht argument     "@forbid([fs.read(path: \"/x\")])\n$M" "weder Argumente"
schlecht doppelt      "@forbid([fs.read])\n@forbid([fs.write])\n$M" "doppelt"
schlecht nach_import  "import std.io;\n@forbid([fs.write])\n$M" "nur im Dateikopf"
schlecht nach_con     "con A: int64 := 1;\n@forbid([fs.write])\n$M" "nur im Dateikopf"
schlecht nach_fn      "fn f() {}\n@forbid([fs.write])\n$M" "nur im Dateikopf"
schlecht hinter_pub   "pub @forbid([fs.write]) $M" "hinter pub"
schlecht in_atif      "@if (1 == 1) {\n@forbid([fs.write])\n}\n$M" "nur im Dateikopf"
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
