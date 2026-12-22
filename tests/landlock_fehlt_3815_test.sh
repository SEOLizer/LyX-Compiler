#!/usr/bin/env bash
# tests/landlock_fehlt_3815_test.sh -- #3815: fehlt Landlock, entfiel die
# Pfadbeschraenkung ohne Meldung. Gemessen wird die WIRKUNG am Lauf:
#   * mit Landlock: der Pfad gilt (Zugriff ausserhalb verweigert, innerhalb offen)
#   * ohne (strace-Injektion ENOSYS/EOPNOTSUPP, restrict_self-Fehler): ein
#     Programm MIT path: bricht mit rc 126 und Meldung ab und oeffnet NICHTS
#   * Gegenseite: ein Programm OHNE path: laeuft unveraendert weiter
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
command -v strace >/dev/null || { echo "FAIL strace fehlt -- NICHT gemessen"; exit 1; }
mk() { # name, capability-Liste
  cat > "$TMP/$1.lyx" <<LYX
@capabilities([$2, system.exit])
fn main(): int64 {
  var fd: int64 := sys_open("/etc/hostname"c, 0, 0);
  if fd >= 0 { PrintStr("OFFEN\n"c); return 0; }
  PrintStr("VERWEIGERT\n"c);
  return 3;
}
LYX
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht"; cat "$TMP/$1.log"; }
}
mk aus 'fs.read(path: "/usr/include")'
mk drin 'fs.read(path: "/etc")'
mk ohne 'fs.read'
run() { # Injektion... -- Programm ; setzt OUT, RC
  local inj="$1" p="$2"
  if [ -z "$inj" ]; then OUT=$("$p" 2>&1); RC=$?
  else strace -f -o /dev/null -e "inject=$inj" "$p" >"$TMP/o" 2>&1; RC=$?; OUT=$(cat "$TMP/o"); fi
}
run "" "$TMP/aus";  { [ $RC = 3 ] && echo "$OUT" | grep -q VERWEIGERT; } && ok "mit Landlock: Pfad ausserhalb verweigert" || nok "mit Landlock: ausserhalb ($RC $OUT)"
run "" "$TMP/drin"; { [ $RC = 0 ] && echo "$OUT" | grep -q OFFEN; } && ok "mit Landlock: Pfad innerhalb offen" || nok "mit Landlock: innerhalb ($RC $OUT)"
for inj in landlock_create_ruleset:error=ENOSYS landlock_create_ruleset:error=EOPNOTSUPP landlock_restrict_self:error=EPERM; do
  run "$inj" "$TMP/aus"
  if [ $RC = 126 ] && echo "$OUT" | grep -q "Landlock nicht verfuegbar" && ! echo "$OUT" | grep -q OFFEN; then ok "path: ohne Landlock bricht ab ($inj)"; else nok "path: ohne Landlock ($inj): rc=$RC $OUT"; fi
done
run "landlock_create_ruleset:error=ENOSYS" "$TMP/ohne"
{ [ $RC = 0 ] && echo "$OUT" | grep -q OFFEN; } && ok "ohne path: laeuft ohne Landlock unveraendert weiter" || nok "ohne path ($RC $OUT)"
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
