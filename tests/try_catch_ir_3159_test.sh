#!/bin/bash
# #3159 -- try/catch/finally auf den IR-Zielen (arm64, riscv64, wasm32,
# arm-cm4, esp32).
#
# Vorher: ir_lower wies try/catch fuer jedes IR-Ziel mit "noch nicht
# unterstuetzt" ab (#1281 war geschlossen, die Meldung zeigte ins Leere). Jetzt
# senkt ir_lower die Handler-Kette EINMAL ab (lowerTryStmt, Ausnahmemerker in
# ir_lower.lyx); alle IR-Ziele bekommen dieselbe Form.
#
# Gemessen wird die WIRKUNG und der WEG, nicht "uebersetzt":
#   x86-64 nativ      Referenz (der produktive Pfad, ohne ir_lower)
#   arm64, riscv64    qemu-user, Exit-Code = Rueckgabewert von main
#   wasm32            node, main-Wert -> Prozessstatus (wie wasm32_2121)
#   arm-cm4           qemu-system-arm (Semihosting), Zahl per PrintInt
#   esp32             tests/lib/xtensa_huelle.py + qemu-xtensa, Rueckgabewert
# Jeder Fall muss auf allen gemessenen Zielen dieselbe Zahl liefern. Die
# Gegenprobe "ohne throw laeuft der catch-Rumpf nicht" faengt den frueheren
# Defekt (catch-Rumpf lief immer, #1281).
#
# Vor dem Fix scheitern arm64, riscv64, wasm32, arm-cm4 und esp32 beim
# Uebersetzen (rot).

cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
_g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
HUELLE="$ROOT/tests/lib/xtensa_huelle.py"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
NODE="$(command -v node || command -v nodejs)"
QARM="$(command -v qemu-system-arm || true)"
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Wirt fuer wasm32: ruft die Export-Funktion auf, main-Wert -> Prozessstatus.
cat > "$TMP/wirt.mjs" <<'WIRT'
import fs from 'fs';
const [file, fn] = process.argv.slice(2);
const bytes = fs.readFileSync(file);
if (!WebAssembly.validate(bytes)) { console.error("VALIDATE-FEHLER"); process.exit(3); }
const inst = new WebAssembly.Instance(new WebAssembly.Module(bytes), {
  env: {
    write: () => 0,
    random: (p, n) => { globalThis.crypto.getRandomValues(new Uint8Array(inst.exports.memory.buffer, p, n)); return n; },
    exit: (c) => { process.exit(Number(c) & 0xFF); },
  },
});
const r = inst.exports[fn]();
process.exit(Number(BigInt(r) & 0xFFn));
WIRT

# Node reserviert fuer Wasm-Speicher viel virtuellen Adressraum: ein
# ulimit -v aus der Aufruferumgebung laesst die Instanz scheitern.
wasm_lauf() { (ulimit -v unlimited 2>/dev/null; "$NODE" "$TMP/wirt.mjs" "$1" main >/dev/null 2>&1); }

