#!/usr/bin/env bash
# tests/cdc_laufzeit_3678_test.sh -- #3678: Installationsfehler brechen strict vor main ab; nicht Durchsetzbares abgewiesen
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
S=--capability-profile=strict
bau() { local n="$1"; printf '%b\n' "$2" > "$TMP/$n.lyx"; shift 2; rm -f "$TMP/$n"
  (cd "$TMP" && ulimit -v 8000000 && timeout 120 "$LYXC" "$n.lyx" -I . --std-path="$ROOT" "$@" -o "$n" > "$n.o" 2>&1); }
abgewiesen() { local n="$1" text="$2"; shift 2
  if bau "$n" "$@"; then nok "$n: uebersetzt"; elif grep -aqF -- "$text" "$TMP/$n.o"; then ok "$n"; else nok "$n: $(grep -a 'error\|CDC' "$TMP/$n.o" | head -3)"; fi; }
M='fn main(): int64 { return 0; }'

abgewiesen exec "process.exec ist in strict nicht zulaessig" '@capabilities([process.exec])\n'"$M" $S
abgewiesen host "Hilfsprozess" '@capabilities([network.tcp.connect(host: "127.0.0.1")])\n'"$M" $S
abgewiesen port "Hilfsprozess" '@capabilities([network.tcp.bind(port: 8080)])\n'"$M" $S
if bau exec_legacy '@capabilities([process.exec])\n'"$M"; then ok "legacy nimmt process.exec"; else nok "legacy process.exec"; fi

L='@capabilities([fs.read(path: "/etc")])\nimport std.io;\nfn main(): int64 { PrintStrLn("lief"c); return 0; }'
bau streng "$L" $S || nok "bau streng: $(tail -3 "$TMP/streng.o")"
bau alt    "$L"    || nok "bau legacy"
bau fehlt  '@capabilities([fs.read(path: "/gibt/es/nicht")])\nimport std.io;\nfn main(): int64 { PrintStrLn("lief"c); return 0; }' $S || nok "bau fehlt"
for z in "deklariert:    fs.read" "durchgesetzt:  system.exit fs.read" "benoetigt:"; do
  if grep -aqF -- "$z" "$TMP/streng.o"; then ok "Bericht: $z"; else nok "Bericht fehlt: $z"; fi
done
(cd "$TMP" && timeout 30 ./streng > out.txt 2>&1); if grep -q lief "$TMP/out.txt"; then ok "strict laeuft ohne Stoerung"; else nok "strict: $(cat "$TMP/out.txt")"; fi
(cd "$TMP" && timeout 30 ./fehlt > out.txt 2> err.txt); rc=$?
if [ "$rc" = 126 ] && ! grep -q lief "$TMP/out.txt"; then ok "fehlender path: bricht strict ab"; else nok "fehlender path: rc $rc $(cat "$TMP/err.txt")"; fi

if command -v strace >/dev/null 2>&1; then
  # lauf <programm> <syscall> <when> -> rc, Ausgabe in out.txt
  lauf() { (cd "$TMP" && timeout 60 strace -f -o st.txt -e trace="$2" -e inject="$2:error=EINVAL:when=$3" "./$1" > out.txt 2> err.txt); }
  # prctl: 1 = NO_NEW_PRIVS vor Landlock, 2 = vor seccomp, 3 = PR_SET_SECCOMP
  for f in prctl:1 prctl:2 prctl:3 landlock_add_rule:1 landlock_restrict_self:1; do
    lauf streng "${f%:*}" "${f#*:}"; rc=$?
    if [ "$rc" = 126 ] && grep -q 'Abbruch' "$TMP/err.txt" && ! grep -q lief "$TMP/out.txt"; then ok "Abbruch bei $f"; else nok "$f: rc $rc $(cat "$TMP/err.txt" "$TMP/out.txt")"; fi
  done
  lauf alt prctl 3; rc=$?
  if [ "$rc" = 0 ] && grep -q lief "$TMP/out.txt"; then ok "legacy laeuft bei seccomp-Ausfall"; else nok "legacy: rc $rc"; fi
  # Proxy: der schon geforkte Hilfsprozess haelt den Abbruch nicht auf (strace -f wartet auf ihn)
  bau netz '@capabilities([network.tcp.connect])\nimport std.io;\nfn main(): int64 { PrintStrLn("lief"c); return 0; }' $S || nok "bau netz"
  lauf netz prctl 3; rc=$?
  if [ "$rc" = 126 ] && ! grep -q lief "$TMP/out.txt"; then ok "Abbruch mit Proxy"; else nok "Proxy: rc $rc $(cat "$TMP/err.txt")"; fi
else
  echo "HINWEIS: strace fehlt, Ausfallfaelle nicht geprueft"
fi

# Verbotener Syscall -> SIGSYS, auch in einem Thread (erbt den Filter).
# audit installiert den Filter aus A und meldet nur; strict baut das nicht.
T='@capabilities([process.fork, memory.mmap])\nimport std.io;\nimport std.thread;\nfn w(a: int64): int64 { var fd: int64 := open("/etc/hostname"c, 0, 0); PrintStrLn("offen"c); return fd; }\nfn main(): int64 { var t: Thread := ThreadCreate(w, 0); ThreadJoin(t); PrintStrLn("ende"c); return 0; }'
if bau faden "$T" --capability-profile=audit; then
  (cd "$TMP" && timeout 30 ./faden > out.txt 2>&1); rc=$?
  if [ "$rc" = 159 ] && ! grep -q offen "$TMP/out.txt"; then ok "Thread erbt Filter (SIGSYS)"; else nok "Thread: rc $rc $(cat "$TMP/out.txt")"; fi
else nok "bau faden: $(grep -a error "$TMP/faden.o" | head -3)"; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
