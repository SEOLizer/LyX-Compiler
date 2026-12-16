#!/bin/bash
# tests/ir_rechte_prozess_3334_3338_test.sh — #3334, #3338: chmod/chown und
# sys_fork/sys_execve/sys_wait4 auf den Linux-IR-Zielen
#
# ir_lower setzte chmod/chown konstant 0 und sys_fork/sys_execve/sys_wait4
# konstant -1, auf jedem IR-Ziel und ohne Syscall. Gemessen unter qemu-aarch64:
# die Datei blieb 644 (x86: 600), das Kind kam nie zustande.
#
# Gemessen wird die WIRKUNG, nicht der Rueckgabewert (der war konstant 0 und
# sah wie Erfolg aus): der Modus der Datei von AUSSEN per stat, eine zweite,
# nie angefasste Datei bleibt bei 644 (beide Seiten), das Kind meldet 5 bzw.
# den Status der Schale (execve), und ein chown auf eine FREMDE Kennung muss
# als normaler Benutzer scheitern -- ein No-op haette 0 geliefert.
# Jede Zeile muss auf arm64 und riscv64 dieselbe sein wie auf x86-64.
# Gegenprobe LyxOS: der Compiler nennt den No-op/-1 jetzt beim Uebersetzen.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/p.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.env;

fn zeile(name: pchar, wert: int64) { Print(name); Print(" "c); PrintIntLn(wert); }
fn jn(b: bool): int64 { if (b) { return 1; } return 0; }

fn main(): int64 {
  var datei: pchar := ArgvGet(GetArgV(), 1);
  // #3334: Modus setzen; der Test liest ihn von AUSSEN (stat), nicht hier
  zeile("chmod_rc"c, chmod(datei, 384));      // 0600
  // chown auf die eigene Kennung geht; auf eine fremde nur als root
  var uid: int64 := sys_getuid();
  var gid: int64 := sys_getgid();
  zeile("chown_eigen"c, chown(datei, uid, gid));
  zeile("chown_fremd_geht"c, jn(chown(datei, uid + 1, gid + 1) == 0));

  // #3338: fork -> Kind 0, Elter PID
  var st: int64 := alloc(8);
  var pid: int64 := sys_fork();
  if (pid == 0) { exit(5); }
  zeile("fork_elter_pid_pos"c, jn(pid > 0));
  poke64(st, 0);
  var w: int64 := sys_wait4(pid, st, 0);
  zeile("wait4_pid_gleich"c, jn(w == pid));
  zeile("kind_status"c, (peek64(st) >> 8) & 255);

  // execve: /bin/sh -c "exit 3"
  var argv: int64 := alloc(32);
  var envp: int64 := alloc(8);
  poke64(argv, "/bin/sh"c as int64); poke64(argv + 8, "-c"c as int64);
  poke64(argv + 16, "exit 3"c as int64); poke64(argv + 24, 0);
  poke64(envp, 0);
  var p2: int64 := sys_fork();
  if (p2 == 0) { sys_execve("/bin/sh"c, argv, envp); exit(99); }
  poke64(st, 0);
  sys_wait4(p2, st, 0);
  zeile("exec_status"c, (peek64(st) >> 8) & 255);
  // execve auf nicht Vorhandenes liefert einen Fehler (negativ) und kehrt zurueck
  zeile("exec_fehlt_neg"c, jn(sys_execve("/nicht/da"c, argv, envp) < 0));
  return 0;
}
LYX

FREMD=0; [ "$(id -u)" = 0 ] && FREMD=1   # als root geht chown auf fremde Kennung
ERW="chmod_rc 0
chown_eigen 0
chown_fremd_geht $FREMD
fork_elter_pid_pos 1
wait4_pid_gleich 1
kind_status 5
exec_status 3
exec_fehlt_neg 1"

pruefe() {   # $1 = Ziel, $2 = Emulator (leer = nativ)
  local Z="$1" EMU="$2" O="" AUS M N
  [ "$Z" != x86_64 ] && O="--target=$Z"
  if ! "$LYXC" --std-path=. $O "$T/p.lyx" -o "$T/p_$Z" > "$T/c.$Z" 2>&1; then
    nok "$Z: uebersetzt nicht" "$(grep -m1 -iE 'error' "$T/c.$Z" | cut -c1-90)"; return
  fi
  grep -q 'hinweis' "$T/c.$Z" && nok "$Z: Hinweis auf No-op/-1 auf einem Linux-Ziel" "$(grep -m1 hinweis "$T/c.$Z")"
  : > "$T/f_$Z"; chmod 644 "$T/f_$Z"; : > "$T/g_$Z"; chmod 644 "$T/g_$Z"
  AUS="$(cd "$T" && ulimit -c 0 -v 8000000; timeout 120 $EMU "./p_$Z" "$T/f_$Z" 2>&1)"
  rm -f "$T"/qemu_*.core
  M="$(stat -c %a "$T/f_$Z")"; N="$(stat -c %a "$T/g_$Z")"
  [ "$M" = 600 ] && ok "$Z: chmod(0600) aendert den Modus (stat: $M)" || nok "$Z: Modus nach chmod" "stat=$M (600)"
  [ "$N" = 644 ] && ok "$Z: nicht angefasste Datei bleibt 644" || nok "$Z: Gegenprobe" "stat=$N (644)"
  if [ "$AUS" = "$ERW" ]; then ok "$Z: chown/fork/wait4/execve wirken wie auf x86"
  else nok "$Z: Ausgabe weicht ab" "$(diff <(echo "$ERW") <(echo "$AUS") | tr '\n' '|' | cut -c1-200)"; fi
}

pruefe x86_64 ""
if [ -n "${QEMU_ARM64:-}" ]; then pruefe arm64 "$QEMU_ARM64"; else echo "SKIP arm64: kein Emulator"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then pruefe riscv64 "$QEMU_RISCV64"; else echo "SKIP riscv64: kein Emulator"; fi

# LyxOS behaelt No-op/-1, sagt es aber laut: Hinweis beim Uebersetzen, je Art einmal.
cat > "$T/l.lyx" <<'LYX'
fn main(): int64 { var a: int64 := chmod("/x"c, 384); var b: int64 := sys_fork(); return a + b; }
LYX
"$LYXC" --std-path=. --target=lyxos "$T/l.lyx" -o "$T/l_lyxos" > "$T/c.lyxos" 2>&1
[ "$(grep -c 'hinweis: chmod/chown' "$T/c.lyxos")" = 1 ] && [ "$(grep -c 'hinweis: sys_fork' "$T/c.lyxos")" = 1 ] \
  && ok "lyxos: No-op und -1 werden beim Uebersetzen genannt" || nok "lyxos: Hinweis fehlt" "$(cat "$T/c.lyxos" | head -3)"

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