# Ein Fall: Name, Quelltext, erwarteter Wert (Exit-Code bzw. Ausgabe).
fall() {
  local name="$1" src="$2" erwartet="$3" hosted="${4:-}"
  printf '%s\n' "$src" > "$TMP/c.lyx"
  rm -f "$TMP/c_x86"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_x86" >/dev/null 2>&1; then
    no "$name [x86-64]" "uebersetzt nicht"; return
  fi
  timeout 20 "$TMP/c_x86" >/dev/null 2>&1; local rc_x86=$?
  if [ "$rc_x86" != "$erwartet" ]; then no "$name [x86-64]" "rc=$rc_x86 erwartet $erwartet"; return; fi
  ok "$name [x86-64] rc=$rc_x86"

  local tgt q rc msg
  for tgt in arm64 riscv64 wasm32; do
    rm -f "$TMP/c_$tgt"
    msg="$("$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/c.lyx" -o "$TMP/c_$tgt" 2>&1)"
    if [ ! -f "$TMP/c_$tgt" ]; then no "$name [$tgt]" "uebersetzt nicht: $(echo "$msg" | tail -1)"; continue; fi
    if [ "$tgt" = wasm32 ]; then
      if [ -z "$NODE" ]; then echo "SKIP $name [wasm32]: node fehlt"; continue; fi
      wasm_lauf "$TMP/c_wasm32"; rc=$?
    else
      q="$QEMU_ARM64"; [ "$tgt" = riscv64 ] && q="$QEMU_RISCV64"
      if [ -z "$q" ]; then echo "SKIP $name [$tgt]: qemu fehlt"; continue; fi
      timeout 20 "$q" "$TMP/c_$tgt" >/dev/null 2>&1; rc=$?
    fi
    if [ "$rc" = "$erwartet" ]; then ok "$name [$tgt] rc=$rc"
    else no "$name [$tgt]" "rc=$rc erwartet $erwartet"; fi
  done

  # `new` braucht einen Heap; die Bare-Metal-Ziele haben keinen (Angabe 4 =
  # "hosted": nur Ziele mit Betriebssystem bzw. Speicherverwaltung).
  if [ -n "$hosted" ]; then
    echo "SKIP $name [arm-cm4, esp32]: 'new' braucht einen Heap (kein Heap auf Bare-Metal)"
    return
  fi
  # arm-cm4: der Fall wird als Lauf() gerufen, main gibt seinen Wert per
  # PrintInt aus (Semihosting-Konsole).
  if [ -z "$QARM" ]; then echo "SKIP $name [arm-cm4]: qemu-system-arm fehlt"
  else
    { sed 's/^fn main()/fn Lauf()/' "$TMP/c.lyx"
      printf '%s\n' 'fn main(): int64 { PrintInt(Lauf()); PrintLn(""c); return 0; }'; } > "$TMP/cm.lyx"
    rm -f "$TMP/c_arm-cm4.elf"
    msg="$("$LYXC" --std-path="$ROOT" --target=arm-cm4 "$TMP/cm.lyx" -o "$TMP/c_arm-cm4.elf" 2>&1)"
    if [ ! -f "$TMP/c_arm-cm4.elf" ]; then no "$name [arm-cm4]" "uebersetzt nicht: $(echo "$msg" | tail -1)"
    else
      got="$(timeout 8 "$QARM" -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/c_arm-cm4.elf" </dev/null 2>&1 | tr -d '\r' | grep -vE 'terminating on signal|^qemu-system-arm:|^qemu:' | head -1)"
      if [ "$got" = "$erwartet" ]; then ok "$name [arm-cm4] Ausgabe=$got"
      else no "$name [arm-cm4]" "Ausgabe '$got' erwartet '$erwartet'"; fi
    fi
  fi

  # esp32: Rueckgabewert ueber die Xtensa-Huelle und qemu-xtensa.
  if [ -z "$QEMU_XTENSA" ]; then echo "SKIP $name [esp32]: qemu-xtensa fehlt"
  else
    rm -f "$TMP/c_esp32.bin"
    msg="$("$LYXC" --std-path="$ROOT" --target=esp32 "$TMP/c.lyx" -o "$TMP/c_esp32.bin" 2>&1)"
    if [ ! -f "$TMP/c_esp32.bin" ]; then no "$name [esp32]" "uebersetzt nicht: $(echo "$msg" | tail -1)"
    elif ! python3 "$HUELLE" "$TMP/c_esp32.bin" "$TMP/c_esp32.run" >/dev/null 2>&1; then no "$name [esp32]" "Huelle scheitert"
    else
      (cd "$TMP" && timeout 60 "$QEMU_XTENSA" "$TMP/c_esp32.run" >/dev/null 2>&1); rc=$?
      if [ "$rc" = "$erwartet" ]; then ok "$name [esp32] rc=$rc"
      else no "$name [esp32]" "rc=$rc erwartet $erwartet"; fi
    fi
  fi
}

# 1) Wurf wird gefangen: catch laeuft, Wert kommt zurueck.
fall "throw im try -> catch" 'fn main(): int64 {
  try { throw 7; } catch { return 1; }
  return 0;
}' 1

# 2) Gegenprobe: ohne throw laeuft der catch-Rumpf NICHT.
fall "ohne throw kein catch" 'fn main(): int64 {
  try { var a: int64 := 3; } catch { return 1; }
  return 0;
}' 0

