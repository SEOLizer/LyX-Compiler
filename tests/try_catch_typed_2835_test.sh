#!/usr/bin/env bash
# tests/try_catch_typed_2835_test.sh -- #2835: mehrere catch-Klauseln mit
# Typfilter ueber die Typkennung des geworfenen Werts.
#
# Vorher: sema wies mehrere catch-Klauseln ab, weil der Wurf keine Typkennung
# trug; der IR-Weg wies jede typisierte Klausel ausser int64 ab.
#
# Gemessen wird der WEG und die WIRKUNG, nicht nur der Rueckgabewert: jede
# Klausel zaehlt ihren eigenen Lauf in einer Zaehlervariable, so faellt auf,
# wenn eine NICHT passende Klausel mitlaeuft. Ziele: x86-64 (Referenz),
# arm64 und riscv64 unter qemu-user (derselbe IR-Weg). Rueckgabewerte bleiben
# in 0..255.
#
# Struct-Typen und Wuerfe ohne bestimmbaren Typ werden laut abgewiesen; das
# ist Teil der Pruefung (Ablehnungen).

cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
_g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Wirt fuer wasm32: ruft main, Rueckgabewert -> Prozessstatus (wie #3159).
cat > "$TMP/wirt.mjs" <<'WIRT'
import fs from 'fs';
const [file, fn] = process.argv.slice(2);
const bytes = fs.readFileSync(file);
const inst = new WebAssembly.Instance(new WebAssembly.Module(bytes), {
  env: { write: () => 0, random: (p, n) => { globalThis.crypto.getRandomValues(new Uint8Array(inst.exports.memory.buffer, p, n)); return n; }, exit: (c) => { process.exit(Number(c) & 0xFF); } },
});
const r = inst.exports[fn]();
process.exit(Number(BigInt(r) & 0xFFn));
WIRT
NODE="$(command -v node || command -v nodejs)"
QARM="$(command -v qemu-system-arm || true)"
HUELLE="$ROOT/tests/lib/xtensa_huelle.py"

# Ein Fall: Name, Quelltext, erwarteter Rueckgabewert (= Exit-Code), optional
# ESP32=laut: auf esp32 muss die Uebersetzung laut mit #3159 abbrechen. Das ist
# der Fall, wenn ein Typfilter ohne Auffangklausel einen unbehandelten Wurf bis
# main erlaubt -- xtensa hat dafuer keinen gepruegten Trap (#3159).
# Struct-Faelle (5. Argument "struct"): arm-cm4 und esp32 haben keinen Allokator
# (freistehend), die Nutzlast braucht einen -- dort muss die Uebersetzung laut
# mit "freistehenden Ziel" abbrechen (eine Struct-Variable scheitert dort schon
# vor Stufe B). lyxos baut; sein lokaler Lader stuerzt bei allokierenden
# Builtins ab (CLAUDE.md), gemessen wird der gemeinsame IR-Weg auf arm64/riscv64.
fall() {
  local name="$1" src="$2" erwartet="$3" esp="${4:-}" struktur="${5:-}"
  printf '%s\n' "$src" > "$TMP/c.lyx"
  if [ "$struktur" = struct ]; then
    local m
    for t in arm-cm4 esp32; do
      m="$("$LYXC" --std-path="$ROOT" --target=$t "$TMP/c.lyx" -o "$TMP/c_frei.bin" 2>&1)"
      if [ -f "$TMP/c_frei.bin" ]; then no "$name [$t]" "uebersetzt, obwohl das Ziel keinen Allokator hat"
      elif echo "$m" | grep -q "freistehenden Ziel"; then ok "$name [$t] laut abgewiesen (kein Allokator)"
      else no "$name [$t]" "ohne Meldung 'freistehenden Ziel'"; fi
      rm -f "$TMP/c_frei.bin"
    done
  fi
  rm -f "$TMP/c_x86"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_x86" >/dev/null 2>&1; then
    no "$name [x86-64]" "uebersetzt nicht"; return
  fi
  timeout 20 "$TMP/c_x86" >/dev/null 2>&1; local rc=$?
  if [ "$rc" != "$erwartet" ]; then no "$name [x86-64]" "rc=$rc erwartet $erwartet"; return; fi
  ok "$name [x86-64] rc=$rc"
  local tgt q
  for tgt in arm64 riscv64; do
    rm -f "$TMP/c_$tgt"
    "$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/c.lyx" -o "$TMP/c_$tgt" >/dev/null 2>&1
    if [ ! -f "$TMP/c_$tgt" ]; then no "$name [$tgt]" "uebersetzt nicht"; continue; fi
    q="$QEMU_ARM64"; [ "$tgt" = riscv64 ] && q="$QEMU_RISCV64"
    if [ -z "$q" ]; then echo "SKIP $name [$tgt]: qemu fehlt"; continue; fi
    timeout 20 "$q" "$TMP/c_$tgt" >/dev/null 2>&1; rc=$?
    if [ "$rc" = "$erwartet" ]; then ok "$name [$tgt] rc=$rc"
    else no "$name [$tgt]" "rc=$rc erwartet $erwartet"; fi
  done

  # wasm32 (node): Rueckgabewert von main -> Prozessstatus.
  if [ -z "$NODE" ]; then echo "SKIP $name [wasm32]: node fehlt"
  else
    rm -f "$TMP/c_wasm32"
    "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/c.lyx" -o "$TMP/c_wasm32" >/dev/null 2>&1
    if [ ! -f "$TMP/c_wasm32" ]; then no "$name [wasm32]" "uebersetzt nicht"
    else (ulimit -v unlimited 2>/dev/null; "$NODE" "$TMP/wirt.mjs" "$TMP/c_wasm32" main >/dev/null 2>&1); rc=$?
      if [ "$rc" = "$erwartet" ]; then ok "$name [wasm32] rc=$rc"; else no "$name [wasm32]" "rc=$rc erwartet $erwartet"; fi
    fi
  fi

  if [ "$struktur" != struct ]; then
  # arm-cm4 (qemu-system-arm): der Fall als Lauf() gerufen, main gibt PrintInt aus.
  # Ein unbehandelter Wurf (erwartet 1) bricht vor der Ausgabe ab; bkpt meldet sich (#4125).
  if [ -z "$QARM" ]; then echo "SKIP $name [arm-cm4]: qemu-system-arm fehlt"
  else
    { sed 's/^fn main()/fn Lauf()/' "$TMP/c.lyx"
      printf '%s\n' 'fn main(): int64 { PrintInt(Lauf()); PrintLn(""c); return 0; }'; } > "$TMP/cm.lyx"
    rm -f "$TMP/c_cm.elf"
    "$LYXC" --std-path="$ROOT" --target=arm-cm4 "$TMP/cm.lyx" -o "$TMP/c_cm.elf" >/dev/null 2>&1
    if [ ! -f "$TMP/c_cm.elf" ]; then no "$name [arm-cm4]" "uebersetzt nicht"
    else
      got="$(timeout 8 "$QARM" -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/c_cm.elf" </dev/null 2>&1 | tr -d '\r' | grep -vE 'terminating on signal|^qemu-system-arm:|^qemu:' | head -1)"
      if [ "$erwartet" = 1 ]; then
        if [ "$got" = "error: arm-cm: HardFault" ]; then ok "$name [arm-cm4] bricht ab"; else no "$name [arm-cm4]" "Ausgabe '$got' trotz Abbruch"; fi
      elif [ "$got" = "$erwartet" ]; then ok "$name [arm-cm4] Ausgabe=$got"
      else no "$name [arm-cm4]" "Ausgabe '$got' erwartet '$erwartet'"; fi
    fi
  fi

  fi
  # lyxos (lbf_run, wie exception_unwind): der Exit-Code des Abbilds.
  rm -f "$TMP/c_lyxos"
  if [ "$struktur" = struct ]; then
    if "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/c.lyx" -o "$TMP/c_lyxos" >/dev/null 2>&1 && [ -f "$TMP/c_lyxos" ]; then ok "$name [lyxos] baut (Lauf: Lader-Grenze, gemessen auf arm64/riscv64)"
    else no "$name [lyxos]" "uebersetzt nicht"; fi
  elif "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/c.lyx" -o "$TMP/c_lyxos" >/dev/null 2>&1; then
    printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/c_lyxos"c); return 111; }' "$TMP" > "$TMP/lr.lyx"
    "$LYXC" --std-path="$ROOT" "$TMP/lr.lyx" -o "$TMP/lr" >/dev/null 2>&1
    timeout 20 "$TMP/lr" >/dev/null 2>&1; rc=$?
    if [ "$rc" = "$erwartet" ]; then ok "$name [lyxos] rc=$rc"; else no "$name [lyxos]" "rc=$rc erwartet $erwartet"; fi
  else no "$name [lyxos]" "uebersetzt nicht"; fi

  if [ "$struktur" != struct ]; then
  # esp32: unbehandelter Wurf wird laut abgewiesen (#3159); sonst Rueckgabewert
  # ueber die Xtensa-Huelle und qemu-xtensa.
  rm -f "$TMP/c_esp32.bin"
  if [ "$esp" = laut ]; then
    msg="$("$LYXC" --std-path="$ROOT" --target=esp32 "$TMP/c.lyx" -o "$TMP/c_esp32.bin" 2>&1)"
    if [ -f "$TMP/c_esp32.bin" ]; then no "$name [esp32]" "uebersetzt, obwohl ein Wurf unbehandelt bleiben kann"
    elif echo "$msg" | grep -q "#3159"; then ok "$name [esp32] laut abgewiesen (#3159)"
    else no "$name [esp32]" "ohne Meldung #3159: $(echo "$msg" | tail -1)"; fi
  elif [ -z "$QEMU_XTENSA" ]; then echo "SKIP $name [esp32]: qemu-xtensa fehlt"
  else
    rm -f "$TMP/c_esp32.bin"
    "$LYXC" --std-path="$ROOT" --target=esp32 "$TMP/c.lyx" -o "$TMP/c_esp32.bin" >/dev/null 2>&1
    if [ ! -f "$TMP/c_esp32.bin" ]; then no "$name [esp32]" "uebersetzt nicht"
    elif ! python3 "$HUELLE" "$TMP/c_esp32.bin" "$TMP/c_esp32.run" >/dev/null 2>&1; then no "$name [esp32]" "Huelle scheitert"
    else
      (cd "$TMP" && timeout 60 "$QEMU_XTENSA" "$TMP/c_esp32.run" >/dev/null 2>&1); rc=$?
      if [ "$rc" = "$erwartet" ]; then ok "$name [esp32] rc=$rc"; else no "$name [esp32]" "rc=$rc erwartet $erwartet"; fi
    fi
  fi
  fi
}

