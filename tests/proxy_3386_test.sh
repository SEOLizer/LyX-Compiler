#!/usr/bin/env bash
# tests/proxy_3386_test.sh — #3386: std.os.exec laeuft unter @capabilities mit
# process.exec ueber den Proxy; network.raw deklariert erreicht den Kernel
# (EPERM statt SIGSYS), undeklariert stirbt er weiter mit 159.
#
# Gemessen wird die WIRKUNG an beiden Seiten:
#  - exec("/bin/true")=0, exec("/bin/false")=1, exec("/bin/sh","-c","exit 7")=7
#    unter process.exec (vorher: 159, das Kind bzw. der Hauptprozess stirbt),
#  - ohne process.exec stirbt exec mit 159 (kein fork im Hauptfilter),
#  - ohne @capabilities laeuft exec direkt (kein Proxy, kein Filter),
#  - socket(AF_PACKET, SOCK_RAW) mit network.raw: Ergebnis des Kernels (-1 = EPERM
#    ohne CAP_NET_RAW, fd >= 0 mit CAP_NET_RAW), nicht SIGSYS;
#    ohne network.raw: 159.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
cd "$ROOT"

bau() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { no "$1 uebersetzt nicht" "$(grep -m1 -i error "$TMP/$1.log")"; return 1; }
}
lauf() { ( ulimit -v 4000000; timeout 30 "$TMP/$1" 2>&1 ); }

