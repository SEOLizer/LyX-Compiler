#!/usr/bin/env bash
# tests/f16_bf16_typ_2887_test.sh -- #2887 Schritt 2: `f16` / `bf16` als Typ.
#
# Gemessen wird die WIRKUNG am Speicher und am Wert, nicht das Vorhandensein des
# Typs: je Eingabe (23 double-Muster: Gleichstaende gerade/ungerade, knapp
# darueber, Ueberlauf bei 65520, Subnormale, 2^-25, f32-Ueberlauf, +-Inf, NaN,
# -0.0) sechzehn Zahlen --
#   1-4   die Bytes im @packed-Struct {a: f16; b: bf16; c: f32; d: f16}
#         (Abstand 2, 2, 4; Feld c behaelt die volle f32-Genauigkeit)
#   5-6   die Bytes im normalen Struct {h: f16; g: bf16} (Breite 2 im 8-Byte-Platz)
#   7-10  Lesen aus Struct- und Klassenfeld (Rundlauf als double-Bits)
#   11-12 Parameter-/Rueckgabeweg und `x as f16` / `x as bf16`
#   13-16 `p^ := x` und `p^` ueber ^f16 / ^bf16 (#3859): Bytes und Ruecklesen
# Erwartung: eine unabhaengige Rechnung in Python (struct 'e' fuer f16, ganzzahlige
# Rundung nach gerade fuer bf16; Weg double -> f32 -> 16 Bit wie die Builtins).
# Ziele: x86-64 nativ (eigener Codeblock), arm64 und riscv64 unter qemu (IR-Weg).
# Beidseitig: abgewiesen wird f16/bf16 als Element von Map, ^T[N], Array-FELD und in
# einer extern-Signatur; ein Bezeichner `f16` bleibt gueltig.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
ulimit -c 0

cat > "$TMP/gen.py" <<'PYEOF'
import struct, sys, math
vals = [1.0, 1+2**-12, 1+2**-11, 1+2**-11+2**-10, 1+2**-11+2**-12, -0.0, 0.0, 65504.0, 65520.0, 65519.99,
        2.0**-24, 2.0**-25, 2.0**-14, 1e-8, 3e38, 1e39, math.inf, -math.inf, None, 0.1, -2.5, 1+2**-8, 1+2**-8+2**-7]