# Eine Ablehnung: der Compiler meldet Meldungsteil und erzeugt kein Programm.
fails() { # name, quelltext, erwarteter Meldungsteil
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c_rej"
  local msg; msg="$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_rej" 2>&1)"
  if [ -f "$TMP/c_rej" ]; then no "$1" "uebersetzt, statt zu melden"; return; fi
  case "$msg" in
    *"$3"*) ok "$1" ;;
    *) no "$1" "Meldung ohne '$3': $(echo "$msg" | tail -1)" ;;
  esac
}

# 1) Auswahl nach Typ: die passende Klausel laeuft, unabhaengig von der Reihenfolge.
fall "int64-Wurf nimmt die int64-Klausel (vor ihr eine pchar-Klausel)" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 1; } catch (a: pchar) { r := 10; } catch (b: int64) { r := 20; }
  return r;
}' 20 laut

fall "pchar-Wurf nimmt die pchar-Klausel (vor ihr eine int64-Klausel)" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw "x"c; } catch (a: int64) { r := 20; } catch (b: pchar) { r := 10; }
  return r;
}' 10 laut

# 2) Wegtest: jede Klausel zaehlt ihren eigenen Lauf. Nur die passende zaehlt.
fall "nur die passende Klausel laeuft (Zaehler je Klausel)" 'fn main(): int64 {
  var a: int64 := 0; var b: int64 := 0; var c: int64 := 0;
  try { throw 1; } catch (x: pchar) { a := a + 1; } catch (y: int64) { b := b + 1; } catch { c := c + 1; }
  return a * 100 + b * 10 + c;
}' 10

