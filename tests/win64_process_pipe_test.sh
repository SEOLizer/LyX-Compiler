#!/usr/bin/env bash
# tests/win64_process_pipe_test.sh — #2606: std.process und std.pipe fuer win64.
#
# Vorher brach `import std.process;` bzw. `import std.pipe;` mit --target=win64
# ab: fork/execve/wait4/kill/pipe/dup waren rohe Linux-Syscalls im PE. Jetzt geht
# der Win32-Weg (CreateProcessA, WaitForSingleObject, CreatePipe, DuplicateHandle),
# und was Windows nicht kennt, liefert -38 (ENOSYS).
#
# Geprueft wird auf ZWEI Wegen:
#   1. BYTES: der Bau gelingt OHNE --win64-syscalls=warnen, und das PE enthaelt
#      kein `0F 05` -- auch nicht in einem Programm, das jede oeffentliche
#      Funktion beider Units referenziert (Gegenprobe).
#   2. WERTE unter WINE: Exit-Codes, Pipe-Rundlauf, Bytes, Handles. wine laeuft
#      auf dem Linux-Kern und fuehrt einen rohen Syscall trotzdem aus -- deshalb
#      steht der Nachweis "kein roher Syscall" in Fall 1, nicht hier.
#
# STD=<Wurzel mit std/> ueberschreibt den Standardbaum (fuer die Rotmessung mit
# den Originalfassungen aus `git show HEAD:std/...`).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
STD="${STD:-$ROOT}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
erwartet() {   # Name, Ist, Soll
  if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "erhalten '$2', erwartet '$3'"; fi
}

if ! command -v wine >/dev/null 2>&1; then
  echo "SKIP wine nicht vorhanden"; echo "0 PASS, 0 FAIL"; exit 0
fi

# Bau OHNE --win64-syscalls=warnen (der Standard weist rohe Syscalls ab).
baue() {   # Name -> $TMP/<name>.exe; die Quelle liegt in $TMP, damit der Resolver
           # das Verzeichnis des Aufrufs nicht vor --std-path setzt
  ( ulimit -v 6000000; cd "$TMP" && timeout 240 "$LYXC" "$TMP/$1.lyx" --std-path="$STD" --target=win64 --format=pe -o "$TMP/$1.exe" ) >"$TMP/$1.log" 2>&1
}
nullpaare() {  # PE -> Anzahl Bytepaare 0F 05
  python3 -c '
import sys
d = open(sys.argv[1], "rb").read()
print(sum(1 for i in range(len(d) - 1) if d[i] == 0x0F and d[i + 1] == 0x05))' "$1"
}
lauf_win() {   # Name -> stdout in $TMP/<name>.out
  ( cd "$TMP" && WINEDEBUG=-all timeout 120 wine "$1.exe" >"$1.out" 2>"$1.err" ); WRC=$?
}

# ---- Fall 1: BYTES -------------------------------------------------------
cat > "$TMP/u_process.lyx" <<'LYX'
import std.process;
fn main(): int64 { return 0; }
LYX
cat > "$TMP/u_pipe.lyx" <<'LYX'
import std.pipe;
fn main(): int64 { return 0; }
LYX
# Gegenprobe: JEDE oeffentliche Funktion beider Units wird referenziert. Die
# Funktion steht im Erzeugnis, auch wenn main sie nicht ruft.
cat > "$TMP/gegen.lyx" <<'LYX'
import std.process;
import std.pipe;
fn alle(): int64 {
    var a: int64 := 0;
    var ins: int64 := alloc(8);
    var outs: int64 := alloc(8);
    var fd: int64 := alloc(8);
    var fd2: int64 := alloc(8);
    a := a + spawn("cmd.exe /C exit 0"c);
    a := a + run("cmd.exe /C exit 0"c);
    a := a + shell("exit 0");
    a := a + SpawnWithPipes("cmd.exe"c, ins, outs);
    a := a + wait_for(1) + try_wait(1) + proc_kill(1, 15) + terminate(1) + terminate_force(1);
    if (is_running(1)) { a := a + 1; }
    a := a + self_pid() + fork() + execve("x"c, 0, 0) + execvp("x"c, 0);
    a := a + waitpid(1, 0, 0) + kill(1, 15);
    a := a + PipeCreate(fd, fd2) + Pipe2(fd, fd2, 0) + FdDup(1) + FdDup2(1, 2) + FdDup3(1, 2, 0);
    return a;
}
fn main(): int64 { return 0; }
LYX
for n in u_process u_pipe gegen; do
  if baue "$n"; then
    erwartet "$n: Bau ohne --win64-syscalls=warnen" "ok" "ok"
    erwartet "$n: 0F 05 im PE" "$(nullpaare "$TMP/$n.exe")" "0"
  else
    no "$n: Bau ohne --win64-syscalls=warnen" "$(grep -m1 -i 'error' "$TMP/$n.log")"
  fi
