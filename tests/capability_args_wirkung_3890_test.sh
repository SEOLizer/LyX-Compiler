#!/usr/bin/env bash
# tests/capability_args_wirkung_3890_test.sh -- #3890: port/host, bus/cs,
# process.exec(path:), ioctl-Typ je Hardware-Klasse, "/"-Regel. Gemessen wird
# die WIRKUNG am Lauf, je mit Gegenseite (erlaubt / verboten / ohne Argument).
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
command -v strace >/dev/null || { echo "FAIL strace fehlt -- NICHT gemessen"; exit 1; }

# Zwei Listener; die Ports waehlt der Kernel.
python3 -I -c '
import socket,time,sys
s=[]
for i in range(2):
    a=socket.socket(); a.bind(("0.0.0.0",0)); a.listen(64); s.append(a)
f=[]
for i in range(3):
    b=socket.socket(); b.bind(("0.0.0.0",0)); f.append(b)
p=[x.getsockname()[1] for x in s+f]
for b in f: b.close()
open(sys.argv[1],"w").write("%d %d %d %d %d\n"%tuple(p))
time.sleep(120)' "$TMP/ports" & SRV=$!
for i in $(seq 50); do [ -s "$TMP/ports" ] && break; sleep 0.1; done
read -r P1 P2 B1 B2 B3 < "$TMP/ports" || { echo "FAIL kein Listener"; exit 1; }

comp() { # name
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht"; cat "$TMP/$1.log"; return 1; }
}
expect() { # name, rc, befehl...
  local n="$1" want="$2"; shift 2
  "$@" >"$TMP/out" 2>&1; local rc=$?
  [ $rc = "$want" ] && ok "$n" || nok "$n: rc=$rc statt $want $(head -c 200 "$TMP/out")"
}

# --- 1. port / host -------------------------------------------------------
# Exit: 0 verbunden/gebunden, sonst errno.
netprog() { # name, capability, port, ip-byte4, op(connect|bind), ip-byte1
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0);
  poke8(sa, 2);
  poke8(sa + 2, $3 / 256); poke8(sa + 3, $3 % 256);
  poke8(sa + 4, ${6:-127}); poke8(sa + 7, $4);
  var s: int64 := sys_socket(2, 1, 0);
  if s < 0 { return 0 - s; }
  var r: int64 := sys_$5(s, sa, 16);
  if r < 0 { return 0 - r; }
  return 0;
}
LYX
  comp "$1"
}
C=network.tcp.connect
netprog c_ok  "$C(port: $P1)" $P1 1 connect && expect "port: erlaubter Port verbindet" 0 "$TMP/c_ok"
netprog c_no  "$C(port: $P1)" $P2 1 connect && expect "port: anderer Port verweigert" 13 "$TMP/c_no"
netprog c_open "$C" $P2 1 connect && expect "ohne Argument: jeder Port" 0 "$TMP/c_open"
netprog c_union "$C(port: $P1), $C(port: $P2)" $P2 1 connect && expect "zwei port: vereinigt" 0 "$TMP/c_union"
netprog c_mix "$C(port: $P1), $C" $P2 1 connect && expect "nackte Deklaration haelt das Recht offen" 0 "$TMP/c_mix"
netprog h_ok  "$C(host: \"127.0.0.1\":$P1)" $P1 1 connect && expect "host:port erlaubt" 0 "$TMP/h_ok"
netprog h_no  "$C(host: \"127.0.0.1\":$P1)" $P1 2 connect && expect "host: andere Adresse verweigert" 13 "$TMP/h_no"
netprog h_np  "$C(host: \"127.0.0.1\":$P1)" $P2 1 connect && expect "host:port anderer Port verweigert" 13 "$TMP/h_np"
netprog h_solo "$C(host: \"127.0.0.1\")" $P2 1 connect && expect "host allein: jeder Port" 0 "$TMP/h_solo"
netprog h_solo2 "$C(host: \"127.0.0.1\")" $P1 2 connect && expect "host allein: andere Adresse verweigert" 13 "$TMP/h_solo2"
netprog n_ok  "$C(host: \"127.0.0.0/8\":*)" $P2 9 connect; "$TMP/n_ok" >/dev/null 2>&1; R=$?
[ $R != 13 ] && ok "Netz /8: Adresse innerhalb nicht verweigert" || nok "Netz /8 innerhalb verweigert"
netprog n_no  "$C(host: \"10.0.0.0/8\":*)" $P1 1 connect && expect "Netz /8: ausserhalb verweigert" 13 "$TMP/n_no"
netprog r_ok  "$C(host: \"127.0.0.1\":$P1-$((P1+1)))" $P1 1 connect && expect "Bereich: innerhalb" 0 "$TMP/r_ok"
netprog r_no  "$C(host: \"127.0.0.1\":$P1-$((P1+1)))" $((P1+2)) 1 connect && expect "Bereich: ausserhalb" 13 "$TMP/r_no"
printf '@capabilities([%s(host: "example.test":80), system.exit])\nfn main(): int64 { return 0; }\n' $C > "$TMP/name.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/name.lyx" -o "$TMP/name" >"$TMP/name.log" 2>&1
[ ! -f "$TMP/name" ] && grep -q "Rechnername ist nicht durchsetzbar" "$TMP/name.log" && ok "Rechnername abgewiesen (#4116)" || nok "Rechnername angenommen"
grep -q "NICHT durchgesetzt" "$TMP/h_ok.log" && nok "durchgesetzte Angabe wird als folgenlos gemeldet" || ok "durchgesetzte Angabe ohne Meldung"
# Ein port: an tcp.connect beschraenkt bind nicht und umgekehrt
netprog b_ok  "network.tcp.bind(port: $B1)" $B1 1 bind && expect "bind: erlaubter Port" 0 "$TMP/b_ok"
netprog b_no  "network.tcp.bind(port: $B1)" $B2 1 bind && expect "bind: anderer Port verweigert" 13 "$TMP/b_no"
netprog b_frei "network.tcp.bind, $C(port: $P1)" $B3 1 bind && expect "connect-Port beschraenkt bind nicht" 0 "$TMP/b_frei"
netprog b_kein "network.tcp.bind(port: $B1), $C" $P2 1 connect && expect "bind-Port beschraenkt connect nicht" 0 "$TMP/b_kein"