Q = lambda f, b: struct.unpack('<' + f, b)[0]
def dbits(v): return 0x7FF8000000000001 if v is None else Q('Q', struct.pack('<d', v))
def f32bits(b):
    if (b & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000:
        return ((b >> 32) & 0x80000000) | 0x7FC00000 | ((b >> 29) & 0x3FFFFF)
    x = Q('d', struct.pack('<Q', b))
    try: return Q('I', struct.pack('<f', x))
    except OverflowError: return (0x80000000 if b >> 63 else 0) | 0x7F800000   # |x| ueber f32-Maximum, nicht gerundet darunter
def h16(b):
    u = f32bits(b)
    if (u & 0x7FFFFFFF) > 0x7F800000: return ((u >> 16) & 0x8000) | 0x7E00 | ((u >> 13) & 0x3FF)
    x = Q('f', struct.pack('<I', u))
    try: return Q('H', struct.pack('<e', x))
    except OverflowError: return ((u >> 16) & 0x8000) | 0x7C00
def bf16(b):
    u = f32bits(b)
    if (u & 0x7FFFFFFF) > 0x7F800000: return (u >> 16) | 0x40
    return ((u + 0x7FFF + ((u >> 16) & 1)) >> 16) & 0xFFFF
def w16(h):
    s = (h & 0x8000) << 48; e = (h >> 10) & 31; m = h & 1023
    if e == 31: return s | 0x7FF0000000000000 | (m << 42) | ((1 << 51) if m else 0)
    return s | dbits((m / 1024.0 if e == 0 else 1 + m / 1024.0) * 2.0 ** (-14 if e == 0 else e - 15))
def wb(h):
    u = h << 16
    if (u & 0x7FFFFFFF) > 0x7F800000: return ((u & 0x80000000) << 32) | 0x7FF0000000000000 | ((u & 0x7FFFFF) << 29) | (1 << 51)
    return dbits(Q('f', struct.pack('<I', u)))
sg = lambda v: v - (1 << 64) if v >= (1 << 63) else v
if sys.argv[1] == 'in':
    for v in vals: print(sg(dbits(v)))
else:
    for v in vals:
        b = dbits(v); h = h16(b); k = bf16(b)
        for z in (h, k, f32bits(b), h, h, k, sg(w16(h)), sg(wb(k)), sg(w16(h)), sg(wb(k)), sg(w16(h)), sg(wb(k)), h, k, sg(w16(h)), sg(wb(k))): print(z)
PYEOF
python3 -I "$TMP/gen.py" out > "$TMP/soll.txt"

cat > "$TMP/k.lyx" <<'EOF'
import std.io;
@packed struct P { a: f16; b: bf16; c: f32; d: f16; }
struct S { h: f16; g: bf16; n: int64; }
type K = class { x: f16; y: bf16; z: f32; }
var buf: int64;
var b2: int64;
fn z(v: int64) { PrintInt(v); PrintLn(""); }
fn zf(v: f64) { pokef64(buf, v); PrintInt(peek64(buf)); PrintLn(""); }
fn weit(h: f16): f64 { return h as f64; }
fn mach(a: f64): f16 { return a as f16; }
fn weitb(h: bf16): f64 { return h as f64; }
fn machb(a: f64): bf16 { return a as bf16; }
fn probe(bits: int64) {
  poke64(buf, bits);
  var w: f64 := peekf64(buf);
  var p: P; var s: S;
  p.a := w; p.b := w; p.c := w; p.d := w;
  s.h := w; s.g := w;
  var q: int64 := @p;
  var r: int64 := @s;
  z(peek16(q)); z(peek16(q + 2)); z(peek32(q + 4) & 4294967295); z(peek16(q + 8));
  z(peek16(r)); z(peek16(r + 8));
  zf(p.a); zf(p.b);
  var k: K := new K();
  k.x := w; k.y := w; k.z := 1.5;
  zf(k.x); zf(k.y);
  zf(weit(mach(w))); zf(weitb(machb(w)));
  var pp: ^f16 := b2 as ^f16; var pq: ^bf16 := (b2 + 8) as ^bf16;
  pp^ := w; pq^ := w;
  z(peek16(b2)); z(peek16(b2 + 8));
  zf(pp^); zf(pq^);
}
fn main(): int64 {
  buf := alloc(16);
  b2 := alloc(16);
EOF
python3 -I "$TMP/gen.py" in | sed 's/.*/  probe(&);/' >> "$TMP/k.lyx"
printf '  return 0;\n}\n' >> "$TMP/k.lyx"

cd "$ROOT"
vergleiche() { # name [Zielflags]; uebersetzt, fuehrt aus, vergleicht mit soll
  local n=$1; shift
  if ! "$LYXC" "$TMP/k.lyx" --std-path="$ROOT" "$@" -o "$TMP/k_$n" >"$TMP/k_$n.log" 2>&1; then no "typ.gueltig.$n uebersetzt nicht"; sed -n 1,5p "$TMP/k_$n.log"; return; fi
  case $n in
    x86)     "$TMP/k_x86" > "$TMP/o_$n.txt" 2>&1 ;;
    arm64)   [ "${QEMU_ARM64:-qemu-fehlt}" != qemu-fehlt ] || { no "typ.gueltig.$n: kein Emulator fuer arm64"; return; }
             "${QEMU_ARM64:-qemu-fehlt}" "$TMP/k_arm64" > "$TMP/o_$n.txt" 2>&1 ;;
    riscv64) [ "${QEMU_RISCV64:-qemu-fehlt}" != qemu-fehlt ] || { no "typ.gueltig.$n: kein Emulator fuer riscv64"; return; }
             "${QEMU_RISCV64:-qemu-fehlt}" "$TMP/k_riscv64" > "$TMP/o_$n.txt" 2>&1 ;;
  esac
  if cmp -s "$TMP/o_$n.txt" "$TMP/soll.txt"; then ok "typ.gueltig.$n: 23 Eingaben x 16 Werte gleich der Python-Rechnung"; else no "typ.gueltig.$n weicht ab"; diff "$TMP/o_$n.txt" "$TMP/soll.txt" | head -8; fi
}
vergleiche x86
vergleiche arm64 --target=arm64
vergleiche riscv64 --target=riscv64

