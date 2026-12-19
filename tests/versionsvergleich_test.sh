#!/usr/bin/env bash
# tests/versionsvergleich_test.sh — tools/versionsvergleich.sh (#3500), kurzer
# Lauf mit Gegenprobe: eine absichtlich geaenderte Semantik (Huelle um lyxc, die
# "+ 1" als "+ 2" uebersetzt) MUSS als Abweichung gemeldet werden, mit Eintrag
# in der Liste als gewollt. Langer Lauf: make test-versionsvergleich.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Vorstand = HEAD: in der CI gibt es oft keinen Verzweigungspunkt.
export VORSTAND=HEAD VV_ZIELE=x86 VV_STUFEN=-O0
FAIL=0

printf 'fn main(): int64 { var x: int64 := 40; PrintLn(x + 1); return 0; }\n' > "$TMP/p.lyx"
printf '#!/usr/bin/env bash\nfor a; do case "$a" in *.lyx) sed -i "s/x + 1/x + 2/" "$a" ;; esac; done\nexec "%s" "$@"\n' "$LYXC" > "$TMP/neu"
chmod +x "$TMP/neu"

erwarte() { # NAME RC MUSTER BEFEHL...
  local name="$1" soll="$2" muster="$3" out rc; shift 3
  out="$("$@" 2>&1)"; rc=$?
  if [ $rc = "$soll" ] && grep -q -- "$muster" <<<"$out"; then echo "PASS $name"
  else echo "FAIL $name (rc=$rc)"; echo "$out"; FAIL=1; fi
}

erwarte "unveraendert" 0 "gleich: 1" env LYXC="$LYXC" bash "$ROOT/tools/versionsvergleich.sh" "$TMP/p.lyx"
erwarte "geaenderte Semantik" 1 "ABWEICHUNG .*x86-O0=rc0->rc0+stdout" env LYXC="$TMP/neu" bash "$ROOT/tools/versionsvergleich.sh" "$TMP/p.lyx"
printf 'fn main(): int64 { var x: int64 := 40; PrintLn(x + 1); return 0; }\n' > "$TMP/p.lyx"
printf '%s\t#3500 Gegenprobe\n' "$TMP/p.lyx" > "$TMP/gewollt"
erwarte "gewollte Aenderung" 0 "GEWOLLT" env LYXC="$TMP/neu" VV_GEWOLLT="$TMP/gewollt" bash "$ROOT/tools/versionsvergleich.sh" "$TMP/p.lyx"
exit $FAIL
