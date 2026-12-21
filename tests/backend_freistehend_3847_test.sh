#!/usr/bin/env bash
# tests/backend_freistehend_3847_test.sh -- #3847: drei stille Fehler der freistehenden
# 32-Bit-Backends (arm-cm4, esp32/xtensa), die ein Konstantenfeld wie die CRC-Tabelle
# (2 KiB) oder eine grosse Unit wie std.zlib aufgedeckt hat. Jede Probe misst den
# WERT am Lauf, nicht das Uebersetzen:
#  a) arm-cm4: eine Zeichenkette ueber ~2 KiB wurde mit abgeschnittener
#     Sprungweite (B T2: elf Bit Halbworte) uebersprungen -- falscher Wert, bei
#     256 Plaetzen ein Lockup beim Start;
#  b) arm-cm4/esp32: ueber 256 Funktionen verloren ihre Aufrufziele still
#     (funcAddrs fasste 256 Eintraege) -- der Aufruf lief ins Leere;
#  c) esp32: die Bytes eines Zeichenkettenliterals begannen nicht auf einer
#     4er-Grenze, ein peek32 darauf war ein Busfehler (SIGBUS).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
QARM="$(command -v qemu-system-arm || true)"

# lauf <name> <quelle> <erwartet>: arm-cm4 ueber Semihosting-Ausgabe, esp32 ueber den Exitcode
lauf() {
  local n="$1" soll="$3" got
  printf '%s\n' "$2" > "$TMP/$n.lyx"
  if (cd "$ROOT" && ulimit -v 8000000 && timeout 200 "$LYXC" --std-path="$ROOT" --target=arm-cm4 "$TMP/$n.lyx" -o "$TMP/$n.cm" >"$TMP/$n.cm.log" 2>&1); then
    if [ -z "$QARM" ]; then echo "SKIP arm-cm4 $n: qemu-system-arm fehlt"; else
      got="$(timeout 20 "$QARM" -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/$n.cm" 2>&1 </dev/null | tr -d '\r' | awk '/^qemu/ {exit} NF {print}' | tail -n1)"
      [ "$got" = "$soll" ] && ok "arm-cm4 $n: $got" || no "arm-cm4 $n" "'$got' erwartet '$soll'"
    fi
  else no "arm-cm4 $n" "uebersetzt nicht: $(grep -m1 -i error "$TMP/$n.cm.log")"; fi
  # esp32: Ergebnis ueber den Exitcode (kein Druck): die Quelle ohne PrintInt, Wert ist soll
  grep -v 'PrintInt\|import std.io' "$TMP/$n.lyx" > "$TMP/$n.e.lyx"
  if (cd "$ROOT" && ulimit -v 8000000 && timeout 200 "$LYXC" --std-path="$ROOT" --target=esp32 "$TMP/$n.e.lyx" -o "$TMP/$n.esp" >"$TMP/$n.esp.log" 2>&1); then
    if [ -z "$QEMU_XTENSA" ] || ! python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/$n.esp" "$TMP/$n.run" >/dev/null 2>&1; then echo "SKIP esp32 $n: Emulator fehlt"; else
      (cd "$TMP" && timeout 60 "$QEMU_XTENSA" "$TMP/$n.run" >/dev/null 2>&1); got=$?
      [ "$got" = "$soll" ] && ok "esp32 $n: rc $got" || no "esp32 $n" "rc $got erwartet $soll"
    fi
  else no "esp32 $n" "uebersetzt nicht: $(grep -m1 -i error "$TMP/$n.esp.log")"; fi
}

# a) 3000 Byte Zeichenkette: das letzte Zeichen und die Summe der Buchstaben
python3 -I - > "$TMP/lang.txt" <<'PY'
print("".join(chr(97 + (i * 7) % 26) for i in range(3000)))
PY
LANG_LIT="$(cat "$TMP/lang.txt")"
SUMME=$(python3 -I -c "print(sum(97 + (i * 7) % 26 for i in range(3000)) % 200)")
lauf lang "import std.io;
fn main(): int64 {
  var s: pchar := \"$LANG_LIT\"c;
  var i: int64 := 0;
  var sum: int64 := 0;
  while (i < 3000) { sum := sum + (s[i] as int64); i := i + 1; }
  var r: int64 := sum % 200;
  PrintInt(r); PrintLn(\"\"c);
  return r;
}" "$SUMME"

# b) 300 Funktionen, in Gruppen aufgerufen (flache Aufruftiefe: der Stapel
#    auf arm-cm4 hat 8 KiB); jede zaehlt um eins hoch, die Summe verraet ein
#    verlorenes Aufrufziel (300 % 200 = 100)
{
  echo "import std.io;"
  for i in $(seq 0 299); do echo "fn k$i(x: int64): int64 { return x + 1; }"; done
  for g in $(seq 0 29); do   # g<g>: zehn k-Aufrufe (auf esp32 begrenzt der Rahmen die Zahl der Zwischenwerte)
    echo "fn g$g(x: int64): int64 {"
    echo "  var r: int64 := x;"
    for i in $(seq $((g*10)) $((g*10+9))); do echo "  r := k$i(r);"; done
    echo "  return r;"
    echo "}"
  done
  for h in 0 1 2; do
    echo "fn h$h(x: int64): int64 {"
    echo "  var r: int64 := x;"
    for g in $(seq $((h*10)) $((h*10+9))); do echo "  r := g$g(r);"; done
    echo "  return r;"
    echo "}"
  done
  echo "fn main(): int64 {"
  echo "  var r: int64 := h0(0);"
  echo "  r := h1(r);"
  echo "  r := h2(r);"
  echo "  PrintInt(r % 200); PrintLn(\"\"c);"
  echo "  return r % 200;"
  echo "}"
} > "$TMP/kette.lyx"
lauf kette "$(cat "$TMP/kette.lyx")" 100

# c) Konstantenfeld hinter einem Literal ungerader Laenge: peek32 muss ausgerichtet lesen
lauf ausricht 'import std.io;
con T: [3]int64 := [0x11223344, 0x55667788, 0x0a0b0c0d];
fn main(): int64 {
  var s: pchar := "abcde"c;
  var p: int64 := (T as int64) + 16;
  var r: int64 := ((peek32(p + 8) & 0xFFFFFFFF) >> 16) & 0xFF;
  PrintInt(r); PrintLn(""c);
  return r;
}' 102

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
