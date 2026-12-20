#!/usr/bin/env bash
# tests/ble_bluez_fake_test.sh — #3347: std.hardware.bluetooth gegen einen
# EIGENEN Bus und einen Fake-BlueZ (dbus-python). Geprueft wird die Wirkung am
# Gegenuber, nicht der Rueckgabewert der Lyx-Funktion allein:
#
#   - BleAdvertisementUnregister sendet UnregisterAdvertisement(o) mit
#     "/com/lyx/adv"; der Fake entfernt die Werbung aus seinem Objektbaum.
#     Vorher wurde nichts gesendet und 0 gemeldet.
#   - GATT-Server: zwei Charakteristiken mit verschiedenen Werten. ReadValue
#     auf char0/char1 liefert den jeweils eigenen Wert, WriteValue auf char1
#     aendert char0 nicht, ein unbekannter Pfad wird mit einem D-Bus-Fehler
#     beantwortet (kein Fallback auf char0).
#
# Der Bus laeuft unter DBUS_SYSTEM_BUS_ADDRESS (honoriert seit #3347), auf dem
# echten Systembus wird nichts gesendet. Fehlt dbus-daemon oder dbus-python,
# ist das ROT ("NICHT gemessen"), nicht gruen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
ulimit -c 0
TMP="$(mktemp -d /tmp/lyxble.XXXXXX)"   # kurzer Pfad: Unix-Socket-Pfade sind auf 107 Byte begrenzt
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
BPID=""; SPID=""
aufraeumen() {
  # #3645: Bei Fehlschlag das Protokoll des Fakes ins Testprotokoll, auf jedem Austrittspfad
  # (auch "Fake startet nicht" und Absturz). Der Exitcode des Fakes steht vor dem Kill fest.
  if [ "$FAIL" -ne 0 ] && [ -f "$TMP/fake.out" ]; then
    echo "--- fake.out (Fake-BlueZ, Ausgabe und Abbruchgrund):"
    sed 's/^/    /' "$TMP/fake.out" | tail -80
    if [ -n "$SPID" ] && kill -0 "$SPID" 2>/dev/null; then echo "    Fake laeuft noch"
    elif [ -n "$SPID" ]; then wait "$SPID" 2>/dev/null; echo "    Fake beendet, rc=$?"; fi
  fi
  [ -n "$SPID" ] && kill "$SPID" 2>/dev/null
  [ -n "$BPID" ] && kill "$BPID" 2>/dev/null
  rm -rf "$TMP"
}
trap aufraeumen EXIT

if ! command -v dbus-daemon >/dev/null 2>&1 || ! python3 -c 'import dbus, dbus.service, dbus.mainloop.glib' 2>/dev/null; then
  nok "dbus-daemon oder python3-dbus fehlt — die BlueZ-Faelle wurden NICHT gemessen"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

cat > "$TMP/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=$TMP/bus.sock</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow receive_sender="*"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF
dbus-daemon --config-file="$TMP/bus.conf" --nofork --nopidfile >"$TMP/bus.log" 2>&1 &
BPID=$!
for _ in $(seq 1 40); do [ -S "$TMP/bus.sock" ] && break; sleep 0.25; done
if [ ! -S "$TMP/bus.sock" ]; then
  nok "dbus-daemon startet nicht: $(tail -1 "$TMP/bus.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ADDR="unix:path=$TMP/bus.sock"
ok "eigener Bus $ADDR"

cat > "$TMP/fake_bluez.py" <<'PYEOF'
# Fake-BlueZ auf dem eigenen Bus. Protokolliert jeden Aufruf in LOG und fuehrt die
# Werbeliste. Nach RegisterApplication spielt ein Client-Thread die GATT-Aufrufe
# gegen den Lyx-Server (Absender = dessen eindeutiger Name) und schreibt die Antworten.
import os, sys, threading
import dbus, dbus.service, dbus.bus, dbus.exceptions
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

ADDR, LOG = sys.argv[1], sys.argv[2]
DBusGMainLoop(set_as_default=True)
ADV = set()

def log(line):
    with open(LOG, "a") as f:
        f.write(line + "\n")