# 3) Wurf aus einer Unterfunktion erreicht den Handler des Aufrufers.
fall "throw in Unterfunktion -> catch des Aufrufers" 'fn F(): int64 { throw 5; return 9; }
fn main(): int64 {
  try { var x: int64 := F(); return 2; } catch { return 3; }
  return 0;
}' 3

# 4) Aufruf ohne Wurf geht den Normalweg.
fall "Aufruf ohne Wurf bleibt im Normalweg" 'fn G(): int64 { return 4; }
fn main(): int64 {
  var x: int64 := 0;
  try { x := G(); } catch { return 3; }
  return x + 0;
}' 4

# 5) finally laeuft beim Wurf, bevor die Ausnahme weiterreicht; der aeussere
#    catch sieht den finally-Effekt (Weg, nicht nur Ergebnis).
fall "finally laeuft vor Weiterreichung" 'fn main(): int64 {
  var g: int64 := 0;
  try {
    try { throw 1; } finally { g := g + 10; }
  } catch { return g; }
  return 99;
}' 10

# 6) Zaehler der Handlerbetretungen: zwei Wuerfe, zwei catch-Laeufe.
fall "zwei Wuerfe, zwei catch-Laeufe" 'fn main(): int64 {
  var h: int64 := 0;
  try { throw 1; } catch { h := h + 1; }
  try { throw 2; } catch { h := h + 1; }
  return h;
}' 2

# 7) Geschachtelt: Wurf im inneren catch geht zum aeusseren.
fall "Wurf im catch -> aeusseres catch" 'fn main(): int64 {
  try { try { throw 1; } catch { throw 2; } } catch { return 5; }
  return 0;
}' 5

# 8) Gebundener Wert: catch (e: int64) liest den geworfenen Wert.
fall "catch (e: int64) bindet den Wert" 'fn main(): int64 {
  try { throw 42; } catch (e: int64) { return e; }
  return 0;
}' 42

# Ablehnung auf allen IR-Zielen (laut, mit #3159), x86 liefert den Wert.
# return/break aus einem try mit finally verlassen das finally -- auf dem IR-Weg
# nicht umgesetzt, also wird das benannt statt still uebersprungen.
loud() {
  local name="$1" src="$2" erwartet="$3"
  printf '%s\n' "$src" > "$TMP/l.lyx"
  rm -f "$TMP/l_x86"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/l.lyx" -o "$TMP/l_x86" >/dev/null 2>&1; then
    no "$name [x86-64]" "uebersetzt nicht"; return
  fi
  timeout 20 "$TMP/l_x86" >/dev/null 2>&1; local rc_x86=$?
  if [ "$rc_x86" = "$erwartet" ]; then ok "$name [x86-64] rc=$rc_x86"; else no "$name [x86-64]" "rc=$rc_x86 erwartet $erwartet"; fi
  for tgt in arm64 riscv64 wasm32 arm-cm4 esp32; do
    rm -f "$TMP/l_$tgt"
    msg="$("$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/l.lyx" -o "$TMP/l_$tgt" 2>&1)"
    if [ -f "$TMP/l_$tgt" ]; then no "$name [$tgt]" "uebersetzt, statt laut abzuweisen"
    elif echo "$msg" | grep -q "#3159"; then ok "$name [$tgt] laut abgewiesen (#3159)"
    else no "$name [$tgt]" "Meldung ohne #3159: $(echo "$msg" | tail -1)"; fi
  done
}

# Defers laufen auf dem Wurfweg (#1241 auf den IR-Zielen): g wird von der
# aufgeschobenen Anweisung vor dem catch gesetzt.
fall "defer laeuft beim Wurf vor dem catch" 'var g: int64 := 0;
fn F(): int64 { defer g := g + 10; throw 1; return 0; }
fn main(): int64 {
  try { var x: int64 := F(); return 2; } catch { return g; }
  return 0;
}' 10

# Der Name der catch-Variablen bleibt im catch-Rumpf: das aeussere e gilt danach.
fall "catch-Variable verdeckt den aeusseren Namen nicht" 'fn main(): int64 {
  var e: int64 := 5;
  try { throw 42; } catch (e: int64) { var z: int64 := e; }
  return e;
}' 5

