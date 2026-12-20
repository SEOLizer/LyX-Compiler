#!/usr/bin/env bash
# tests/iface_as_3639_test.sh — #3639: `x as I` auf ein Interface prueft zur Laufzeit,
# ob die Klasse des Objekts I mit `implements` erfuellt (die Klasse selbst oder eine
# Vorfahrin). `as` bricht laut ab ("invalid cast", rc 1), `as?` liefert null.
# Vorher wurde nichts geprueft: `o as Z` ging still durch und der Aufruf lief.
# Gemessen am Erzeugnis und an der Wirkung (Ausgabe, rc), auf x86-64 nativ und
# auf arm64 und riscv64 unter qemu. Beide Seiten: richtige Klassen bestehen,
# falsche brechen ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Programme: Name -> Quelltext
cat > "$TMP/ok.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type Impl = class implements Z { fn Zahl(): int64 { return 1; } };
type Sub = class extends Impl { s: int64; };
fn main(): int64 {
    var q: Impl := new Impl();
    var z: Z := q as Z; PrintLn(z.Zahl());
    var s: Sub := new Sub();
    var zs: Z := s as Z; PrintLn(zs.Zahl());
    var zn: Z? := null as Z; PrintLn(zn == null as int64);
    return 0;
}
LYX
cat > "$TMP/bad.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type Ohne = class { o: int64; fn Zahl(): int64 { return 2; } };
fn main(): int64 {
    var o: Ohne := new Ohne();
    var z: Z := o as Z; PrintLn(z.Zahl());
    return 0;
}
LYX
cat > "$TMP/opt.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type Ohne = class { o: int64; fn Zahl(): int64 { return 2; } };
fn main(): int64 {
    var o: Ohne := new Ohne();
    var z: Z? := o as? Z;
    PrintLn(z == null as int64);
    return 0;
}
LYX
cat > "$TMP/ketten.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type Z2 = interface { fn Q(): int64; };
type Beide = class implements Z, Z2 { fn Zahl(): int64 { return 3; } fn Q(): int64 { return 5; } };
type Nur = class implements Z { fn Zahl(): int64 { return 4; } };
fn main(): int64 {
    var b: Beide := new Beide();
    var a: Z := b as Z;
    var b2: Z2 := a as Z2; PrintLn(b2.Q());
    var n: Nur := new Nur();
    var a2: Z := n as Z;
    var bad: Z2 := a2 as Z2; PrintLn(bad.Q());
    return 0;
}
LYX
cat > "$TMP/leer.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type Leer = class { a: int64; };
fn main(): int64 {
    var l: Leer := new Leer();
    var z: Z := l as Z; PrintLn(1);
    return 0;
}
LYX

# Laeuft ein Binary fuer ein Ziel: nativ, arm64/riscv64 ueber qemu (wenn vorhanden).
laufe() {   # $1 Ziel, $2 Binary -> setzt OUT und RC
  case "$1" in
    x86) OUT="$("$2" 2>"$2.err")"; RC=$? ;;
    arm64)
      [ -n "$QEMU_ARM64" ] || { OUT=""; RC=77; return; }
      OUT="$("$QEMU_ARM64" "$2" 2>"$2.err")"; RC=$? ;;
    riscv64)
      [ -n "$QEMU_RISCV64" ] || { OUT=""; RC=77; return; }
      OUT="$("$QEMU_RISCV64" "$2" 2>"$2.err")"; RC=$? ;;
    wasm32)
      # Der Wirt schreibt Ausgabe und "[TRAP]" auf stdout; ein Abbruch ist dort ein Trap.
      [ -n "$NODE" ] || { OUT=""; RC=77; return; }
      RAW="$("$NODE" "$TMP/wirt.mjs" "$2" main 2>&1)"
      if grep -q '^\[TRAP\]' <<<"$RAW"; then RC=1; else RC=0; fi
      if grep -q '^invalid cast$' <<<"$RAW"; then echo "invalid cast" > "$2.err"; else : > "$2.err"; fi
      OUT="$(grep -v '^\[' <<<"$RAW" | grep -v '^invalid cast$')" ;;
  esac
}