# wasm32 unter node (ohne node: Hinweis, kein Nachweis)
NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then echo "HINWEIS: node fehlt -- wasm32 nicht gemessen"
elif "$LYXC" "$TMP/k.lyx" --std-path="$ROOT" --target=wasm32 -o "$TMP/k.wasm" >"$TMP/k_w.log" 2>&1; then
  cat > "$TMP/wirt.mjs" <<'EOF2'
import fs from 'fs';
let mem;
const env = {
  write: (fd, p, n) => { process.stdout.write(new TextDecoder().decode(new Uint8Array(mem.buffer, p, n))); },
  random: (p, n) => { globalThis.crypto.getRandomValues(new Uint8Array(mem.buffer, p, n)); return n; },
  exit: (c) => { process.exitCode = c; throw new Error("exit"); },
};
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), { env });
mem = inst.exports.memory;
inst.exports.main();
EOF2
  ( ulimit -v unlimited 2>/dev/null; "$NODE" "$TMP/wirt.mjs" "$TMP/k.wasm" > "$TMP/o_wasm.txt" 2>&1 )
  if cmp -s "$TMP/o_wasm.txt" "$TMP/soll.txt"; then ok "typ.gueltig.wasm32: 23 Eingaben x 16 Werte gleich der Python-Rechnung"; else no "typ.gueltig.wasm32 weicht ab"; fi
else no "typ.gueltig.wasm32 uebersetzt nicht"; sed -n 1,5p "$TMP/k_w.log"; fi

abgewiesen() { # marke, quelltext
  printf '%s\n' "$2" > "$TMP/n.lyx"
  out=$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n.out" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && echo "$out" | grep -q '#2887'; then ok "typ.abweisung.$1"; else no "typ.abweisung.$1 (rc=$rc)"; echo "$out" | sed -n 1,3p; fi
}
abgewiesen feldfest 'struct S { v: [4]bf16; } fn main(): int64 { return 0; }'
# #3859: ^f16 ist umgesetzt; ein Muster (int64) und die Adresse eines 8-Byte-Locals nicht.
nicht() { # marke, erwartete Meldung, Rumpf
  printf 'fn main(): int64 { %s return 0; }\n' "$3" > "$TMP/n.lyx"
  out=$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n.out" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && echo "$out" | grep -qF "$2"; then ok "typ.abweisung.$1"; else no "typ.abweisung.$1 (rc=$rc)"; echo "$out" | sed -n 1,3p; fi
}
nicht zeigerfeld '(#2813)' 'var p: ^bf16[4] := null;'
nicht zeigermuster 'f16 erwartet' 'var p: ^f16 := null; p^ := f32_to_f16(1.0);'
nicht zeigerlocal 'schmalen Skalar' 'var h: f16 := 1.0; var p: ^f16 := @h;'
# #3859: `T[2][2]` ist eindimensional; a[1][0] indiziert einen Gleitkomma-Skalar (#2131).
for t in f16 bf16 f32 f64; do
  printf 'fn main(): int64 { var a: %s[2][2]; a[1][0] := 1; return 0; }\n' "$t" > "$TMP/n.lyx"
  for z in x86_64 arm64 riscv; do
    o="--target=$z"; [ "$z" = x86_64 ] && o=
    out=$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" $o -o "$TMP/n.out" 2>&1); rc=$?
    if [ "$rc" -ne 0 ] && echo "$out" | grep -qF '(#2131)
#2131' ; then ok "zweite_dimension.$t.$z"; elif [ "$rc" -ne 0 ] && echo "$out" | grep -q '#2131'; then ok "zweite_dimension.$t.$z"; else no "zweite_dimension.$t.$z (rc=$rc)"; fi
  done
done
abgewiesen map 'fn main(): int64 { var m: Map<int64, bf16>; return 0; }'
abgewiesen extern 'extern fn cf(x: f16): int64 link "c";
fn main(): int64 { return 0; }'

