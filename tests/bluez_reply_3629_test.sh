#!/usr/bin/env bash
# tests/bluez_reply_3629_test.sh -- #3629: D-Bus-Antwortleser (std.hardware.bluetooth_dbus).
#
# Gegen einen Roh-Fake (Python-Sockets, kein dbus-python): der Fake spricht den Auth- und
# Hello-Austausch und liefert pro GetManagedObjects-Aufruf ein Skript aus:
#   Aufruf 1: Antwort mit FREMDER reply_serial (99, 5 Byte Body), dann eine 5000-Byte-SIGNAL
#             (groesser als der Puffer 4096), dann die richtige Antwort (serial 4).
#             Erwartung: 24 (die richtige Antwort). Ohne Fix: 29 (fremde Antwort angenommen)
#             bzw. -1 mit zerrissenem Strom.
#   Aufruf 2: neun Aufrufe (METHOD_CALL) vor der Antwort. Der Stapel fasst 8 Eintraege;
#             der neunte macht den Aufruf LAUT fehlschlagen (-1), nicht still.
#   Aufruf 3: die Antwort, die Aufruf 2 liegen liess. Erwartung 24.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d /tmp/lyxrs.XXXXXX)"   # kurzer Pfad: Unix-Socket-Pfade sind auf 107 Byte begrenzt
FPID=""
aufraeumen() { [ -n "$FPID" ] && kill "$FPID" 2>/dev/null; rm -rf "$TMP"; }
trap aufraeumen EXIT

cat > "$TMP/fake.py" <<'PYEOF'
import os, socket, struct, sys
path = sys.argv[1]
def frame(mtype, serial, reply=None, body=b''):
    fields = b''
    if reply is not None:
        fields = b'\x05\x01u\x00' + struct.pack('<I', reply)   # Struct 8 Byte: Code, Sig, Wert
    hdr = struct.pack('<BBBBII', ord('l'), mtype, 0, 1, len(body), serial) + struct.pack('<I', len(fields))
    pad = (-(16 + len(fields))) % 8
    return hdr + fields + b'\x00' * pad + body
def recv_exact(c, n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: raise EOFError
        b += d
    return b
def recv_line(c):
    b = b''
    while not b.endswith(b'\r\n'):
        b += recv_exact(c, 1)
    return b
def recv_msg(c):
    h = recv_exact(c, 16)
    fl = struct.unpack('<I', h[12:16])[0]
    bl = struct.unpack('<I', h[4:8])[0]
    total = 16 + fl
    total += (-total) % 8
    rest = recv_exact(c, total - 16 + bl)
    return struct.unpack('<I', h[8:12])[0], h[1]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
if os.path.exists(path): os.unlink(path)
s.bind(path); s.listen(1)
c, _ = s.accept()
recv_line(c)                                      # \0AUTH EXTERNAL ...
c.sendall(b'OK 0123456789abcdef0123456789abcdef\r\n')
recv_line(c)                                      # BEGIN
serial, _t = recv_msg(c)                          # Hello
c.sendall(frame(2, 900, reply=serial, body=struct.pack('<I', 4) + b':1.1\x00'))
batches = [
    [frame(2, 50, reply=99, body=b'12345'), frame(4, 60, body=b'x' * 5000), frame(2, 51, reply=4)],
    [frame(1, 70 + i) for i in range(9)] + [frame(2, 52, reply=4)],
    [],
]
for b in batches:
    serial, _t = recv_msg(c)                      # GetManagedObjects (serial 4)
    for m in b:
        c.sendall(m)
c.close()
PYEOF
cat > "$TMP/probe.lyx" <<'L'
L
cp "$ROOT/tests/bluez_reply_3629_probe.lyx" "$TMP/probe.lyx"
if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/probe.lyx" -o "$TMP/probe" ) > "$TMP/bau.log" 2>&1; then
  no "Probe uebersetzt" "$(grep -m1 -i error "$TMP/bau.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
python3 -I "$TMP/fake.py" "$TMP/bus.sock" > "$TMP/fake.log" 2>&1 &
FPID=$!
for _ in $(seq 1 40); do [ -S "$TMP/bus.sock" ] && break; sleep 0.25; done
got="$(DBUS_SYSTEM_BUS_ADDRESS="unix:path=$TMP/bus.sock" timeout 60 "$TMP/probe" 2>&1)"; rc=$?
[ "$rc" -ge 128 ] && no "Absturz" "rc=$rc"
printf '%s\n' "$got" | grep -qx 'r1=24' && ok "Aufruf 1: fremde reply_serial verworfen, Oberfluss verworfen, Antwort 24" \
  || no "Aufruf 1" "$(printf '%s' "$got" | tr '\n' ' ') fake: $(tail -1 "$TMP/fake.log")"
printf '%s\n' "$got" | grep -qx 'r2=-1' && ok "Aufruf 2: neunter Stapeleintrag schlaegt laut fehl (-1)" \
  || no "Aufruf 2" "$(printf '%s' "$got" | tr '\n' ' ')"
printf '%s\n' "$got" | grep -qx 'r3=24' && ok "Aufruf 3: die liegengelassene Antwort kommt an (Strom intakt)" \
  || no "Aufruf 3" "$(printf '%s' "$got" | tr '\n' ' ')"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