# --- exec unter process.exec: Proxy-Weg ---------------------------------------
bau ex "@capabilities([process.exec, process.exit, fs.read])
unit main;
import std.os;
fn main(): int64 {
  PrintLn(IntToStr(exec(\"/bin/true\", \"\", \"\", \"\", \"\")));
  PrintLn(IntToStr(exec(\"/bin/false\", \"\", \"\", \"\", \"\")));
  PrintLn(IntToStr(exec(\"/bin/sh\", \"-c\", \"exit 7\", \"\", \"\")));
  return 0;
}" && { o="$(lauf ex | tr '\n' ' ')"; [ "$o" = "0 1 7 " ] && ok "exec unter process.exec: true=0, false=1, sh -c 'exit 7'=7 (Proxy)" || no "exec unter process.exec" "erhalten '$o'"; }

# Gegenseite: ohne process.exec gibt es kein fork im Hauptfilter
bau ex0 "@capabilities([fs.read, system.exit])
unit main;
import std.os;
fn main(): int64 {
  PrintLn(IntToStr(exec(\"/bin/true\", \"\", \"\", \"\", \"\")));
  return 0;
}" && { ( lauf ex0 >/dev/null 2>&1 ); rc=$?; [ $rc -eq 159 ] && ok "exec ohne process.exec: SIGSYS (159)" || no "exec ohne process.exec" "rc=$rc statt 159"; }

# Ohne @capabilities: direkter Weg, kein Filter
bau ex1 "unit main;
import std.os;
fn main(): int64 {
  PrintLn(IntToStr(exec(\"/bin/false\", \"\", \"\", \"\", \"\")));
  return 0;
}" && { o="$(lauf ex1 | tr '\n' ' ')"; [ "$o" = "1 " ] && ok "exec ohne @capabilities: direkter Weg (false=1)" || no "exec ohne @capabilities" "erhalten '$o'"; }

# --- network.raw: deklariert erreicht der Aufruf den Kernel -------------------
bau rw "@capabilities([network.raw, system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  var s: int64 := sys_socket(17, 3, 0);
  PrintLn(IntToStr(s < 0));
  return 0;
}" && { o="$(lauf rw | tr '\n' ' ')"; if [ "$o" = "1 " ] || [ "$o" = "0 " ]; then ok "socket(AF_PACKET,SOCK_RAW) mit network.raw: Kernel antwortet (kein SIGSYS)"; else no "socket(AF_PACKET,SOCK_RAW) mit network.raw" "erhalten '$o'"; fi; }

# Ohne network.raw und ohne Proxy: der Filter laesst socket(AF_PACKET) nicht durch
bau rw0 "@capabilities([system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  PrintLn(IntToStr(sys_socket(17, 3, 0)));
  return 0;
}" && { ( lauf rw0 >/dev/null 2>&1 ); rc=$?; [ $rc -eq 159 ] && ok "socket(AF_PACKET,SOCK_RAW) ohne network.raw: SIGSYS (159)" || no "socket(AF_PACKET,SOCK_RAW) ohne network.raw" "rc=$rc statt 159"; }

# Mit einem Proxy (network.tcp.connect) geht socket() ueber den Proxy, der fremde
# Familien mit -EACCES ablehnt (lDeny), nicht ueber den Hauptfilter
bau rw1 "@capabilities([network.tcp.connect, system.exit, fs.read])
unit main;
import std.alloc;
fn main(): int64 {
  PrintLn(IntToStr(sys_socket(17, 3, 0)));
  return 0;
}" && { o="$(lauf rw1 | tr '\n' ' ')"; [ "$o" = "-13 " ] && ok "socket(AF_PACKET) mit Proxy: -EACCES vom Proxy" || no "socket(AF_PACKET) mit Proxy" "erhalten '$o'"; }

# --- #3482: Entscheidung 2026-12-30, Stand festgeschrieben (docs/capabilities.md) ---
# Wer eine dieser Grenzen aendert, aendert Doku und diese Faelle mit.
bau env "@capabilities([process.exec, process.exit, fs.read])
unit main;
import std.os;
fn main(): int64 {
  exec(\"/bin/sh\", \"-c\", \"echo M=\$MARKE_3482.\", \"\", \"\");
  return 0;
}" && { o="$(MARKE_3482=1 lauf env | tr '\n' ' ')"; [ "$o" = "M=. " ] && ok "Kind des Proxys bekommt eine leere Umgebung" || no "leere Umgebung" "erhalten '$o'"; }

bau kl "@capabilities([process.exec, process.exit])
unit main;
fn main(): int64 {
  PrintLn(IntToStr(sys_kill(999999, 0)));
  return 0;
}" && { ( lauf kl >/dev/null 2>&1 ); rc=$?; [ $rc -eq 159 ] && ok "kill ohne process.signal: SIGSYS, kein Proxy-kill" || no "kill ohne process.signal" "rc=$rc statt 159"; }

# UDP an 127.0.0.2:9 senden, 4 Byte
udp() { # name, capability
  bau "$1" "import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0); poke8(sa, 2); poke8(sa + 3, 9); poke8(sa + 4, 127); poke8(sa + 7, 2);
  var s: int64 := sys_socket(2, 2, 0);
  if (s < 0) { PrintLn(IntToStr(s)); return 0; }
  PrintLn(IntToStr(sys_sendto(s, sa, 4, 0, sa, 16)));
  return 0;
}"
}
udp ub 'network.udp.bind(host: "127.0.0.1", port: 80)' && { o="$(lauf ub | tail -1)"; [ "$o" = "4" ] && ok "udp.bind(host:,port:): sendto an andere Adresse geht (dokumentierte Grenze)" || no "udp.bind sendto" "erhalten '$o'"; }
# Gegenseite: unter tcp.connect gibt es gar keinen UDP-Socket
udp tc 'network.tcp.connect(host: "127.0.0.1", port: 80)' && { o="$(lauf tc | tail -1)"; [ "$o" = "-13" ] && ok "tcp.connect(host:,port:): UDP-Socket abgewiesen (-EACCES)" || no "tcp.connect UDP-Socket" "erhalten '$o'"; }

# Ohne Proxy (arm64, riscv64) meldet der Compiler die Angabe
for t in arm64 riscv64; do
  "$LYXC" --target=$t --std-path="$ROOT" "$TMP/ub.lyx" -o "$TMP/ub_$t" >"$TMP/ub_$t.log" 2>&1 && grep -q "NICHT durchgesetzt" "$TMP/ub_$t.log" && ok "$t: host:/port: wird als nicht durchgesetzt gemeldet" || no "$t: Meldung fehlt"
done

echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
