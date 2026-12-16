#!/usr/bin/env bash
# tests/proxy_3215_3336_test.sh — #3215/#3336: der Proxy (vor seccomp gestarteter
# Helferprozess) fuehrt Netzwerk und Prozessstart aus.
#
# Gemessen wird die WIRKUNG, beide Seiten:
#  - run("/bin/true") = 0, run("/bin/false") = 1 unter @capabilities (vorher
#    159/159: das Kind erbte den Filter und starb an SIGSYS),
#  - der Proxy-Weg geht: connect/bind landen wirklich beim Gegenueber,
#  - der Direktweg stirbt: execve im Hauptprozess (SIGSYS); socket/connect/bind/
#    execve stehen im Hauptfilter auf KILL (BPF des Erzeugnisses ausgewertet),
#  - nicht deklarierte Rechte lehnt der Proxy mit -EACCES ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
cd "$ROOT"

bau() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { no "$1 uebersetzt nicht" "$(grep -m1 -i error "$TMP/$1.log")"; return 1; }
}
lauf() { ( ulimit -v 4000000; timeout 30 "$TMP/$1" 2>&1 ); }

PROC='@capabilities([process.exec, process.exit, process.fork, process.signal, fs.read, io.fd])
unit main;
import std.process;
import std.alloc;'

