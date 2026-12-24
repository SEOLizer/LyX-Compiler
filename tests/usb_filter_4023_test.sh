#!/usr/bin/env bash
# #4023 -- hardware.usb(vendor:/product:): je passendem Geraeteknoten eine
# Landlock-Regel statt ganz /dev/bus/usb; nur beim Start vorhandene Geraete.
# Zwei Messstellen: ein nachgebauter sysfs-/dev-Baum unter bwrap (ohne
# Hardware), und die echten Geraete des Rechners, wenn er welche hat.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

# Die eingebetteten Bytes muessen zur danebenstehenden Quelle passen.
if command -v as >/dev/null 2>&1; then
  sed -n 's#^//| \{0,1\}##p' src/security/usb_filter.lyx > "$TMP/u.s"
  as "$TMP/u.s" -o "$TMP/u.o" && objcopy -O binary -j .text "$TMP/u.o" "$TMP/u.bin"
  ist=$(od -An -v -tx1 "$TMP/u.bin" | tr -d ' \n')
  soll=$(sed -n 's/^  return "\([0-9a-f]*\)"c;$/\1/p' src/security/usb_filter.lyx)
  [ -n "$soll" ] && [ "$ist" = "$soll" ] && ok "Bytes = as(Quelle)" || nok "Bytes weichen von der Quelle ab"
else echo "SKIP Byte-Vergleich (as fehlt)"; fi

# hardware.usb allein erlaubt den Syscall open nicht (SIGSYS, eigener Defekt);
# die fs-Rechte mit path: bringen ihn mit, ohne /dev/bus/usb zu oeffnen.
FS='fs.read(path: "/sys"), fs.write(path: "/sys")'

# bau <name> <capabilities> <rumpf>
bau() {
  printf 'import std.alloc;\n@capabilities([%s, system.exit])\nfn offen(p: pchar, f: int64): int64 { var fd: int64 := sys_open(p, f, 0); if fd >= 0 { var c: int64 := sys_close(fd); return 1; } return 0; }\nfn main(): int64 {\n%s\n}\n' \
    "$FS, $2" "$3" > "$TMP/$1.lyx"
  "$LYXC" --std-path=. "$TMP/$1.lyx" -o "$TMP/$1" > "$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht: $(grep -i error "$TMP/$1.log" | head -1)"; return 1; }
}

# --- 1. nachgebauter Baum ------------------------------------------------
dev() { # minor vendor product
  mkdir -p "$TMP/char/189:$1"; echo "$2" > "$TMP/char/189:$1/idVendor"; echo "$3" > "$TMP/char/189:$1/idProduct"
  local d; d=$(printf '%s/bus/%03d' "$TMP" $(($1 / 128 + 1))); mkdir -p "$d"
  : > "$d/$(printf '%03d' $(($1 % 128 + 1)))"
}
dev 5 aaaa 0001; dev 130 bbbb 0002; dev 8000 aaaa 0003
im_baum() { bwrap --dev-bind / / --bind "$TMP/char" /sys/dev/char --bind "$TMP/bus" /dev/bus/usb "$@"; }

# Bit 0..2 = Knoten lesbar UND schreibbar, Bit 3 = Verzeichnis auflistbar
RUMPF='  var r: int64 := 0;
  if offen("/dev/bus/usb/001/006"c, 2) == 1 { r := r + 1; }
  if offen("/dev/bus/usb/002/003"c, 2) == 1 { r := r + 2; }
  if offen("/dev/bus/usb/063/065"c, 2) == 1 { r := r + 4; }
  if offen("/dev/bus/usb"c, 65536) == 1 { r := r + 8; }
  return r;'

fall() { # name, capabilities, erwartete Bitmaske
  bau "$1" "$2" "$RUMPF" || return
  im_baum "$TMP/$1" >/dev/null 2>&1; local rc=$?
  [ $rc -eq $3 ] && ok "$2 -> $3" || nok "$2: $rc statt $3"
}

