#!/usr/bin/env bash
# tests/kleinreste_3389_test.sh -- Kleinreste (Rest von #3233 #3359 #3360 #3361 #3234).
#
# Gemessen wird die WIRKUNG am Erzeugnis (Ausgabe, Exit-Code, Abbruch), und je
# Fall beide Seiten: das Neue tut das Richtige, der unbeteiligte Nachbar bleibt.
#
#   1  #3233  PrintLn(f()) ueber fn(): bool auf arm64/riscv64 (Local, Alias, Global, Parameter)
#   2  #3359  @overflow_check: wasm32 (trap, node) und lyxos (lbf_run); xtensa/arm-cm laut abgewiesen;
#             spaet erzeugte generische Spezialisierung nimmt den Stand an IHRER Deklaration;
#             eine Direktive im Rumpf endet mit der Funktion
#   3  #3360  Inspect: struct-wertiges Feld, festes Array, Inspect(f64) wasm32/esp32 laut
#   4  #3361  k.items.len / len(k.items) auf einem Array als Klassenfeld; f32 auf i386/arm32 laut
#      #3234  Klassenfeld u8[]: Kuerzung stimmt (Praemisse des Rests war schon behoben)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

quelle() { cat > "$TMP/$1.lyx"; }
uebers() { # name ziel
  ( cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" --target="${2:-linux}" "$TMP/$1.lyx" -o "$TMP/$1.$2" ) >"$TMP/$1.$2.log" 2>&1
  RC=$?
}
lauf() { # ziel binary -> Ausgabe (stdout+stderr), rc in LRC
  local out
  case "$1" in
    arm64)   out=$( ( ulimit -v 4000000; "$QEMU_ARM64" "$2" ) 2>&1 );;
    riscv64) out=$( ( ulimit -v 4000000; "$QEMU_RISCV64" "$2" ) 2>&1 );;
    *)       out=$( ( ulimit -v 4000000; "$2" ) 2>&1 );;
  esac
  echo $? > "$TMP/lrc"   # der Aufruf steht in $( ), die Variable ginge verloren
  printf '%s' "$out"
}
# fall <name> <ziel: linux|arm64|riscv64> <erwartete Ausgabe> <erwarteter rc> <Beschreibung>
fall() {
  local n="$1" t="$2" erw="$3" erc="$4" was="$5"
  case "$t" in
    arm64)   [ -n "$QEMU_ARM64" ]   || { bad "$was (arm64-Emulator fehlt -- NICHT gemessen)"; return; };;
    riscv64) [ -n "$QEMU_RISCV64" ] || { bad "$was (riscv64-Emulator fehlt -- NICHT gemessen)"; return; };;
  esac
  uebers "$n" "$t"
  if [ "$RC" != "0" ]; then bad "$was (uebersetzt nicht: $(grep -m1 -iE 'error|kann' "$TMP/$n.$t.log" | cut -c1-140))"; return; fi
  local got; got=$(lauf "$t" "$TMP/$n.$t" | grep -v '^$'); LRC=$(cat "$TMP/lrc")
  if [ "$got" = "$erw" ] && [ "$LRC" = "$erc" ]; then ok "$was"
  else bad "$was (erwartet '$(echo "$erw" | tr '\n' '|')' rc $erc, bekommen '$(echo "$got" | head -8 | tr '\n' '|')' rc $LRC)"; fi
}
alle3() { # name erw rc was
  fall "$1" linux "$2" "$3" "$4 [x86]"; fall "$1" arm64 "$2" "$3" "$4 [arm64]"; fall "$1" riscv64 "$2" "$3" "$4 [riscv64]"
}
# meldet <name> <ziel> <Muster> <Beschreibung>: Uebersetzen scheitert mit rc != 0 und Muster
meldet() {
  uebers "$1" "$2"
  if [ "$RC" != "0" ] && grep -q "$3" "$TMP/$1.$2.log"; then ok "$4"
  else bad "$4 (rc=$RC, Meldung: $(head -2 "$TMP/$1.$2.log" | tr '\n' '|' | cut -c1-160))"; fi
}

# ===== 1. #3233: bool-Funktionszeiger, PrintLn(f()) direkt ================================
quelle fpb <<'E1'
import std.io;
type Pr = fn(): bool;
fn t(): bool { return true; }
fn ff(): bool { return false; }
fn ri(): int64 { return 7; }
fn rd(): f64 { return 2.5; }
var g: fn(): bool := ff;
fn ruf(p: fn(): bool): int64 { PrintLn(p()); return 0; }
fn main(): int64 {
  var f: fn(): bool := t;
  PrintLn(f());
  var a: Pr := ff;
  PrintLn(a());
  PrintLn(g());
  ruf(t);
  var n: fn(): int64 := ri;
  PrintLn(n());
  var d: fn(): f64 := rd;
  PrintLn(d());
  return 0;
}
E1
alle3 fpb "true
false
false
true
7
2.500000" 0 "#3233 PrintLn(f()) ueber fn(): bool druckt true/false, fn(): int64 weiter die Zahl"