# Harness fuer wasm32 (wie in kleinreste_3389_test.sh): Ausgabe ueber env.write.
NODE="$(command -v node || command -v nodejs)"
cat > "$TMP/wirt.mjs" <<'E1'
import fs from 'fs';
const [file, fn] = process.argv.slice(2);
let mem; const dec = new TextDecoder();
const env = { write:(fd,p,l)=>{process.stdout.write(dec.decode(new Uint8Array(mem.buffer,p,l)));}, random:(p,l)=>l, exit:(c)=>{process.exit(c);} };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(file)), {env});
mem = inst.exports.memory;
try { const r = inst.exports[fn](); console.log("[ergebnis " + r + "]"); }
catch (e) { console.log(e instanceof WebAssembly.RuntimeError ? "[TRAP]" : "[anderer Fehler " + e + "]"); }
E1

for ziel in x86 arm64 riscv64 wasm32; do
  case "$ziel" in
    x86)     FLAG="" ;;
    arm64)   FLAG="--target=arm64" ;;
    riscv64) FLAG="--target=riscv64" ;;
    wasm32)  FLAG="--target=wasm32" ;;
  esac
  for prog in ok bad opt ketten leer; do
    src="$TMP/$prog.lyx"
    bin="$TMP/$prog.$ziel"
    (cd "$TMP" && "$LYXC" $FLAG --std-path="$TMP" "$src" -o "$bin") >"$bin.log" 2>&1
    crc=$?
    if [ "$crc" != 0 ]; then
      if [ "$ziel" = x86 ] || [ "$ziel" = arm64 ] || [ "$ziel" = riscv64 ]; then
        no "$ziel $prog: Uebersetzung rc=$crc: $(tr '\n' ' ' < "$bin.log" | cut -c1-200)"
      fi
      continue
    fi
    laufe "$ziel" "$bin"
    if [ "$RC" = 77 ]; then echo "HINWEIS $ziel $prog: Emulator fehlt, nicht gemessen"; continue; fi
    case "$prog" in
      ok)
        if [ "$RC" = 0 ] && [ "$(echo "$OUT" | tr '\n' ' ')" = "1 1 true " ]; then ok "$ziel ok: as Z besteht fuer Klasse und Nachfahre, null bleibt null"
        else no "$ziel ok: rc=$RC Ausgabe '$OUT'"; fi ;;
      bad)
        if [ "$RC" = 1 ] && [ -z "$OUT" ] && grep -q "invalid cast" "$bin.err"; then ok "$ziel bad: as Z ohne implements bricht laut ab (rc 1)"
        else no "$ziel bad: rc=$RC Ausgabe '$OUT' stderr '$(tr '\n' ' ' < "$bin.err")'"; fi ;;
      opt)
        if [ "$RC" = 0 ] && [ "$(echo "$OUT" | tr '\n' ' ')" = "true " ]; then ok "$ziel opt: as? liefert null beim Fehltyp"
        else no "$ziel opt: rc=$RC Ausgabe '$OUT'"; fi ;;
      ketten)
        if [ "$RC" = 1 ] && [ "$(echo "$OUT" | tr '\n' ' ')" = "5 " ] && grep -q "invalid cast" "$bin.err"; then ok "$ziel ketten: Interface->Interface besteht fuer Beide, bricht fuer Nur ab"
        else no "$ziel ketten: rc=$RC Ausgabe '$OUT'"; fi ;;
      leer)
        if [ "$RC" = 1 ] && [ -z "$OUT" ] && grep -q "invalid cast" "$bin.err"; then ok "$ziel leer: Klasse ohne VMT als Interface-Quelle bricht laut ab"
        else no "$ziel leer: rc=$RC Ausgabe '$OUT'"; fi ;;
    esac
  done
done

# Ziele ohne Pruefung weisen ein Interface-`as` beim Uebersetzen laut ab (kein Binary).
for ziel in esp32 arm-cm4; do
  bin="$TMP/ok.$ziel"
  (cd "$TMP" && "$LYXC" --target="$ziel" --std-path="$TMP" "$TMP/ok.lyx" -o "$bin") >"$bin.log" 2>&1; zrc=$?
  if [ "$zrc" != 0 ] && grep -q "#3639" "$bin.log" && [ ! -e "$bin" ]; then ok "$ziel: Interface-as laut abgewiesen"
  else no "$ziel: Interface-as nicht laut abgewiesen (rc=$zrc)"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
