#!/usr/bin/env bash
# tests/capability_args_rest_4023_test.sh -- #4023: host: als IPv6, port:/host:
# an udp.connect, listen ohne bind, fs.read(path:) neben fs.exec, Angaben an
# extern fn und Methoden, Obergrenzen. Gemessen wird die WIRKUNG am Lauf.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; SRV=""
trap '[ -n "$SRV" ] && kill $SRV 2>/dev/null; rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
command -v python3 >/dev/null || { echo "FAIL python3 fehlt -- NICHT gemessen"; exit 1; }

# TCP-Listener auf ::1 und 127.0.0.1, UDP-Echo auf 127.0.0.1 (zwei Ports)
python3 -I -c '
import socket,select,sys
a=socket.socket(socket.AF_INET6); a.bind(("::1",0)); a.listen(64)
b=socket.socket(); b.bind(("127.0.0.1",0)); b.listen(64)
u=[]
for i in range(2):
    s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind(("127.0.0.1",0)); u.append(s)
f=[]
for i in range(3):
    s=socket.socket(); s.bind(("0.0.0.0",0)); f.append(s)
p=[x.getsockname()[1] for x in [a,b]+u+f]
for s in f: s.close()
open(sys.argv[1],"w").write(" ".join(map(str,p))+"\n")
import time; end=time.time()+120
while time.time()<end:
    for s in select.select(u,[],[],1)[0]:
        d,q=s.recvfrom(64); s.sendto(d,q)
' "$TMP/ports" & SRV=$!
for i in $(seq 50); do [ -s "$TMP/ports" ] && break; sleep 0.1; done
read -r P6 P4 U1 U2 B1 B2 B3 < "$TMP/ports" || { echo "FAIL kein Listener"; exit 1; }

comp() { # name
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht"; tail -5 "$TMP/$1.log"; return 1; }
}
expect() { # name, rc, befehl...
  local n="$1" want="$2"; shift 2
  timeout 10 "$@" >"$TMP/out" 2>&1; local rc=$?
  [ $rc = "$want" ] && ok "$n" || nok "$n: rc=$rc statt $want $(head -c 200 "$TMP/out")"
}
meldet() { # name, datei.log, text
  grep -q -- "$3" "$TMP/$2.log" && ok "$1" || nok "$1: keine Meldung"
}
still() { # name, datei.log
  grep -q "NICHT" "$TMP/$2.log" && nok "$1: gemeldet: $(grep NICHT "$TMP/$2.log" | head -2)" || ok "$1"
}

# --- 1. IPv6 --------------------------------------------------------------
# Exit: 0 verbunden, sonst errno. addr = 16 Byte als zwei LE-Woerter.
v6prog() { # name, capability, port, lo, hi, [proto]
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(32);
  poke64(sa, 0); poke64(sa + 8, $4); poke64(sa + 16, $5); poke64(sa + 24, 0);
  poke8(sa, 10);
  poke8(sa + 2, $3 / 256); poke8(sa + 3, $3 % 256);
  var s: int64 := sys_socket(10, 1, ${6:-0});
  if s < 0 { return 0 - s; }
  var r: int64 := sys_connect(s, sa, 28);
  if r < 0 { return 0 - r; }
  return 0;
}
LYX
  comp "$1"
}
C=network.tcp.connect
L1=$((1<<56))    # ::1
v6prog a_ok "$C(host: \"::1\":$P6)" $P6 0 $L1 && expect "IPv6: erlaubte Adresse" 0 "$TMP/a_ok"
still "IPv6-Literal ohne Meldung" a_ok
v6prog a_no "$C(host: \"::2\":$P6)" $P6 0 $L1 && expect "IPv6: andere Adresse verweigert" 13 "$TMP/a_no"
v6prog a_hi "$C(host: \"1::1\":$P6)" $P6 0 $L1 && expect "IPv6: erstes Wort zaehlt" 13 "$TMP/a_hi"
v6prog a_lang "$C(host: \"0:0:0:0:0:0:0:1\":$P6)" $P6 0 $L1 && expect "IPv6: ausgeschrieben" 0 "$TMP/a_lang"
v6prog a_pt "$C(host: \"::1\":$P4)" $P6 0 $L1 && expect "IPv6: anderer Port verweigert" 13 "$TMP/a_pt"
v6prog a_net "$C(host: \"::/127\":$P6)" $P6 0 $L1 && expect "IPv6-Netz: innerhalb" 0 "$TMP/a_net"
v6prog a_net2 "$C(host: \"fe80::/10\":$P6)" $P6 0 $L1 && expect "IPv6-Netz: ausserhalb" 13 "$TMP/a_net2"
v6prog a_m "$C(host: \"::ffff:127.0.0.1\":$P4)" $P4 0 $((0xffff0000 + (127<<32) + (1<<56))) && expect "IPv4-mapped" 0 "$TMP/a_m"
v6prog a_v4 "$C(host: \"127.0.0.1\":$P6)" $P6 0 $L1 && expect "IPv4-Regel oeffnet IPv6 nicht" 13 "$TMP/a_v4"
v6prog a_sctp "$C(port: $P6)" $P6 0 $L1 132 && expect "SCTP bei eingeschraenktem connect verweigert" 13 "$TMP/a_sctp"
printf '@capabilities([%s(host: "fe80::1%%eth0":80), system.exit])\nfn main(): int64 { return 0; }\n' $C > "$TMP/zo.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/zo.lyx" -o "$TMP/zo" >"$TMP/zo.log" 2>&1
[ ! -f "$TMP/zo" ] && meldet "IPv6 mit Zone wird abgewiesen (#4116)" zo "nicht durchsetzbar" || nok "IPv6 mit Zone angenommen"