# 3) Die Klausel ohne Typ faengt, was keine typisierte fasst.
fall "untypisierte Klausel faengt den nicht passenden Wurf" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 1; } catch (a: pchar) { r := 10; } catch { r := 30; }
  return r;
}' 30

# 4) Wurf aus einer gerufenen Funktion, Auswahl ueber die Aufrufgrenze.
fall "Wurf aus gerufener Funktion nimmt die passende Klausel" 'fn F(): int64 { throw 7; return 0; }
fn main(): int64 {
  var r: int64 := 0;
  try { var x: int64 := F(); r := 1; } catch (a: pchar) { r := 10; } catch (b: int64) { r := 20; }
  return r;
}' 20 laut

# 5) Nicht passend: finally laeuft, dann wird der Wurf an den aeusseren
#    Handler weitergereicht. Das finally schreibt in eine Zaehlervariable,
#    nicht per Ausgabe (siehe Bericht zum arm64-Zeilenumbruch in finally).
fall "nicht passend: finally laeuft, Wurf geht an den aeusseren catch" 'fn main(): int64 {
  var g: int64 := 0; var r: int64 := 0;
  try {
    try { throw 1; } catch (a: pchar) { r := 10; } finally { g := 5; }
  } catch { r := g + 40; }
  return r;
}' 45

