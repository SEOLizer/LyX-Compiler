#!/usr/bin/env bash
# tests/wasm32_modinit_3848_test.sh — #3848: Initialisierer laufen auf wasm32
# genau einmal, beim ersten Aufruf irgendeiner Funktion (auch eines Exports
# vor oder ohne `main`). Gemessen an der Wirkung: Ausgabe- und Aufrufzaehlung.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/* 2>/dev/null; rmdir "$TMP" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
NODE="$(command -v node || command -v nodejs)"
[ -n "$NODE" ] || { echo "FAIL node fehlt -- NICHT gemessen"; exit 1; }

# Mit main: der Initialisierer druckt; der Wirt holt `memory` erst NACH der
# Instanziierung (wie ueblich) -- eine Startfunktion liesse ihn scheitern.
cat > "$TMP/m.lyx" <<'LYX'
unit main;
fn init(): int64 { PrintStr("I"c); return 7; }
var G: int64 := init();
fn main(): int64 { PrintStr("M"c); PrintInt(G); return 0; }
LYX
# Ohne main: der Zaehler zaehlt die Laeufe des Initialisierers.
cat > "$TMP/l.lyx" <<'LYX'
unit main;
var laeufe: int64;
fn init(): int64 { laeufe := laeufe + 1; return 7; }
var G: int64 := init();
pub fn stand(): int64 { return laeufe * 100 + G; }
LYX
# Mit main, aber der Wirt ruft zuerst einen Export (so wie vektoren.mjs): die
# Anfangswerte muessen da sein, und main darf sie nicht wiederholen.
cat > "$TMP/x.lyx" <<'LYX'
unit main;
fn init(): int64 { PrintStr("I"c); return 7; }
var G: int64 := init();
pub fn stand(): int64 { return G; }
fn main(): int64 { PrintInt(G); return 0; }
LYX
cat > "$TMP/wirt.mjs" <<'JS'
import fs from 'fs';
let mem, out = ''; const dec = new TextDecoder();
const env = { write:(fd,p,l)=>{out += dec.decode(new Uint8Array(mem.buffer,p,l));}, random:(p,l)=>l, exit:(c)=>{process.exit(c);} };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), {env});
mem = inst.exports.memory;
const zuerst = inst.exports.stand ? String(inst.exports.stand()) : '';
out += zuerst;
if (inst.exports.main) { inst.exports.main(); }
process.stdout.write(out);
JS
lauf() {  # quelle erwartet bezeichnung
  if ! ( cd "$ROOT" && "$LYXC" --target=wasm32 "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/$1.wasm" ) >"$TMP/$1.log" 2>&1; then
    nok "$3 uebersetzt nicht: $(grep -m1 -i error "$TMP/$1.log")"; return; fi
  got="$("$NODE" "$TMP/wirt.mjs" "$TMP/$1.wasm" 2>&1 | head -5)"
  if [ "$got" = "$2" ]; then ok "$3"; else nok "$3: '$got' statt '$2'"; fi
}
lauf m "IM7" "mit main: genau einmal"
lauf l "107" "ohne main: genau einmal, Export sofort nutzbar"
lauf x "I77" "Export vor main: Anfangswerte da, kein zweiter Lauf"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