# --- 2. port:/host: an udp.connect ---------------------------------------
# Exit: 0 Echo zurueck, sonst errno.
udp() { # name, capability, port, weg
  local tu
  case $4 in
    sendto) tu="var r: int64 := sys_sendto(s, b, 4, 0, sa, 16);" ;;
    connect) tu="var r: int64 := sys_connect(s, sa, 16); if r >= 0 { r := sys_send(s, b, 4, 0); }" ;;
    msg) tu="var mh: int64 := alloc(64); var io: int64 := alloc(16); poke64(io, b); poke64(io+8, 4); var i: int64 := 0; while i < 64 { poke64(mh+i, 0); i := i+8; } poke64(mh, sa); poke32(mh+8, 16); poke64(mh+16, io); poke64(mh+24, 1); var r: int64 := sys_sendmsg(s, mh, 0);" ;;
    mmsg) tu="var r: int64 := sys_sendmmsg(s, sa, 0, 0);" ;;
    zu) tu="sys_close(1019); var q: int64 := sys_dup2(s, 1019); if q != 0 - 9 { return 99; } var r: int64 := sys_sendto(s, b, 4, 0, sa, 16);" ;;
  esac
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, fs.write, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0);
  poke8(sa, 2); poke8(sa + 2, $3 / 256); poke8(sa + 3, $3 % 256);
  poke8(sa + 4, 127); poke8(sa + 7, 1);
  var b: int64 := alloc(8); poke32(b, 1234);
  var s: int64 := sys_socket(2, 2, 0);
  if s < 0 { return 0 - s; }
  $tu
  if r < 0 { return 0 - r; }
  poke32(b, 0);
  r := sys_recv(s, b, 4, 0);
  if r < 0 { return 0 - r; }
  if peek32(b) != 1234 { return 98; }
  return 0;
}
LYX
  comp "$1"
}
D=network.udp.connect
udp d_ok "$D(port: $U1)" $U1 sendto && expect "udp port: sendto erlaubt" 0 "$TMP/d_ok"
still "udp.connect(port:) ohne Meldung" d_ok
udp d_no "$D(port: $U1)" $U2 sendto && expect "udp port: sendto verweigert" 13 "$TMP/d_no"
udp d_cok "$D(port: $U1)" $U1 connect && expect "udp port: connect erlaubt" 0 "$TMP/d_cok"
udp d_cno "$D(port: $U1)" $U2 connect && expect "udp port: connect verweigert" 13 "$TMP/d_cno"
udp d_h "$D(host: \"127.0.0.2\")" $U1 sendto && expect "udp host: andere Adresse verweigert" 13 "$TMP/d_h"
udp d_open "$D" $U2 sendto && expect "udp ohne Angabe: unveraendert" 0 "$TMP/d_open"
udp d_msg "$D(port: $U1)" $U1 msg && expect "udp: sendmsg am Proxy vorbei: SIGSYS" 159 "$TMP/d_msg"
udp d_mmsg "$D(port: $U1)" $U1 mmsg && expect "udp: sendmmsg: SIGSYS" 159 "$TMP/d_mmsg"
udp d_zu "$D(port: $U1)" $U2 zu && expect "udp: fd 1019 nicht ersetzbar" 13 "$TMP/d_zu"
udp d_bind "$D(port: $U1), network.udp.bind" $U2 sendto && expect "udp neben udp.bind: offen" 0 "$TMP/d_bind"
meldet "udp neben udp.bind wird gemeldet" d_bind "udp.connect wird NICHT durchgesetzt"