# Unit-Grenze: (a) die .lyu nennt f16 als Rueckgabetyp (--unit-info); (b) ein
# Import ueber die Quelle rechnet mit f16 in Parameter und Rueckgabe. Eine x86-.lyu
# ohne Objektcode ist nicht aufrufbar (andere Luecke, nicht f16) -- darum (b) per Quelle.
mkdir -p "$TMP/ud"
cat > "$TMP/ud/uu.lyx" <<'EOF'
unit uu;
pub fn mk(x: f64): f16 { return x as f16; }
pub fn wd(h: f16): f64 { return h as f64; }
EOF
cat > "$TMP/ud/um.lyx" <<'EOF'
import uu;
import std.io;
fn main(): int64 {
  var h: f16 := mk(1.00048828125);
  var buf: int64 := alloc(8);
  pokef64(buf, wd(h));
  PrintInt(peek64(buf)); PrintLn("");
  return 0;
}
EOF
if "$LYXC" --std-path="$ROOT" --compile-unit "$TMP/ud/uu.lyx" -o "$TMP/uu.lyu" >"$TMP/uu.log" 2>&1 \
   && "$LYXC" --unit-info "$TMP/uu.lyu" 2>&1 | grep -q 'fn.mk.float16' \
   && (cd "$TMP/ud" && "$LYXC" --std-path="$ROOT" um.lyx -o "$TMP/um.out" >>"$TMP/uu.log" 2>&1) \
   && [ "$("$TMP/um.out")" = "4607182418800017408" ]; then ok "typ.unit: .lyu nennt float16, Import rechnet (1+2^-11 rundet zu 1.0)"; else no "typ.unit"; sed -n 1,4p "$TMP/uu.log"; fi

# Gegenprobe: `f16` als Bezeichner (Feld, Variable) bleibt ein Bezeichner -- weiche Woerter.
cat > "$TMP/id.lyx" <<'EOF'
type T = struct { f16: int64; bf16: int64; }
fn main(): int64 {
  var t: T;
  t.f16 := 40; t.bf16 := 2;
  var f16: int64 := t.f16 + t.bf16;
  return f16;
}
EOF
"$LYXC" "$TMP/id.lyx" --std-path="$ROOT" -o "$TMP/id.out" >"$TMP/id.log" 2>&1; "$TMP/id.out"; rc=$?
if [ "$rc" -eq 42 ]; then ok "typ.bezeichner: f16/bf16 als Feld- und Variablenname rechnen weiter (rc 42)"; else no "typ.bezeichner rc=$rc"; sed -n 1,3p "$TMP/id.log"; fi

# Gegenprobe: das Ergebnis von f32_to_f16 ist ein Muster (int64), kein f16-Wert.
printf 'fn main(): int64 { var h: f16 := f32_to_f16(1.0); return 0; }\n' > "$TMP/m.lyx"
if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -o "$TMP/m.out" >"$TMP/m.log" 2>&1 && grep -q 'f16' "$TMP/m.log"; then ok "typ.abweisung.muster: Muster (int64) in ein f16-Ziel ohne Cast wird abgewiesen"; else no "typ.abweisung.muster"; fi

# lyxos: dieselbe Konversion, Werte ueber den lokalen LBF-Lader (nur Exit-Code).
cat > "$TMP/l.lyx" <<'LYX'
fn main(): int64 {
    var v: f64 := 1.5; var w: f64 := 0.0 - 65000.0;
    var h: int64 := f32_to_f16(v as f32);
    var g: int64 := f32_to_f16(w as f32);
    return (((h * 31) + g) & 0xFF) as int64;
}
LYX
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/l.lbf"c); return 111; }\n' "$TMP" > "$TMP/lr.lyx"
if "$LYXC" "$TMP/l.lyx" --std-path="$ROOT" --target=lyxos -o "$TMP/l.lbf" >"$TMP/l.log" 2>&1 \
   && "$LYXC" "$TMP/lr.lyx" --std-path="$ROOT" -o "$TMP/lr" >>"$TMP/l.log" 2>&1; then
  "$TMP/lr" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 239 ]; then ok "lyxos: f32_to_f16 wie x86-64 (239)"; else no "lyxos: f32_to_f16 liefert $rc statt 239"; fi
else no "lyxos: f32_to_f16 uebersetzt nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
