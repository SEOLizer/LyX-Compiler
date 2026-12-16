#!/usr/bin/env bash
# tests/icmp_recht_3370_test.sh — #3370 (ICMP): ICMP_ERR_RECHT und ping_group_range.
# Ohne Recht laesst sich der Zweig nicht herstellen (hier ist der Bereich offen):
# strace erzwingt EACCES bzw. EPERM beim socket()-Aufruf des echten Prozesses.
# Beide Seiten: ohne Fehlerinjektion kommt eine RTT >= 0, mit -3.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT; PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
"$LYXC" --std-path="$ROOT" "$ROOT/tests/net/icmp_recht_3370.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1 || { no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
run() { ( ulimit -v 4000000; timeout 30 "$@" 2>&1 ); }
O="$(run "$TMP/p")"
case "$O" in *"r_in=1"*"r_unter=0"*"r_ueber=0"*"r_rand=1"*"r_standard=0"*) ok "ICMPRangeHat: innen/Rand ja, unter/ueber/leerer Standard nein";; *) no "ICMPRangeHat" "$O";; esac
if ! command -v strace >/dev/null 2>&1; then echo "SKIP strace fehlt (RECHT-Zweig nicht messbar)"; echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]; exit; fi
P="$(echo "$O" | sed -n 's/^ping=//p')"
if [ "$P" -ge 0 ] 2>/dev/null; then
  ok "ohne Eingriff: Ping-Socket erlaubt, RTT $P us"
  echo "$O" | grep -qx "erlaubt=1" && ok "ICMPPingErlaubt = 1 deckt sich mit dem gelungenen Ping" || no "erlaubt" "$O"
else
  echo "$O" | grep -qx "erlaubt=0" && ok "ICMPPingErlaubt = 0 deckt sich mit dem Fehlschlag ($P)" || no "erlaubt vs ping" "$O"
fi
for e in EACCES EPERM; do
  X="$(run strace -f -qq -o "$TMP/st" -e trace=socket -e inject=socket:error=$e "$TMP/p")"
  echo "$X" | grep -qx "ping=-3" && ok "$e beim socket(): ICMPPing liefert ICMP_ERR_RECHT (-3)" || no "$e" "$X"
done
X="$(run strace -f -qq -o "$TMP/st" -e trace=socket -e inject=socket:error=EMFILE "$TMP/p")"
echo "$X" | grep -qx "ping=-1" && ok "EMFILE: ICMP_ERR_SOCKET (-1), nicht RECHT" || no "EMFILE" "$X"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