# --- 3. listen ohne bind --------------------------------------------------
lst() { # name, capability, bindport|-
  local tu=""
  [ "$3" != - ] && tu="poke8(sa + 2, $3 / 256); poke8(sa + 3, $3 % 256); var q: int64 := sys_bind(s, sa, 16); if q < 0 { return 0 - q; }"
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0); poke8(sa, 2);
  var s: int64 := sys_socket(2, 1, 0);
  if s < 0 { return 0 - s; }
  $tu
  var r: int64 := sys_listen(s, 4);
  if r < 0 { return 0 - r; }
  return 0;
}
LYX
  comp "$1"
}
B=network.tcp.bind
lst l_un "$B(port: $B1)" - && expect "listen ohne bind verweigert" 13 "$TMP/l_un"
lst l_ok "$B(port: $B2)" $B2 && expect "bind+listen erlaubt" 0 "$TMP/l_ok"
lst l_frei "$B" - && expect "ohne Angabe: listen ohne bind unveraendert" 0 "$TMP/l_frei"
lst l_h "$B(host: \"127.0.0.1\")" - && expect "host: listen ohne bind verweigert" 13 "$TMP/l_h"

# --- 4. path: neben Capability ohne path: ----------------------------------
fsw() { # name, capability
  printf '@capabilities([%s, system.exit])\nfn main(): int64 { return 0; }\n' "$2" > "$TMP/$1.lyx"; comp "$1"
}
fsw f_x 'fs.read(path: "/tmp"), fs.exec' && meldet "fs.read(path:) neben fs.exec" f_x "nicht vollstaendig\|NICHT vollstaendig"
fsw f_w 'fs.read(path: "/tmp"), fs.write' && meldet "Auflisten neben fs.write" f_w "Auflisten"
fsw f_a 'fs.read(path: "/tmp")' && still "allein: keine Meldung" f_a

# --- 5. extern fn und Methoden ---------------------------------------------
cat > "$TMP/ex.lyx" <<'LYX'
@capabilities([fs.read(path: "/tmp")])
extern fn zzz(a: int64): int64 link "libc.so.6";
fn main(): int64 { return 0; }
LYX
"$LYXC" --std-path="$ROOT" "$TMP/ex.lyx" -o "$TMP/ex" >"$TMP/ex.log" 2>&1
meldet "extern fn: Angabe gemeldet" ex "nicht an extern fn"
printf '@cap(system.ffi)\nextern fn zzz(a: int64): int64 link "libc.so.6";\n@capabilities([zzz.erfunden(x: 1)])\nextern fn yyy(a: int64): int64 link "libc.so.6";\nfn main(): int64 { return 0; }\n' > "$TMP/ef.lyx"
comp ef && meldet "extern fn: Argument an unbekannter Capability gemeldet" ef "unbekannte Capability an extern fn"
printf '@cap(system.ffi)\nextern fn zzz(a: int64): int64 link "libc.so.6";\nfn main(): int64 { return 0; }\n' > "$TMP/un.lyx"
comp un && meldet "extern fn: unbekannter Name ohne Argument gewarnt" un "unbekannte Capability an extern fn"
printf '@cap(system.env)\nextern fn zzz(a: int64): int64 link "libc.so.6";\nfn main(): int64 { return 0; }\n' > "$TMP/bk.lyx"
comp bk && { grep -q "unbekannte Capability" "$TMP/bk.log" && nok "extern fn: bekannter Name gewarnt" || ok "extern fn: bekannter Name ohne Warnung"; }
for d in 'fs.read(pfad: "/tmp")' 'system.time(foo: 1)'; do
  printf '@capabilities([%s])\nextern fn zzz(a: int64): int64 link "libc.so.6";\nfn main(): int64 { return 0; }\n' "$d" > "$TMP/eu.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/eu.lyx" -o "$TMP/eu" >"$TMP/eu.log" 2>&1
  [ $? != 0 ] && grep -q "unbekannt\|keine Argumente" "$TMP/eu.log" && ok "extern fn: $d abgewiesen" || nok "extern fn: $d angenommen"