def gatt_client(sender):
    c = dbus.bus.BusConnection(ADDR)
    cha = "org.bluez.GattCharacteristic1"
    opts = dbus.Dictionary({}, signature="sv")
    def read(path):
        v = c.call_blocking(sender, path, cha, "ReadValue", "a{sv}", (opts,), timeout=10)
        return "".join("%02x" % int(b) for b in v)
    try:
        log("R0 " + read("/com/lyx/gatt/service0/char0"))
        log("R1 " + read("/com/lyx/gatt/service0/char1"))
        val = dbus.Array([0x58, 0x59], signature="y")
        c.call_blocking(sender, "/com/lyx/gatt/service0/char1", cha, "WriteValue", "aya{sv}", (val, opts), timeout=10)
        log("W1 ok")
        log("R1b " + read("/com/lyx/gatt/service0/char1"))
        log("R0b " + read("/com/lyx/gatt/service0/char0"))
        try:
            c.call_blocking(sender, "/com/lyx/gatt/service0/char9", cha, "ReadValue", "a{sv}", (opts,), timeout=10)
            log("R9 kein Fehler")
        except dbus.exceptions.DBusException as e:
            log("R9 " + e.get_dbus_name())
    except Exception as e:
        log("CLIENT-FEHLER " + str(e))
    log("DONE")
    sys.stdout.flush()
    os._exit(0)

def stoer(conn, ziel):
    # Unicast-Signal an den Lyx-Absender VOR der Antwort: so kommt es im Strom vor der Antwort an
    # (#3622). Ein Client, der die erste Nachricht als Antwort liest, liest dann das Signal.
    m = dbus.lowlevel.SignalMessage("/org/bluez/hci0", "org.freedesktop.DBus.Properties", "PropertiesChanged")
    m.set_destination(ziel)
    m.append("org.bluez.Adapter1", dbus.Dictionary({}, signature="sv"), dbus.Array([], signature="s"),
             signature="sa{sv}as")
    conn.send_message(m)

class Bluez(dbus.service.Object):
    @dbus.service.method("org.bluez.LEAdvertisingManager1", in_signature="oa{sv}", sender_keyword="sender")
    def RegisterAdvertisement(self, path, opts, sender=None):
        ADV.add(str(path))
        stoer(self.connection, sender)
        log("ADV_REG %s" % path)

    @dbus.service.method("org.bluez.LEAdvertisingManager1", in_signature="o")
    def UnregisterAdvertisement(self, path):
        ADV.discard(str(path))
        log("ADV_UNREG %s remaining=%d" % (path, len(ADV)))

    # Antwort verzoegert (300 ms): der Client schickt seine Aufrufe, waehrend Lyx noch auf die
    # Antwort wartet. Ohne Stapel gingen sie dann verloren (#3622, deterministisch).
    @dbus.service.method("org.bluez.GattManager1", in_signature="oa{sv}", sender_keyword="sender",
                         async_callbacks=("reply_handler", "error_handler"))
    def RegisterApplication(self, path, opts, reply_handler, error_handler, sender=None):
        log("GATT_REG %s" % path)
        stoer(self.connection, sender)
        threading.Thread(target=gatt_client, args=(sender,), daemon=True).start()
        GLib.timeout_add(300, lambda: (reply_handler(), False)[1])

bus = dbus.bus.BusConnection(ADDR, mainloop=None)
name = dbus.service.BusName("org.bluez", bus=bus)
Bluez(bus, "/org/bluez/hci0")
log("BEREIT")
GLib.MainLoop().run()
PYEOF

rm -f "$TMP/fake.log"
# #3645: PYTHONFAULTHANDLER druckt bei SIGABRT/SIGSEGV den Python-Stack nach fake.out (der
# Abbruch aus dem Lauf des Parallelbestands war dort nicht zu erkennen).
PYTHONFAULTHANDLER=1 python3 "$TMP/fake_bluez.py" "$ADDR" "$TMP/fake.log" >"$TMP/fake.out" 2>&1 &
SPID=$!
for _ in $(seq 1 40); do grep -q BEREIT "$TMP/fake.log" 2>/dev/null && break; sleep 0.25; done
if ! grep -q BEREIT "$TMP/fake.log" 2>/dev/null; then
  nok "Fake-BlueZ startet nicht: $(tail -1 "$TMP/fake.out")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