# --- #3215: Repro woertlich ---------------------------------------------------
bau rt "@capabilities([process.exec, process.exit, process.fork, process.signal, fs.read])
unit main;
import std.process;
fn main(): int64 {
  PrintLn(IntToStr(run(\"/bin/true\")));
  PrintLn(IntToStr(run(\"/bin/false\")));
  return 0;
}" && { o="$(lauf rt | tr '\n' ' ')"; [ "$o" = "0 1 " ] && ok "run: /bin/true=0, /bin/false=1" || no "run: erwartet '0 1', erhalten '$o'"; }

bau sh "$PROC
fn main(): int64 {
  PrintLn(IntToStr(shell(\"exit 7\")));
  PrintLn(IntToStr(shell(\"exit 0\")));
  PrintLn(IntToStr(run(\"/nicht/da\")));
  var p: int64 := spawn(\"/bin/true\");
  PrintLn(IntToStr(p > 0));
  PrintLn(IntToStr(wait_for(p)));
  var cin: int64 := alloc(8); var cout: int64 := alloc(8);
  var pid: int64 := SpawnWithPipes(\"/bin/cat\", cin, cout);
  sys_write(peek64(cin), \"pipe-daten\\n\"c, 11);
  close(peek64(cin));
  var buf: int64 := alloc(64);
  PrintLn(IntToStr(sys_read(peek64(cout), buf, 64)));
  PrintLn(IntToStr(wait_for(pid)));
  return 0;
}" && { o="$(lauf sh | tr '\n' ' ')"; [ "$o" = "7 0 127 1 0 11 0 " ] && ok "shell/spawn/wait_for/SpawnWithPipes ueber den Proxy" || no "shell/spawn/Pipes: erhalten '$o'"; }

# Gegenseite: der Direktweg im Hauptprozess stirbt (SIGSYS = 159)
bau dx "$PROC
fn main(): int64 {
  var argv: int64 := alloc(16);
  poke64(argv, \"/bin/true\" as int64); poke64(argv + 8, 0);
  sys_execve(\"/bin/true\" as int64, argv, 0);
  return 5;
}"  && { ( lauf dx >/dev/null 2>&1 ) 2>/dev/null; rc=$?; [ $rc -eq 159 ] && ok "direktes execve im Hauptprozess stirbt (159)" || no "direktes execve: rc=$rc statt 159"; }

# --- #3336: Netzwerk ------------------------------------------------------------
cat > "$TMP/srv.py" <<'PY'
import socket, sys
mode, portfile = sys.argv[1], sys.argv[2]
if mode == "listen":
    l = socket.socket(); l.setsockopt(1, 2, 1); l.bind(("127.0.0.1", 0)); l.listen(1); l.settimeout(20)
    open(portfile, "w").write(str(l.getsockname()[1]))
    c, _ = l.accept(); c.settimeout(10)
    print("SERVER-GOT", c.recv(100).decode().strip(), flush=True)
else:
    s = socket.socket(); s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]; s.close()
    open(portfile, "w").write(str(p))
    import time
    for _ in range(200):
        try:
            c = socket.create_connection(("127.0.0.1", p), timeout=1); c.sendall(b"hallo-bind\n"); c.close(); break
        except OSError: time.sleep(0.1)
PY
SA='var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0);
  poke8(sa, 2); poke8(sa + 2, PORTHI); poke8(sa + 3, PORTLO);
  poke8(sa + 4, 127); poke8(sa + 7, 1);'
portsub() { echo "$SA" | sed "s/PORTHI/$(( $1 / 256 ))/; s/PORTLO/$(( $1 % 256 ))/"; }

python3 -I "$TMP/srv.py" listen "$TMP/port1" > "$TMP/srv1.out" 2>&1 &
for _ in $(seq 1 100); do [ -s "$TMP/port1" ] && break; sleep 0.05; done
P1="$(cat "$TMP/port1")"
bau nc "@capabilities([network.tcp.connect, system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  var s: int64 := sys_socket(2, 1, 0);
  if (s < 0) { return 2; }
  $(portsub "$P1")
  if (sys_connect(s, sa, 16) != 0) { return 3; }
  sys_write(s, \"hallo-connect\\n\"c, 14);
  return 0;
}" && { ( lauf nc >/dev/null ); rc=$?; wait %1 2>/dev/null
  [ $rc -eq 0 ] && grep -q "SERVER-GOT hallo-connect" "$TMP/srv1.out" && ok "connect ueber den Proxy erreicht den Server (Daten kamen an)" || no "connect ueber den Proxy" "rc=$rc $(cat "$TMP/srv1.out")"; }

python3 -I "$TMP/srv.py" connect "$TMP/port2" > "$TMP/srv2.out" 2>&1 &
for _ in $(seq 1 100); do [ -s "$TMP/port2" ] && break; sleep 0.05; done
P2="$(cat "$TMP/port2")"
bau nb "@capabilities([network.tcp.bind, system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  var s: int64 := sys_socket(2, 1, 0);
  if (s < 0) { return 2; }
  $(portsub "$P2")
  if (sys_bind(s, sa, 16) != 0) { return 3; }
  if (sys_listen(s, 1) != 0) { return 4; }
  var c: int64 := sys_accept(s, 0, 0);
  if (c < 0) { return 5; }
  var buf: int64 := alloc(64);
  var n: int64 := sys_read(c, buf, 64);
  if (n != 11) { return 6; }
  return 0;
}" && { ( lauf nb >/dev/null ); rc=$?; wait 2>/dev/null
  [ $rc -eq 0 ] && ok "bind ueber den Proxy: Verbindung kam an, Daten (11 Byte) gelesen" || no "bind ueber den Proxy" "rc=$rc"; }

# Gegenseite: ohne tcp.connect lehnt der Proxy connect ab (-EACCES), mit bind-Recht allein
bau nd "@capabilities([network.tcp.bind, system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  var s: int64 := sys_socket(2, 1, 0);
  if (s < 0) { return 2; }
  $(portsub "$P1")
  if (sys_connect(s, sa, 16) == 0 - 13) { return 0; }
  return 3;
}" && { ( lauf nd >/dev/null ); rc=$?; [ $rc -eq 0 ] && ok "connect ohne network.tcp.connect: -EACCES vom Proxy" || no "connect ohne Recht" "rc=$rc"; }

# --- Hauptfilter: socket/connect/bind/execve verboten, sendmsg/recvmsg erlaubt ---
bau fl "@capabilities([network.tcp.connect, process.exec, process.exit, fs.read])
unit main;
fn main(): int64 { return 0; }"
if command -v strace >/dev/null 2>&1 && [ -x "$TMP/fl" ]; then
  ( strace -f -e trace=prctl -o "$TMP/fl.st" "$TMP/fl" >/dev/null 2>&1 )
  python3 -I - "$TMP/fl" "$TMP/fl.st" > "$TMP/fl.out" 2>&1 <<'PY'
import re, struct, sys
elf = open(sys.argv[1], "rb").read()
e_phoff, = struct.unpack_from("<Q", elf, 0x20); e_phentsize, e_phnum = struct.unpack_from("<HH", elf, 0x36)
segs = []
for i in range(e_phnum):
    p_type, p_flags, p_off, p_vaddr, _, p_filesz, _, _ = struct.unpack_from("<IIQQQQQQ", elf, e_phoff + i * e_phentsize)
    if p_type == 1: segs.append((p_vaddr, p_off, p_filesz))
def rd(addr, n):
    for va, off, sz in segs:
        if va <= addr < va + sz: return elf[off + addr - va: off + addr - va + n]
    raise SystemExit("Filteradresse nicht im Abbild")
fil = None
for l in open(sys.argv[2]):
    m = re.search(r"PR_SET_SECCOMP, SECCOMP_MODE_FILTER, \{len=(\d+), filter=0x([0-9a-f]+)\}", l)
    if m: fil = (int(m.group(1)), int(m.group(2), 16))   # der zuletzt installierte = Hauptfilter
n, addr = fil
prog = [struct.unpack("<HBBI", rd(addr + 8 * i, 8)) for i in range(n)]
def run(nr):
    a = 0; pc = 0
    while True:
        op, jt, jf, k = prog[pc]; pc += 1
        if op == 0x20: a = {0: nr, 4: 0xC000003E}.get(k, 0)
        elif op == 0x15: pc += jt if a == k else jf
        elif op == 0x25: pc += jt if a > k else jf
        elif op == 0x35: pc += jt if a >= k else jf
        elif op == 0x45: pc += jt if a & k else jf
        elif op == 0x05: pc += k
        elif op == 0x06: return k
        else: raise SystemExit("unbekannter BPF-Befehl %x" % op)
ALLOW = 0x7fff0000
for name, nr, want in [("socket", 41, False), ("connect", 42, False), ("bind", 49, False),
                       ("execve", 59, False), ("execveat", 322, False),
                       ("sendmsg", 46, True), ("recvmsg", 47, True), ("close", 3, True), ("exit_group", 231, True)]:
    got = run(nr) == ALLOW
    print(("OK " if got == want else "BAD ") + name + (" erlaubt" if got else " verboten"))
PY
  if grep -q "^BAD\|rror\|Traceback" "$TMP/fl.out" || ! grep -q "^OK socket verboten" "$TMP/fl.out"; then
    no "Hauptfilter" "$(tr '\n' ';' < "$TMP/fl.out")"
  else ok "Hauptfilter: socket/connect/bind/execve/execveat verboten, sendmsg/recvmsg/close erlaubt ($(grep -c '^OK' "$TMP/fl.out") Pruefungen)"; fi
else
  no "Hauptfilter" "strace fehlt oder Erzeugnis fehlt"
fi

echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