printf '@capabilities([network.tcp.connect(host: "127.0.0.1":80, port: 443), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/dp.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/dp.lyx" -o "$TMP/dp" >"$TMP/dp.log" 2>&1
[ ! -f "$TMP/dp" ] && grep -q "doppelt" "$TMP/dp.log" && ok "zwei Ports in einer Deklaration abgewiesen" || nok "doppelter Port angenommen"

# MSG_FASTOPEN verbindet ohne connect -- bei eingeschraenktem tcp.connect tot
tfo() { # name, capability
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0);
  poke8(sa, 2); poke8(sa + 2, $P2 / 256); poke8(sa + 3, $P2 % 256);
  poke8(sa + 4, 127); poke8(sa + 7, 1);
  var s: int64 := sys_socket(2, 1, 0);
  var r: int64 := sys_sendto(s, sa, 1, 536870912, sa, 16);
  return 7;
}
LYX
  comp "$1"
}
tfo tfo_eng "$C(port: $P1)" && expect "MSG_FASTOPEN bei eingeschraenktem connect: SIGSYS" 159 "$TMP/tfo_eng"
tfo tfo_frei "$C" && expect "MSG_FASTOPEN ohne Einschraenkung: unveraendert" 7 "$TMP/tfo_frei"

# --- 2. process.exec(path:) ----------------------------------------------
execprog() { # name, capability, programm
  cat > "$TMP/$1.lyx" <<LYX
import std.process;
@capabilities([$2, process.exit, process.fork, process.signal, fs.read, system.exit])
fn main(): int64 {
  return run("$3"c) as int64;
}
LYX
  comp "$1"
}
execprog e_ok 'process.exec(path: "/bin/true")' /bin/true && expect "exec: erlaubtes Programm laeuft" 0 "$TMP/e_ok"
execprog e_two 'process.exec(path: "/bin/true"), process.exec(path: "/bin/false")' /bin/false && expect "exec: zweiter Pfad laeuft" 1 "$TMP/e_two"
execprog e_no 'process.exec(path: "/bin/true")' /bin/false
"$TMP/e_no" >/dev/null 2>&1; R=$?
[ $R != 1 ] && ok "exec: anderes Programm laeuft nicht (rc=$R)" || nok "exec: /bin/false lief trotz path: /bin/true"
execprog e_pre 'process.exec(path: "/bin/tru")' /bin/true
strace -f -e trace=execve -o "$TMP/st" "$TMP/e_pre" >/dev/null 2>&1
grep -q 'execve("/bin/true"' "$TMP/st" && nok "exec: Praefix genuegte" || ok "exec: Praefix genuegt nicht"
execprog e_frei 'process.exec' /bin/false && expect "exec ohne path: jedes Programm" 1 "$TMP/e_frei"
printf '@capabilities([process.exec(path: "bin/true"), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/rel.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/rel.lyx" -o "$TMP/rel" >"$TMP/rel.log" 2>&1
[ ! -f "$TMP/rel" ] && grep -q "absoluten Pfad" "$TMP/rel.log" && ok "exec: relativer Pfad abgewiesen" || nok "exec: relativer Pfad angenommen"

