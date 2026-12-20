#!/usr/bin/env bash
# tests/macos_arm64_syscall_3600_test.sh — #3600: macos-arm64 erzeugte bei Syscall-Builtins
# (sys_dup3 u.a.) still den LINUX-Befehl svc #0 mit Linux-Nummer in x8; der Kern eines Macs
# fuehrt dabei ein fremdes BSD-Ziel aus. Jetzt bricht jeder solche Syscall-Befehl im Erzeugnis
# laut mit brk #0x3600 ab (Warnung beim Bau). Gemessen am ERZEUGNIS (Befehlswoerter der
# Code-Sektion), nicht an der Meldung allein. Beide Seiten: ein Programm mit Syscall bekommt
# brk und keinen svc #0; ein Programm ohne Syscall bekommt keinen Abbruch; linux arm64 behaelt
# svc #0 (Gegenprobe, dass der Zaehler wirklich die Befehle sieht). Der Ausgang des Mach-O-Einstiegs
# (svc #0x80 mit BSD-Exit) bleibt unveraendert.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/sys.lyx" <<'E'
unit main;
fn main(): int64 { var r: int64 := sys_dup3(1, 5, 0); PrintInt(r); return 0; }
E
cat > "$TMP/nosys.lyx" <<'E'
unit main;
fn main(): int64 { var a: int64 := 3; return a + 4; }
E

# zaehlt in der Code-Sektion (Datei-Offset ab 0x4000 bei Mach-O, ab 0 sonst reicht: Ganzsuche)
zaehl() { python3 -I - "$1" <<'PY'
import sys, struct
d = open(sys.argv[1], 'rb').read()
w = [struct.unpack_from('<I', d, i)[0] for i in range(0, len(d) - 3, 4)]
print(w.count(0xD4000001), w.count(0xD426C000))   # svc #0, brk #0x3600
PY
}

"$LYXC" --target=macos-arm64 --std-path="$ROOT" "$TMP/sys.lyx" -o "$TMP/mac_sys" >"$TMP/mac_sys.log" 2>&1
rc1=$?
read svc1 brk1 < <(zaehl "$TMP/mac_sys")
if [ "$rc1" = 0 ] && [ "$svc1" = 0 ] && [ "$brk1" -ge 1 ]; then
  ok "macos-arm64 sys_dup3: kein Linux-svc im Erzeugnis, brk #0x3600 an jedem Syscall-Befehl"
else
  bad "macos-arm64 sys_dup3: rc=$rc1 svc#0=$svc1 brk=$brk1 (erwartet rc 0, svc 0, brk >= 1)"
fi
grep -q "warning: macos-arm64: Syscalls haben noch keine BSD-Umsetzung" "$TMP/mac_sys.log" \
  && ok "macos-arm64 sys_dup3: Warnung beim Bau" || bad "macos-arm64 sys_dup3: keine Warnung beim Bau"

"$LYXC" --target=macos-arm64 --std-path="$ROOT" "$TMP/nosys.lyx" -o "$TMP/mac_nosys" >"$TMP/mac_nosys.log" 2>&1
read svc2 brk2 < <(zaehl "$TMP/mac_nosys")
if [ "$?" = 0 ] && [ "$brk2" = 0 ] && ! grep -q "BSD-Umsetzung" "$TMP/mac_nosys.log"; then
  ok "macos-arm64 ohne Syscall: kein brk, keine Warnung"
else
  bad "macos-arm64 ohne Syscall: brk=$brk2, Log: $(head -c 200 "$TMP/mac_nosys.log")"
fi

"$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/sys.lyx" -o "$TMP/lin_sys" >"$TMP/lin_sys.log" 2>&1
read svc3 brk3 < <(zaehl "$TMP/lin_sys")
if [ "$svc3" -ge 1 ] && [ "$brk3" = 0 ]; then
  ok "linux arm64 (Gegenprobe): svc #0 bleibt, kein brk"
else
  bad "linux arm64: svc#0=$svc3 brk=$brk3 (erwartet svc >= 1, brk 0)"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