cat > "$TMP/b.lyx" <<EOF
import std.io;
import std.alloc;
import std.hardware.bluetooth_dbus;
import std.hardware.bluetooth_ext;
import std.hardware.bluetooth_gatts;
fn main(): int64 {
  var fd: int64 := BlueZOpenConnection();
  if (fd < 0) { PrintLn("open=fail"); return 1; }
  var ap: int64 := "/org/bluez/hci0"c as int64;
  var cfg: int64 := alloc(BLE_ADV_CONFIG_SIZE);
  PrintStr("reg="); PrintLn(IntToStr(BleAdvertisementRegister(fd, ap, 15, cfg)));
  PrintStr("unreg="); PrintLn(IntToStr(BleAdvertisementUnregister(fd, ap, 15)));
  var defs: int64 := alloc(GATTS_CHAR_DEF_SIZE * 2);
  var v0: int64 := alloc(4);
  var v1: int64 := alloc(4);
  var i: int64 := 0;
  while (i < 4) { poke8(v0 + i, 65); poke8(v1 + i, 66); i += 1; }
  GattsCharDefSetValue(defs, 0, v0, 4);
  GattsCharDefSetValue(defs, 1, v1, 4);
  PrintStr("gatt="); PrintLn(IntToStr(GattServerRegister(fd, ap, 15)));
  var k: int64 := 0;
  while (k < 6) {
    PrintStr("h="); PrintLn(IntToStr(GattServerHandleNext(fd, 6159, defs, 2)));
    k += 1;
  }
  PrintLn("ende");
  return 0;
}
EOF

if ! ( ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/b.lyx" -o "$TMP/b" ) >"$TMP/bau.log" 2>&1; then
  nok "uebersetzt nicht: $(grep -m1 -i error "$TMP/bau.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
got="$(DBUS_SYSTEM_BUS_ADDRESS="$ADDR" timeout 60 "$TMP/b" 2>&1)"; rc=$?
[ "$rc" -ge 128 ] && { nok "Absturz rc=$rc"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
for _ in $(seq 1 40); do grep -q '^DONE' "$TMP/fake.log" 2>/dev/null && break; sleep 0.25; done
log="$(cat "$TMP/fake.log" 2>/dev/null)"

# 1) Werbung: registriert, dann vom Fake entfernt
printf '%s\n' "$log" | grep -q '^ADV_UNREG /com/lyx/adv remaining=0$' && printf '%s\n' "$got" | grep -q '^reg=0$' \
  && printf '%s\n' "$got" | grep -q '^unreg=0$' \
  && ok "BleAdvertisementUnregister: UnregisterAdvertisement kommt an, Werbung aus dem Baum entfernt, Ruckgabe 0" \
  || nok "BleAdvertisementUnregister: Fake-Log [$(printf '%s' "$log" | grep ADV | tr '\n' ' ')], Lyx [$(printf '%s' "$got" | grep unreg=)]"

# 2) GATT: jede Charakteristik liefert ihren eigenen Wert
printf '%s\n' "$log" | grep -q '^R0 41414141$' && printf '%s\n' "$log" | grep -q '^R1 42424242$' \
  && ok "GATT ReadValue: char0 liefert AAAA, char1 liefert BBBB (nicht immer char0)" \
  || nok "GATT ReadValue: [$(printf '%s' "$log" | grep '^R[01] ' | tr '\n' ' ')]"

# 3) Schreiben auf char1 aendert char0 nicht
printf '%s\n' "$log" | grep -q '^W1 ok$' && printf '%s\n' "$log" | grep -q '^R1b 5859$' \
  && printf '%s\n' "$log" | grep -q '^R0b 41414141$' \
  && ok "GATT WriteValue auf char1: char1 hat XY, char0 bleibt AAAA" \
  || nok "GATT WriteValue: [$(printf '%s' "$log" | grep -E '^(W1|R1b|R0b) ' | tr '\n' ' ')]"

# 4) Unbekannter Pfad: D-Bus-Fehler, kein Ersatzwert, Lyx meldet -1
printf '%s\n' "$log" | grep -q '^R9 org.freedesktop.DBus.Error.UnknownObject$' \
  && ok "GATT unbekannte Charakteristik (char9): Fehlerantwort UnknownObject" \
  || nok "GATT char9: [$(printf '%s' "$log" | grep '^R9')]"
printf '%s\n' "$got" | grep -q '^gatt=0$' && printf '%s\n' "$got" | grep -q '^h=1$' && [ "$(printf '%s\n' "$got" | grep -c '^h=1$')" -eq 4 ] \
  && printf '%s\n' "$got" | grep -q '^h=2$' && printf '%s\n' "$got" | grep -q '^h=-1$' \
  && ok "GATT-Ruckgaben je Aufruf: Read 1, Write 2, unbekannt -1" \
  || nok "GATT-Ruckgaben: [$(printf '%s' "$got" | tr '\n' ' ')]"

printf '%s\n' "$log" | grep -q '^CLIENT-FEHLER' && nok "Client-Fehler: $(printf '%s' "$log" | grep CLIENT-FEHLER)"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
