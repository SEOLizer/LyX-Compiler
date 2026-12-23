#!/usr/bin/env bash
# tests/elementbreite_unit_3811_test.sh -- #3811: schmale Arrays ueber die Unit-Grenze:
# Literale in Unit-Ruempfen (Deklaration, Argument, Rueckgabe, Zuweisung, Modulvariable,
# verschachtelt), Werte in beide Richtungen, ueber eine dritte Unit und ueber .lyu.
# Gemessen werden Werte, Vorzeichen und das Nachbarbyte.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$(dirname "$0")/lib/lyxc_guard.sh"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
NODE="$(command -v node || true)"
cat > "$TMP/wirt.mjs" <<'EOF'
import fs from 'fs';
const [file, fn, ...rest] = process.argv.slice(2);
const bytes = fs.readFileSync(file);
if (!WebAssembly.validate(bytes)) { console.error("VALIDATE-FEHLER"); process.exit(3); }
const mod = new WebAssembly.Module(bytes);
let mem;
const dec = new TextDecoder();
class ExitError extends Error { constructor(c) { super("exit"); this.code = c; } }
const env = {
  write: (fd, ptr, len) => {
    const s = dec.decode(new Uint8Array(mem.buffer, ptr, len));
    if (fd === 2) process.stderr.write(s); else process.stdout.write(s);
  },
  random: (ptr, len) => {
    globalThis.crypto.getRandomValues(new Uint8Array(mem.buffer, ptr, len));
    return len;
  },
  exit: (code) => { throw new ExitError(code); },
};
const inst = new WebAssembly.Instance(mod, { env });
mem = inst.exports.memory;
try {
  const r = inst.exports[fn](...rest.map(BigInt));
  if (process.env.WASM_ZEIGE_ERGEBNIS === "1") console.log("ERGEBNIS " + r);
  // Ein wasm-Modul hat keinen Exit-Code: `main` GIBT seinen Wert zurueck, und
  // was daraus wird, entscheidet der Wirt. Damit der Differenztest gegen das
  // native Erzeugnis dieselbe Groesse vergleicht, bildet dieser Wirt den
  // Rueckgabewert von main auf den Prozessstatus ab -- so wie es ein
  // Kommandozeilen-Wirt tun wuerde.
  if (fn === "main") process.exit(Number(BigInt(r) & 0xFFn));
} catch (e) {
  if (e instanceof ExitError) process.exit(e.code & 0xFF);
  throw e;
}
EOF

mkdir -p "$TMP/q" "$TMP/l"
cat > "$TMP/q/um.lyx" <<'EOF'
unit um;
pub type S = class { e: [4]int16; z: int64; d: int8[]; h: int32[]; q: f16[];
  fn m1(x: int16[]) { PrintInt(x[1] as int64); PrintStr(" "c); } };
pub var gv: int8[] := [4,-4];
var mg: int16[] := [7,-8,9];
pub fn w_(v: int64) { PrintInt(v); PrintStr(" "c); }
pub fn sum8(x: int8[]): int64 { return (x[0] as int64) * 1000 + (x[1] as int64); }
pub fn set8(x: int8[]) { x[1] := -7; }
pub fn mk16(): int16[] { return [300,-300]; }
pub fn mk32(): int32[] { var a: int32[] := new int32[](2); a[1] := -70000; return a; }
fn take(x: int8[]) { w_(x[0] as int64); w_(x[1] as int64); }
pub fn innen() {
  var a: int8[] := [1,-2,3]; w_(a[1] as int64); w_(peek8((a as int64) + 17));
  take([11,-12]);
  a := [13,-14]; w_(a[1] as int64);
  w_(mg[1] as int64); w_(mg[2] as int64);
  var s: S := new S(); s.d := [21,-22]; w_(s.d[1] as int64); s.d := new int8[](2); s.d[1] := -3; take(s.d); s.h := [1,-70000]; w_(s.h[1] as int64);
  var c: [3]int8 := [1,-2,3]; w_(c[1] as int64); w_(c[2] as int64);
  var m: [2][2]int16; m[1][0] := -5; w_(m[1][0] as int64); w_(m[0][1] as int64);
}
EOF
cat > "$TMP/q/ub.lyx" <<'EOF'
unit ub;
import um;
pub fn dritte() { w_(sum8([4,-5])); }
EOF
cat > "$TMP/q/m.lyx" <<'EOF'
import um;
import ub;
type T = class extends S { fn erbt() { var v: int8[] := [3,-4]; self.d := v; w_(self.d[1] as int64); self.d := [5,-6]; w_(self.d[1] as int64); } };
fn main(): int64 {
  innen(); PrintStr("| "c);
  var a: int8[] := [5,-6,7]; w_(sum8(a)); set8(a); w_(a[1] as int64); w_(a[2] as int64); w_(sum8([-1,2]));
  var b: int16[] := mk16(); w_(b[1] as int64); var c: int32[] := mk32(); w_(c[1] as int64); dritte();
  var s: S := new S(); s.d := [21,-22]; var d: int8[] := s.d; w_(d[1] as int64); w_(peek8((s.d as int64) + 17)); w_(sum8(s.d));
  var k: S := new S(); k.m1([1,-300]); var e: int16[] := [2,-301]; k.m1(e);
  var t: T := new T(); t.erbt();
  gv := [5,-6]; w_(gv[1] as int64); s.q := [0.5,-2.5]; var f: f16[] := s.q; w_((f[1]*2.0) as int64); w_((s.q[0]*2.0) as int64);
  PrintStr("\n"c); return 0;
}
EOF
echo '-2 254 11 -12 -14 -8 9 -22 0 -3 -70000 -2 3 -5 0 | 4994 -7 7 -998 -300 -70000 3995 -22 234 20978 -300 -301 -4 -6 -6 -5 1 ' > "$TMP/soll"