# ===== 2. #3359: @overflow_check ============================================================
# 2a wasm32: trap bei Ueberlauf, Wert ohne Ueberlauf (node)
NODE="$(command -v node || command -v nodejs)"
if [ -n "$NODE" ]; then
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
  wasmfall() { # name rumpf erwartet
    printf '@overflow_check(true);\nimport std.io;\nfn big(): int64 { return 9223372036854775807; }\nfn main(): int64 { %s }\n' "$2" > "$TMP/$1.lyx"
    ( cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/$1.lyx" -o "$TMP/$1.wasm" ) > "$TMP/$1.log" 2>&1
    if [ $? -ne 0 ]; then bad "#3359 wasm32 $1 (uebersetzt nicht: $(head -1 "$TMP/$1.log"))"; return; fi
    local got; got=$("$NODE" "$TMP/wirt.mjs" "$TMP/$1.wasm" main 2>&1 | tr '\n' '|'); got="${got%|}"
    if [ "$got" = "$3" ]; then ok "#3359 wasm32: $1 -> $got"; else bad "#3359 wasm32 $1: '$got' statt '$3'"; fi
    if grep -q "wird fuer das Ziel" "$TMP/$1.log"; then bad "#3359 wasm32 $1: Warnung steht noch da"; fi
  }
  wasmfall wasm_gut 'var a: int64 := big(); var b: int64 := a - 1; PrintLn("gut"c); return 3;' 'gut|[ergebnis 3]'
  wasmfall wasm_schlecht 'var a: int64 := big(); var c: int64 := a + 1; PrintLn("nach"c); return 4;' 'lyxc: integer overflow detected|[TRAP]'   # #3525: Meldung jetzt auch auf wasm32
else
  echo "SKIP wasm32 (kein node) -- NICHT gemessen"
fi

# 2b lyxos: im LBF-Lader unter Linux (nur Ganzzahl-Faelle, siehe CLAUDE.md)
lyxos_rc() { # name quelle erwarteter rc
  printf '%s' "$2" > "$TMP/$1.lyx"
  if ! ( cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/$1.lyx" -o "$TMP/$1.ln" ) >"$TMP/$1.ln.log" 2>&1; then
    bad "#3359 lyxos $1 (uebersetzt nicht: $(head -1 "$TMP/$1.ln.log"))"; return; fi
  if grep -q "wird fuer das Ziel" "$TMP/$1.ln.log"; then bad "#3359 lyxos $1: Warnung steht noch da"; return; fi
  printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/%s.ln"c); return 111; }' "$TMP" "$1" > "$TMP/lr_$1.lyx"
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/lr_$1.lyx" -o "$TMP/lr_$1" ) >/dev/null 2>&1
  timeout 10 "$TMP/lr_$1" >/dev/null 2>&1; local rc=$?
  if [ "$rc" = "$3" ]; then ok "#3359 lyxos $1 (rc $rc)"; else bad "#3359 lyxos $1: rc $rc statt $3"; fi
}
BIGF='fn big(): int64 { return 9223372036854775807; }'
lyxos_rc ovl_schlecht '@overflow_check(true);
'"$BIGF"'
fn main(): int64 { var a: int64 := big(); var c: int64 := a + 1; return 7; }' 1
lyxos_rc ovl_gut '@overflow_check(true);
'"$BIGF"'
fn main(): int64 { var a: int64 := big(); var c: int64 := a - 1; return 7; }' 7

# 2c xtensa/arm-cm: laut abgewiesen, ohne Direktive uebersetzt dasselbe Programm
quelle ovx <<'E1'
@overflow_check(true);
fn main(): int64 { var a: int64 := 1; return a; }
E1
for z in esp32 arm-cm4; do meldet ovx "$z" "@overflow_check ist fuer das Ziel" "#3359 $z: @overflow_check wird laut abgewiesen"; done
quelle ovx0 <<'E1'
fn main(): int64 { var a: int64 := 1; return a; }
E1
uebers ovx0 arm-cm4
if [ "$RC" = "0" ]; then ok "#3359 arm-cm4: ohne Direktive uebersetzt es (Gegenprobe)"; else bad "#3359 arm-cm4 ohne Direktive: rc $RC"; fi

# 2d spaet erzeugte Spezialisierung: Stand an IHRER Deklaration
quelle spaet1 <<'E1'
import std.io;
fn big(): int64 { return 9223372036854775807; }
fn gen<T>(x: T): T { var y: int64 := big() + 1; return x; }
@overflow_check(true);
fn main(): int64 { var r: int64 := gen<int64>(5); PrintLn(r); return 0; }
E1
alle3 spaet1 "5" 0 "#3359 generische Funktion VOR der Direktive: Spezialisierung wrappt wie sie steht"
quelle spaet2 <<'E1'
import std.io;
fn big(): int64 { return 9223372036854775807; }
@overflow_check(true);
fn gen<T>(x: T): T { var y: int64 := big() + 1; return x; }
fn main(): int64 { var r: int64 := gen<int64>(5); PrintLn(r); return 0; }
E1
alle3 spaet2 "lyxc: integer overflow detected" 1 "#3359 generische Funktion HINTER der Direktive: Spezialisierung bricht ab"

# 2e Direktive im Rumpf endet mit der Funktion
quelle rumpf1 <<'E1'
import std.io;
fn big(): int64 { return 9223372036854775807; }
fn a(): int64 { @overflow_check(true); var x: int64 := 1; return x; }
fn b(): int64 { var y: int64 := big() + 1; return 7; }
fn main(): int64 { a(); b(); PrintLn("b lief durch"c); return 0; }
E1
alle3 rumpf1 "b lief durch" 0 "#3359 Direktive im Rumpf von a() wirkt nicht auf b()"
quelle rumpf2 <<'E1'
import std.io;
fn big(): int64 { return 9223372036854775807; }
fn a(): int64 { @overflow_check(true); var y: int64 := big() + 1; return 7; }
fn main(): int64 { a(); PrintLn("nach a"c); return 0; }
E1
alle3 rumpf2 "lyxc: integer overflow detected" 1 "#3359 Direktive im Rumpf gilt in der eigenen Funktion"

# ===== 3. #3360: Inspect ====================================================================
quelle insp <<'E1'
import std.io;
type P = struct { a: int64; b: int64; };
type Q = struct { p: P; n: int64; };
fn main(): int64 {
  var q: Q; q.n := 5; q.p.a := 7;
  Inspect(q);
  var arr: [3]int64; arr[0] := 4; arr[1] := 5; arr[2] := 6;
  Inspect(arr);
  var b: [2]bool; b[0] := true;
  Inspect(b);
  var f: [2]f64; f[0] := 1.5; f[1] := 2.25;
  Inspect(f);
  return 0;
}
E1
alle3 insp "[Inspect:q] {p={a=7, b=0}, n=5}
[Inspect:arr] [4, 5, 6]
[Inspect:b] [true, false]
[Inspect:f] [1.500000, 2.250000]" 0 "#3360 Inspect: struct-wertiges Feld und festes Array druckt den Inhalt"
quelle inspf <<'E1'
import std.io;
fn main(): int64 { var f: f64 := 1.5; Inspect(f); return 0; }
E1
for z in wasm32 esp32; do meldet inspf "$z" "Inspect(f64/f32) gibt es auf diesem Ziel nicht" "#3360 Inspect(f64) auf $z: eigene Meldung statt Builtin-Nummer"; done
fall inspf linux "[Inspect:f] 1.500000" 0 "#3360 Inspect(f64) auf x86 weiter 1.500000"

# ===== 4. #3361 / #3234 =====================================================================
quelle lenf <<'E1'
import std.io;
type K = class { items: u8[]; fx: [4]int64; w: int64[]; n: int64; };
fn main(): int64 {
  var k: K := new K();
  PrintLn(len(k.items));
  k.items := new u8[5];
  k.w := new int64[7];
  PrintLn(len(k.items));
  PrintLn(k.items.len);
  PrintLn(k.w.len);
  PrintLn(k.w.length);
  PrintLn(len(k.w));
  PrintLn(k.fx.len);
  PrintLn(len(k.fx));
  return 0;
}
E1
alle3 lenf "0
5
5
7
7
7
4
4" 0 "#3361 len(k.f) und k.f.len auf einem Array als Klassenfeld (vor dem Anlegen 0)"
quelle f32z <<'E1'
import std.io;
// Operand als Parameter: GVN faltet seit #3426 `1.5 + 1.5`, dann stuende hier kein Rechenbefehl mehr, den das Ziel ablehnen kann.
fn d(f: f32): f32 { return f + f; }
fn main(): int64 { var g: f32 := d(1.5); PrintLn(g); return 0; }
E1
for z in i386 arm32; do meldet f32z "$z" "Gleitkomma (f32/f64) ist auf diesem Ziel nicht umgesetzt" "#3361 f32 auf $z: laute Meldung ohne Opcode-Nummer"; done
quelle kfld <<'E1'
import std.io;
type K = class {
  items: u8[];
  fn Init() { self.items := new u8[4]; }
  fn Set(i: int64, x: int64) { self.items[i] := x; }
  fn Get(i: int64): int64 { return self.items[i] as int64; }
};
fn main(): int64 {
  var k: K := new K(); k.Init();
  k.Set(0, 300); k.Set(1, 257); k.Set(2, 65);
  PrintLn(k.Get(0)); PrintLn(k.Get(1)); PrintLn(k.Get(2));
  return 0;
}
E1
alle3 kfld "44
1
65" 0 "#3234 Klassenfeld u8[]: self.items[i] := x kuerzt auf die Breite"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