if command -v bwrap >/dev/null 2>&1 && mkdir -p "$TMP/bus" && im_baum true 2>/dev/null; then
  fall v  'hardware.usb(vendor: 0xaaaa)' 13
  grep -q "vendor" "$TMP/v.log" && nok "vendor: faelschlich gemeldet" || ok "vendor: ohne Meldung"
  fall p  'hardware.usb(product: 2)' 10
  fall vp 'hardware.usb(vendor: 0xaaaa, product: 3)' 12
  fall no 'hardware.usb(vendor: 0x1234)' 8
  fall zw 'hardware.usb(product: 1), hardware.usb(product: 2)' 11
  fall al 'hardware.usb' 15
  fall gm 'hardware.usb, hardware.usb(vendor: 0xaaaa)' 15
  grep -q "NICHT durchgesetzt" "$TMP/gm.log" && ok "Vereinigung mit nacktem hardware.usb gemeldet" || nok "Vereinigung ohne Meldung"
  bau fr 'hardware.usb(vendor: 0xaaaa), fs.read' "$RUMPF" && { grep -q "NICHT vollstaendig" "$TMP/fr.log" && ok "nacktes fs.read gemeldet" || nok "nacktes fs.read ohne Meldung"; }

  FS='fs.read(path: "/dev"), fs.write(path: "/sys")'
  bau fd 'hardware.usb(vendor: 0xaaaa)' "$RUMPF" && { grep -q "ueber / oder /dev" "$TMP/fd.log" && ok "fs-path ueber /dev gemeldet" || nok "fs-path ueber /dev ohne Meldung"; }
  FS='fs.read(path: "/sys"), fs.write(path: "/sys")'

  # Spaeter gestecktes Geraet: Knoten entsteht NACH dem Start, bleibt gesperrt.
  bau hp 'hardware.usb(vendor: 0xaaaa)' '  var z: int64 := offen("/dev/bus/usb/001/006"c, 0);
  var n: int64 := sys_read(0, alloc(8), 1);   // wartet, bis der Test das Geraet "steckt"
  return z * 2 + offen("/dev/bus/usb/001/010"c, 0);'
  if [ -x "$TMP/hp" ]; then
    (sleep 2; dev 9 aaaa 0009; echo x) | im_baum "$TMP/hp" >/dev/null 2>&1; rc=$?
    [ -e "$TMP/bus/001/010" ] && [ $rc -eq 2 ] && ok "spaeter gestecktes Geraet bleibt gesperrt" || nok "Hotplug: rc $rc statt 2"
  fi
else echo "SKIP nachgebauter Baum (bwrap fehlt oder darf nicht) -- Wirkung NICHT gemessen"; fi

# --- 2. echte Geraete ----------------------------------------------------
passt=""; fremd=""; id=""
for d in /sys/bus/usb/devices/*; do
  [ -f "$d/idVendor" ] || continue
  k=$(printf '/dev/bus/usb/%03d/%03d' "$(cat "$d/busnum")" "$(cat "$d/devnum")")
  [ -r "$k" ] || continue
  v=$(cat "$d/idVendor")
  if [ -z "$id" ]; then id=$v; passt=$k; elif [ "$v" != "$id" ]; then fremd=$k; break; fi
done
if [ -n "$passt" ] && [ -n "$fremd" ]; then
  if bau echt "hardware.usb(vendor: 0x$id)" "  return offen(\"$passt\"c, 0) * 2 + offen(\"$fremd\"c, 0);"; then
    "$TMP/echt" >/dev/null 2>&1; rc=$?
    [ $rc -eq 2 ] && ok "echt: $id offen, fremder Hersteller gesperrt" || nok "echt: rc $rc statt 2 ($passt, $fremd)"
  fi
else echo "SKIP echte Geraete (keine zwei Hersteller lesbar)"; fi

# Bereichsfehler ist laut
printf '@capabilities([hardware.usb(vendor: 70000), system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/b.lyx"
"$LYXC" --std-path=. "$TMP/b.lyx" -o "$TMP/b" >"$TMP/b.log" 2>&1
[ ! -f "$TMP/b" ] && grep -q "0..65535" "$TMP/b.log" && ok "vendor: 70000 abgewiesen" || nok "vendor: 70000 angenommen"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
