#!/usr/bin/env bash
# tests/ifc_senken_register_4131_test.sh -- #4131: jede std-Funktion, die
# schreibt oder sendet, steht in tests/ifc_senken_std.txt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
ist() { ( cd "$1" && awk -f "$ROOT/tools/ifc_senken_std.awk" $(find std -name '*.lyx' | LC_ALL=C sort) | LC_ALL=C sort ); }
grep -v '^#' "$ROOT/tests/ifc_senken_std.txt" > "$TMP/soll"
ist "$ROOT" > "$TMP/ist"
neu="$(LC_ALL=C comm -13 "$TMP/soll" "$TMP/ist")"
weg="$(LC_ALL=C comm -23 "$TMP/soll" "$TMP/ist")"
if [ -z "$neu" ]; then ok keine_ungefuehrte; else nok keine_ungefuehrte "$neu"; fi
if [ -z "$weg" ]; then ok keine_verwaiste; else nok keine_verwaiste "$weg"; fi
# Die Konsolennamen der Ableitung sind die der Effekttabelle (ohne panic).
fehlt=""
for n in $(sed -n '/fn EffektSenke(/,/sys_open/s/.*_efIn(" \(.*\) "c, nm, nl).*/\1/p' "$ROOT/src/security/effekte.lyx" | head -1); do
  [ "$n" = panic ] || grep -qE "[\" ]$n " "$ROOT/tools/ifc_senken_std.awk" || fehlt="$fehlt $n"
done
if [ -z "$fehlt" ]; then ok konsolennamen; else nok konsolennamen "$fehlt"; fi
# Gegenprobe: eine neue sendende Funktion (direkt und ueber einen Aufruf) wird gemeldet.
cp -r "$ROOT/std" "$TMP/std"
printf '\nfn zz_roh(s: pchar) { sys_write(1, s as int64, 1); }\npub fn ZzNeuSenden(s: pchar) { zz_roh(s); }\n' >> "$TMP/std/base64.lyx"
if ist "$TMP" | LC_ALL=C comm -13 "$TMP/soll" - | grep -qx 'std.base64 ZzNeuSenden'; then ok neue_funktion_gemeldet
else nok neue_funktion_gemeldet "Waechter blind"; fi
# Gemessene Luecken im Register: Rechnername als SNI, ALSA-Geraetename als Ziel.
mkdir -p "$TMP/s"   # nicht in $TMP: dort liegt die std-Kopie, CWD schlaegt --std-path
register() {   # $1 Funktion, $2 Unit, $3 Zeile 5, $4 Zeile 6
  printf '%s\n' '@confidential' 'type G = pchar;' "import $2;" 'fn main(): int64 {' "$3" "$4" '  return 0;' '}' > "$TMP/s/n.lyx"
  (cd "$TMP/s" && ulimit -v 8000000 && timeout 600 "$LYXC" n.lyx --std-path="$ROOT" --flow=explicit -o n > n.log 2>&1)
  if grep -q '^LYX-FLOW-001 n.lyx:6:' "$TMP/s/n.log"; then ok "register_$1"; else nok "register_$1" "$(grep -m3 'LYX\|error' "$TMP/s/n.log")"; fi
}
for f in IMAPConnectTLS:imap IMAPConnectSTARTTLS:imap SMTPConnectTLS:smtp SMTPConnectSTARTTLS:smtp; do
  register "${f%:*}" "std.net.${f#*:}" '  var g: G := "g"c; var ctx: TLSContext;' "  ${f%:*}(0, 0, ctx, g);"
done
register ALSAAudioOpenDevice std.audio.alsa '  var g: G := "g"c;' '  ALSAAudioOpenDevice(g);'
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