# --- 3. ioctl je Hardware-Klasse (ohne Geraet: fd -1 -> EBADF oder SIGSYS) ---
declare -A TYP=([gpio]=46081 [i2c]=1795 [spi]=27393 [usb]=21760 [tty]=21505)
for cls in gpio i2c spi usb; do
  for cmd in gpio i2c spi usb tty; do
    printf '@capabilities([hardware.%s, system.exit])\nfn main(): int64 { var r: int64 := sys_ioctl(0 - 1, %s, 0); return 0 - r; }\n' \
      "$cls" "${TYP[$cmd]}" > "$TMP/io.lyx"
    rm -f "$TMP/io"; comp io || continue
    want=159; [ $cls = $cmd ] && want=9
    expect "hardware.$cls, ioctl-Typ $cmd" $want "$TMP/io"
  done
done

# --- 4. bus / cs waehlen die Geraetedatei ---------------------------------
devprog() { # name, capability
  printf '@capabilities([%s, system.exit])\nfn main(): int64 { return 0; }\n' "$2" > "$TMP/$1.lyx"
  comp "$1" && strace -f -e trace=openat -o "$TMP/$1.st" "$TMP/$1" >/dev/null 2>&1
}
devprog s1 'hardware.spi(bus: 1, cs: 1)'
grep -q '"/dev/spidev1.1"' "$TMP/s1.st" && ok "bus/cs: Regel fuer spidev1.1" || nok "bus/cs: spidev1.1 fehlt"
grep -q '"/dev/spidev1.0"' "$TMP/s1.st" && nok "cs ignoriert" || ok "cs: keine Regel fuer spidev1.0"
grep -q "NICHT durchgesetzt" "$TMP/s1.log" && nok "bus/cs faelschlich gemeldet" || ok "bus/cs ohne Meldung"
printf '@capabilities([hardware.gpio(pin: 40), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/g1.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/g1.lyx" -o "$TMP/g1" >"$TMP/g1.log" 2>&1
[ ! -f "$TMP/g1" ] && grep -q "pin: ist nicht durchsetzbar" "$TMP/g1.log" && ok "pin abgewiesen (#4116)" || nok "pin angenommen"
devprog g2 'hardware.gpio'
grep -q '"/dev/gpiochip0"' "$TMP/g2.st" && ok "gpio ohne pin: Regel fuer gpiochip0" || nok "gpio: gpiochip0 fehlt"
devprog u1 'hardware.usb(vendor: 1, product: 2)'
grep -q "NICHT durchgesetzt" "$TMP/u1.log" && nok "vendor/product faelschlich gemeldet" || ok "vendor und product ohne Meldung (#4023 setzt sie durch)"

# --- 5. "/"-Regel traegt nur die Rechte OHNE path: ------------------------
mkdir -p "$TMP/in" "$TMP/aus"; echo x > "$TMP/in/f"; echo x > "$TMP/aus/f"
fsprog() { # name, capability, datei, flags
  printf '@capabilities([%s, system.exit])\nfn main(): int64 { var fd: int64 := sys_open("%s"c, %s, 0); if fd >= 0 { return 0; } return 0 - fd; }\n' \
    "$2" "$3" "$4" > "$TMP/$1.lyx"; comp "$1"
}
M="fs.read(path: \"$TMP/in\"), fs.write"
fsprog f_in  "$M" "$TMP/in/f"  0 && expect "/-Regel: Lesen im Pfad" 0 "$TMP/f_in"
fsprog f_aus "$M" "$TMP/aus/f" 0 && expect "/-Regel: Lesen ausserhalb verweigert trotz nacktem fs.write" 13 "$TMP/f_aus"
fsprog f_w   "$M" "$TMP/aus/f" 1 && expect "/-Regel: Schreiben ohne path: bleibt ueberall offen" 0 "$TMP/f_w"
fsprog f_fr  "fs.read, fs.write" "$TMP/aus/f" 0 && expect "/-Regel: ohne path: alles lesbar" 0 "$TMP/f_fr"