done

# ---- Fall 2: WERTE unter WINE --------------------------------------------
if baue w1; then :; fi
cat > "$TMP/w1.lyx" <<'LYX'
import std.process;
fn main(): int64 {
    PrintLn(run("cmd.exe /C exit 3"));
    PrintLn(run("cmd.exe /C exit 0"));
    PrintLn(shell("exit 7"));
    var p: int64 := spawn("cmd.exe /C exit 5");
    PrintLn(p > 0);
    PrintLn(wait_for(p));
    PrintLn(self_pid() > 0);
    PrintLn(fork());
    PrintLn(FdDup2(1, 2));
    PrintLn(FdDup3(1, 2, 0));
    PrintLn(waitpid(1, 0, 0));
    PrintLn(execve("x"c, 0, 0));
    PrintLn(is_running(p));
    return 0;
}
LYX
cat > "$TMP/w2.lyx" <<'LYX'
import std.process;
fn main(): int64 {
    var ins: int64 := alloc(8);
    var outs: int64 := alloc(8);
    var pid: int64 := SpawnWithPipes("cmd.exe"c, ins, outs);
    PrintLn(pid > 0);
    PrintLn(is_running(pid));
    PrintLn(try_wait(pid));
    var inH: int64 := peek64(ins);
    write(inH, "exit 4\r\n"c, 8);
    PrintLn(wait_for(pid));
    PrintLn(is_running(pid));
    close(inH);
    close(peek64(outs));
    return 0;
}
LYX
cat > "$TMP/w3.lyx" <<'LYX'
import std.pipe;
fn main(): int64 {
    var r: int64 := alloc(8);
    var w: int64 := alloc(8);
    PrintLn(PipeCreate(r, w));
    var rh: int64 := peek64(r);
    var wh: int64 := peek64(w);
    var buf: int64 := alloc(16);
    write(wh, "PIPE-7C"c, 7);
    var n: int64 := read(rh, buf as pchar, 16);
    PrintLn(n);
    var bad: int64 := 0;
    var i: int64 := 0;
    while (i < 7) {
        if ((peek8(buf + i) & 255) != (StrCharAt("PIPE-7C"c, i) & 255)) { bad := bad + 1; }
        i := i + 1;
    }
    PrintLn(bad);
    var d: int64 := FdDup(wh);
    PrintLn(d > 0);
    write(d, "DUP"c, 3);
    var m: int64 := read(rh, buf as pchar, 16);
    PrintLn(m);
    PrintLn(peek8(buf) & 255);
    PrintLn(peek8(buf + 2) & 255);
    return 0;
}
LYX
cat > "$TMP/w4.lyx" <<'LYX'
import std.process;
fn main(): int64 {
    var ins: int64 := alloc(8);
    var outs: int64 := alloc(8);
    var pid: int64 := SpawnWithPipes("cmd.exe /C echo hallo"c, ins, outs);
    var buf: int64 := alloc(256);
    var total: int64 := 0;
    var n: int64 := read(peek64(outs), buf as pchar, 64);
    while (n > 0) {
        total := total + n;
        n := read(peek64(outs), buf + total as pchar, 64);
    }
    PrintLn(total);
    var i: int64 := 0;
    while (i < total) { PrintLn(peek8(buf + i) & 255); i := i + 1; }
    PrintLn(wait_for(pid));
    return 0;
}
LYX
for n in w1 w2 w3 w4; do
  if baue "$n"; then :; else no "$n uebersetzt" "$(grep -m1 -i 'error' "$TMP/$n.log")"; fi
done

if [ -f "$TMP/w1.exe" ]; then
  lauf_win w1
  erwartet "run/shell/spawn/wait_for/self_pid/-38 (w1)" "$(tr -d '\r' < "$TMP/w1.out" | tr '\n' '|')" "3|0|7|true|5|true|-38|-38|-38|-38|-38|false|"
fi
if [ -f "$TMP/w2.exe" ]; then
  lauf_win w2
  erwartet "SpawnWithPipes + is_running/try_wait/wait_for (w2)" "$(tr -d '\r' < "$TMP/w2.out" | tr '\n' '|')" "true|true|-2|4|false|"
fi
if [ -f "$TMP/w3.exe" ]; then
  lauf_win w3
  erwartet "Pipe-Rundlauf 7 Byte, FdDup-Handle (w3)" "$(tr -d '\r' < "$TMP/w3.out" | tr '\n' '|')" "0|7|0|true|3|68|80|"
fi
if [ -f "$TMP/w4.exe" ]; then
  lauf_win w4
  # echo schreibt "hallo\r\n": 104 97 108 108 111 13 10, Exit 0
  erwartet "SpawnWithPipes echo ueber stdout-Pipe (w4)" "$(tr -d '\r' < "$TMP/w4.out" | tr '\n' '|')" "7|104|97|108|108|111|13|10|0|"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