# Wurf aus einer Methode (Aufruf ueber einen Empfaenger, nicht NK_CALL-Freifunktion).
fall "Methodenwurf erreicht den catch" 'type K = class { fn Werfe(): int64 { throw 4; return 0; } };
fn main(): int64 {
  var k: K := new K();
  try { var y: int64 := k.Werfe(); return 2; } catch { return 6; }
  return 0;
}' 6 hosted

loud "return im try mit finally" 'var g: int64 := 0;
fn main(): int64 {
  try { return 3; } finally { g := 1; }
  return g;
}' 3

loud "break im try mit finally" 'fn main(): int64 {
  var g: int64 := 0;
  while (1 == 1) { try { break; } finally { g := 7; } }
  return g;
}' 7

# 9) Unbehandelter Wurf in main: die Ausgabe davor kommt an, dann Abbruch mit 1.
#    esp32: laute Ablehnung mit #3159 (kein gepruefter Trap-Code auf xtensa).
printf '%s\n' 'fn main(): int64 {
  PrintInt(1); PrintLn(""c);
  throw 9;
  return 0;
}' > "$TMP/u.lyx"
rm -f "$TMP/u_x86"
"$LYXC" --std-path="$ROOT" "$TMP/u.lyx" -o "$TMP/u_x86" >/dev/null 2>&1
got="$(timeout 20 "$TMP/u_x86" 2>/dev/null)"; rc=$?
if [ "$rc" = 1 ] && [ "$got" = "1" ]; then ok "unbehandelter throw [x86-64] rc=1 Ausgabe=1"
else no "unbehandelter throw [x86-64]" "rc=$rc Ausgabe '$got'"; fi

for tgt in arm64 riscv64 wasm32 arm-cm4 esp32; do
  rm -f "$TMP/u_$tgt"
  "$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/u.lyx" -o "$TMP/u_$tgt" >"$TMP/u_$tgt.log" 2>&1
  case $tgt in
    esp32)
      if grep -q "#3159" "$TMP/u_$tgt.log"; then ok "unbehandelter throw [esp32] laut abgewiesen (#3159)"
      else no "unbehandelter throw [esp32]" "keine Meldung mit #3159: $(tail -1 "$TMP/u_$tgt.log")"; fi
      ;;
    wasm32)
      if [ ! -f "$TMP/u_wasm32" ]; then no "unbehandelter throw [wasm32]" "uebersetzt nicht"
      elif [ -z "$NODE" ]; then echo "SKIP unbehandelter throw [wasm32]: node fehlt"
      else
        wasm_lauf "$TMP/u_wasm32"; rc=$?
        if [ "$rc" = 1 ]; then ok "unbehandelter throw [wasm32] rc=1"; else no "unbehandelter throw [wasm32]" "rc=$rc erwartet 1"; fi
      fi
      ;;
    arm-cm4)
      if [ -z "$QARM" ]; then echo "SKIP unbehandelter throw [arm-cm4]: qemu-system-arm fehlt"
      elif [ ! -f "$TMP/u_arm-cm4" ]; then no "unbehandelter throw [arm-cm4]" "uebersetzt nicht"
      else
        got="$(timeout 8 "$QARM" -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/u_arm-cm4" </dev/null 2>&1 | tr -d '\r' | grep -vE 'terminating on signal|^qemu-system-arm:|^qemu:' | head -1)"
        if [ "$got" = "1" ]; then ok "unbehandelter throw [arm-cm4] Ausgabe=1"; else no "unbehandelter throw [arm-cm4]" "Ausgabe '$got' erwartet '1'"; fi
      fi
      ;;
    arm64|riscv64)
      q="$QEMU_ARM64"; [ "$tgt" = riscv64 ] && q="$QEMU_RISCV64"
      if [ ! -f "$TMP/u_$tgt" ]; then no "unbehandelter throw [$tgt]" "uebersetzt nicht"
      elif [ -z "$q" ]; then echo "SKIP unbehandelter throw [$tgt]: qemu fehlt"
      else
        got="$(timeout 20 "$q" "$TMP/u_$tgt" 2>/dev/null)"; rc=$?
        if [ "$rc" = 1 ] && [ "$got" = "1" ]; then ok "unbehandelter throw [$tgt] rc=1 Ausgabe=1"
        else no "unbehandelter throw [$tgt]" "rc=$rc Ausgabe '$got'"; fi
      fi
      ;;
  esac
done

echo "SUMME: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