# --- udp.bind: eigener Port, getrennt von tcp.bind -------------------------
udpprog() { # name, capability, port, typ, ip-byte4
  cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
@capabilities([$2, system.exit])
fn main(): int64 {
  var sa: int64 := alloc(16);
  poke64(sa, 0); poke64(sa + 8, 0);
  poke8(sa, 2); poke8(sa + 2, $3 / 256); poke8(sa + 3, $3 % 256);
  poke8(sa + 4, 127); poke8(sa + 7, ${5:-1});
  var s: int64 := sys_socket(2, $4, 0);
  if s < 0 { return 0 - s; }
  var r: int64 := sys_bind(s, sa, 16);
  if r < 0 { return 0 - r; }
  return 0;
}
LYX
  comp "$1"
}
U=network.udp.bind
udpprog u_ok "$U(port: $B1)" $B1 2 && expect "udp.bind: erlaubter Port" 0 "$TMP/u_ok"
udpprog u_no "$U(port: $B1)" $B2 2 && expect "udp.bind: anderer Port verweigert" 13 "$TMP/u_no"
udpprog u_fr "$U" $B2 2 && expect "udp.bind ohne Argument" 0 "$TMP/u_fr"
udpprog u_h  "$U(host: \"127.0.0.1\")" $B2 2 2 && expect "udp.bind host: andere Adresse verweigert" 13 "$TMP/u_h"
BEIDE="network.tcp.bind(port: $B1), $U(port: $B2)"
udpprog tu1 "$BEIDE" $B2 1 && expect "TCP auf dem UDP-Port verweigert" 13 "$TMP/tu1"
udpprog tu2 "$BEIDE" $B1 2 && expect "UDP auf dem TCP-Port verweigert" 13 "$TMP/tu2"
udpprog tu3 "$BEIDE" $B1 1 && expect "TCP auf dem TCP-Port" 0 "$TMP/tu3"
udpprog tu4 "$BEIDE" $B2 2 && expect "UDP auf dem UDP-Port" 0 "$TMP/tu4"

# --- 6. Ohne Sandbox am Ziel wird jede Angabe gemeldet -----------------------
printf '@capabilities([fs.perm(path: "/tmp"), network.unix(port: 53), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/un.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/un.lyx" -o "$TMP/un" >"$TMP/un.log" 2>&1
[ "$(grep -c "NICHT durchgesetzt" "$TMP/un.log")" = 2 ] && ok "fs.perm(path:) und unix(port:) werden gemeldet" || nok "nicht durchsetzbare Angabe still"
"$LYXC" --std-path="$ROOT" --capabilities=compat "$TMP/c_ok.lyx" -o "$TMP/compat" >"$TMP/compat.log" 2>&1
grep -q "NICHT durchgesetzt" "$TMP/compat.log" && ok "compat: port: wird gemeldet" || nok "compat: port: still"

printf '@capabilities([fs.read(path: "/tmp"), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/fp.lyx"
for f in --capabilities=compat --target=arm64; do
  "$LYXC" --std-path="$ROOT" $f "$TMP/fp.lyx" -o "$TMP/fp" >"$TMP/fp.log" 2>&1
  grep -q "NICHT durchgesetzt" "$TMP/fp.log" && ok "fs path: ohne Sandbox gemeldet ($f)" || nok "fs path: still ($f)"
done
mkdir -p "$TMP/imp/d"
printf 'unit d.imp;\n@capabilities([network.tcp.connect(port: 443)])\npub fn Imp(): int64 { return 1; }\n' > "$TMP/imp/d/imp.lyx"
printf 'import d.imp;\n@capabilities([system.exit, network.tcp.connect])\nfn main(): int64 { return 0; }\n' > "$TMP/imp/m.lyx"
"$LYXC" --std-path="$ROOT" -I"$TMP/imp" "$TMP/imp/m.lyx" -o "$TMP/imp/m" >"$TMP/imp.log" 2>&1
grep -q "NICHT durchgesetzt" "$TMP/imp.log" && ok "port: in importierter Unit gemeldet" || nok "port: in importierter Unit still"
printf '@capabilities([process.exec(path: "/bin/true"), fs.exec, system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/fx.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/fx.lyx" -o "$TMP/fx" >"$TMP/fx.log" 2>&1
grep -q "fs.exec erlaubt execveat" "$TMP/fx.log" && ok "exec path: neben fs.exec gemeldet" || nok "exec path: neben fs.exec still"

echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