done
cat > "$TMP/me.lyx" <<'LYX'
type K = class {
  @capabilities([fs.write(path: "/tmp")])
  fn F(): int64 { return 1; }
};
fn main(): int64 { return 0; }
LYX
comp me && meldet "Methode: Angabe gemeldet" me "nicht an extern fn, Methoden"
printf 'type K = class {\n  @capabilities([fs.gibtsnicht])\n  fn F(): int64 { return 1; }\n};\nfn main(): int64 { return 0; }\n' > "$TMP/mu.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/mu.lyx" -o "$TMP/mu" >"$TMP/mu.log" 2>&1
[ $? != 0 ] && ok "Methode: erfundene Capability abgewiesen" || nok "Methode: erfundene Capability angenommen"

# --- 6. Obergrenzen ----------------------------------------------------------
grenze() { # name, n, vorlage mit %d, erwartet (0 = geht, 1 = FEHLER)
  local l="" i
  for i in $(seq $2); do l="$l$(printf "$3" $i), "; done
  printf '@capabilities([%ssystem.exit])\nfn main(): int64 { return 0; }\n' "$l" > "$TMP/g.lyx"
  rm -f "$TMP/g"; "$LYXC" --std-path="$ROOT" "$TMP/g.lyx" -o "$TMP/g" >"$TMP/g.log" 2>&1
  local rc=$?
  if [ $4 = 0 ]; then [ $rc = 0 ] && timeout 10 "$TMP/g" && ok "$1: $2 gehen" || nok "$1: $2 gehen nicht: $(tail -3 "$TMP/g.log")"
  else [ $rc != 0 ] && grep -q "mehr als" "$TMP/g.log" && ok "$1: $2 abgewiesen" || nok "$1: $2 angenommen"; fi
}
grenze "port-Regeln" 32 'network.tcp.connect(host: "::%d":80)' 0
grenze "port-Regeln" 33 'network.tcp.connect(port: %d)' 1
grenze "exec-Pfade" 16 'process.exec(path: "/bin/x%d")' 0
grenze "exec-Pfade" 17 'process.exec(path: "/bin/x%d")' 1
grenze "fs-Pfade" 32 'fs.read(path: "/tmp/x%d")' 0
grenze "fs-Pfade" 33 'fs.read(path: "/tmp/x%d")' 1
# Die 32. IPv6-Regel traegt noch (Sprungmarken/Puffer des Proxys)
l=""; for i in $(seq 31); do l="$l$C(host: \"::9:$i\":$P6), "; done
v6prog g32 "$l$C(host: \"::1\":$P6)" $P6 0 $L1 && expect "32. Regel wirkt" 0 "$TMP/g32"

# --- 7. MSG_FASTOPEN ueber sendmsg -----------------------------------------
cat > "$TMP/tfm.lyx" <<LYX
import std.alloc;
@capabilities([network.tcp.connect(port: $P6), system.exit])
fn main(): int64 {
  var mh: int64 := alloc(64); var i: int64 := 0; while i < 64 { poke64(mh+i, 0); i := i+8; }
  var s: int64 := sys_socket(2, 1, 0);
  var r: int64 := sys_sendmsg(s, mh, 536870912);
  return 7;
}
LYX
comp tfm && expect "MSG_FASTOPEN ueber sendmsg: SIGSYS" 159 "$TMP/tfm"

echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