lauf() { # name, ziel, verzeichnis
  local n="$1" z="$2" d="$3" run="" opt=()
  [ "$z" != x86_64 ] && opt=(--target="$z")
  case $z in arm64) run="$QEMU_ARM64";; riscv) run="$QEMU_RISCV64";; wasm32) run="$NODE";; esac
  if [ "$z" != x86_64 ] && [ -z "$run" ]; then nok "$n $z: Emulator fehlt"; return; fi
  if ! ( cd "$d" && "$LYXC" m.lyx --std-path="$ROOT" "${opt[@]}" -o "m.$z" ) >"$TMP/log" 2>&1; then
    nok "$n $z uebersetzt nicht: $(grep -m1 -i error "$TMP/log" | cut -c1-160)"; return
  fi
  if [ "$z" = wasm32 ]; then timeout 60 "$run" "$TMP/wirt.mjs" "$d/m.$z" main >"$TMP/out" 2>&1
  else timeout 60 $run "$d/m.$z" >"$TMP/out" 2>&1; fi
  local rc=$?
  if [ $rc = 0 ] && [ "$(cat "$TMP/out")" = "$(cat "$TMP/soll")" ]; then ok "$n $z"
  else nok "$n $z (rc=$rc): $(head -c 300 "$TMP/out")"; fi
}
for z in x86_64 arm64 riscv wasm32; do lauf quelle $z "$TMP/q"; done

# .lyu (x86-64 braucht --with-objcode).
cp "$TMP/q/m.lyx" "$TMP/q/ub.lyx" "$TMP/l/"
for z in x86_64 arm64 riscv wasm32; do
  rm -f "$TMP/l/um.lyu"; o=(--target=$z); [ $z = x86_64 ] && o=(--with-objcode)
  if (cd "$TMP/q" && "$LYXC" --compile-unit um.lyx --std-path="$ROOT" "${o[@]}" -o "$TMP/l/um.lyu") >"$TMP/log" 2>&1; then lauf lyu $z "$TMP/l"
  else nok "lyu $z: compile-unit: $(grep -m1 -i error "$TMP/log")"; fi
done

# Inline-Feld, push/pop, += und dispose aus main auf Feldern einer Unit.
cat > "$TMP/q/m.lyx" <<'EOF'
import um;
fn main(): int64 {
  var s: S := new S(); s.z := 9; s.e[3] := -4; w_(s.e[3] as int64); w_(s.z);
  s.d := [1,-2]; push(s.d, -3); w_(s.d[2] as int64); s.d[1] += 7; w_(s.d[1] as int64); w_(pop(s.d) as int64); w_(len(s.d)); w_(peek8((s.d as int64) + 17)); dispose s.d;
  PrintStr("\n"c); return 0;
}
EOF
echo '-4 9 -3 5 -3 2 5 ' > "$TMP/soll"
for z in x86_64 arm64 riscv wasm32; do lauf zugriff $z "$TMP/q"; done

# Mischung ueber die Grenze: Feld, Modulvariable, Methoden- und Konstruktorargument.
misch() { # marke, rumpf
  printf 'import um;\ntype T = class extends S { };\nfn main(): int64 { %s return 0; }\n' "$2" > "$TMP/q/m.lyx"
  if (cd "$TMP/q" && "$LYXC" m.lyx --std-path="$ROOT" -o m.x) >"$TMP/log" 2>&1; then nok "misch $1: angenommen"
  elif grep -q '(#3811)' "$TMP/log"; then ok "misch $1"
  else nok "misch $1: $(grep -m1 -i error "$TMP/log")"; fi
}
misch feld_breit 'var a: int64[] := [1]; var s: S := new S(); s.d := a;'
misch feld_gelesen 'var s: S := new S(); var a: int64[] := s.d;'
misch feld_schmaler 'var a: int16[] := [1]; var s: S := new S(); s.d := a;'
misch modulvariable 'var a: int64[] := [1]; gv := a;'
misch methode 'var a: int64[] := [1]; var s: S := new S(); s.m1(a);'
misch methode_geerbt 'var a: int64[] := [1]; var t: T := new T(); t.m1(a);'
misch feld_geerbt 'var a: int64[] := [1]; var t: T := new T(); t.d := a;'

echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" = 0 ]