# 6) Nicht passend ohne aeusseren Handler: unbehandelt, Abbruch mit 1.
fall "nicht passend in main ist unbehandelt (rc 1)" 'fn main(): int64 {
  try { throw 3; } catch (a: pchar) { return 9; }
  return 0;
}' 1 laut

# 7) Gegenprobe: die Form des Bestands (eine Klausel int64, eine Klausel ohne
#    Typ) bleibt unveraendert -- sie faengt alles, ohne Typfilter.
fall "Bestand: einzelne catch (e: int64) faengt weiter alles" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 4; } catch (e: int64) { r := e; }
  return r;
}' 4

# 8) Laute Ablehnungen (FA-9): Ordnung, Doppelte, Struct, unbestimmbarer Wurf.
fails "untypisierte Klausel nicht zuletzt wird abgewiesen" 'fn main(): int64 {
  try { throw 1; } catch { } catch (a: pchar) { }
  return 0;
}' "muss die letzte Klausel sein"

fails "doppelter Typ in zwei Klauseln wird abgewiesen" 'fn main(): int64 {
  try { throw 1; } catch (a: int64) { } catch (b: int64) { }
  return 0;
}' "doppelte catch-Klausel"

fails "unbestimmbarer Wurftyp mit Typfilter wird abgewiesen" 'struct S { c: int64; }
fn main(): int64 {
  var s: S; s.c := 1;
  try { throw s.c; } catch (a: pchar) { } catch (b: int64) { }
  return 0;
}' "Wurftyp nicht bestimmbar"

fails "Struct-Wurf ohne bestimmbaren Typ wird abgewiesen (Stufe B)" 'struct S { c: int64; }
fn Mk(): S { var r: S; r.c := 1; return r; }
fn main(): int64 {
  try { throw Mk(); } catch (a: S) { } catch (b: int64) { }
  return 0;
}' "Stufe B"

# 9) Stufe B: Struct-Nutzlast. Der Wurf kopiert den Inhalt (Quelle danach veraendert,
# der Fang sieht den Stand am Wurf), jede Klausel waehlt ihren Typ, Felder stimmen.
fall "Struct-Nutzlast ist Kopie: finally aendert die Quelle nicht" 'struct Err { code: int64; extra: int64; }
fn main(): int64 {
  var r: int64 := 0;
  try {
    var e: Err;
    e.code := 5;
    e.extra := 6;
    try { throw e; } finally { e.code := 77; e.extra := 88; }
  } catch (x: Err) { r := x.code + x.extra; }
  return r;
}' 11 '' struct

fall "Struct-Klauseln waehlen nach Typ, nicht nach Reihenfolge" 'struct Err { code: int64; extra: int64; }
struct Other { a: int64; }
fn Wirf(n: int64) {
  var e: Err;
  e.code := n;
  e.extra := n + 1;
  throw e;
}
fn Anders(n: int64) {
  var o: Other;
  o.a := n;
  throw o;
}
fn main(): int64 {
  var r: int64 := 0;
  try { Anders(1); } catch (x: Err) { r := r + 1000; } catch (o: Other) { r := r + o.a; }
  try { Wirf(5); } catch (o: Other) { r := r + 1000; } catch (x: Err) { r := r + x.code; }
  return r;
}' 6 '' struct

fall "Struct-Felder: alle drei Felder liegen am richtigen Offset" 'struct P { a: int64; b: int64; c: int64; }
fn Wirf(): int64 {
  var p: P;
  p.a := 1;
  p.b := 2;
  p.c := 3;
  throw p;
  return 0;
}
fn main(): int64 {
  var r: int64 := 0;
  try { Wirf(); } catch (q: P) { r := q.a * 100 + q.b * 10 + q.c; }
  return r;
}' 123 '' struct

fall "Struct- und int64-Wurf im selben try" 'struct Err { code: int64; extra: int64; }
fn Wirf(n: int64) {
  var e: Err;
  e.code := n;
  e.extra := n + 1;
  throw e;
}
fn main(): int64 {
  var r: int64 := 0;
  try { throw 7; } catch (x: Err) { r := 100; } catch (n: int64) { r := n; }
  try { Wirf(4); } catch (n: int64) { r := r + 50; } catch (x: Err) { r := r + x.code + x.extra; }
  return r;
}' 16 '' struct

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
