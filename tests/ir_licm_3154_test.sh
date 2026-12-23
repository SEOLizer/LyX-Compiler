#!/usr/bin/env bash
# tests/ir_licm_3154_test.sh — #3154: schleifeninvariante Befehle stehen vor der
# Schleife (src/ir_licm.lyx), und NUR die.
#
# Die IR-Pass-Kette (Stage 6) laeuft nur auf den IR-Zielen (arm64, riscv64,
# lyxos, wasm32); x86-64 geht am Optimierer vorbei (#3144, #2893) -- dessen
# AST-Fassung (#3852) misst tests/x86_sccp_licm_3852_test.sh.
#
# Gemessen wird die WIRKUNG, nicht der Zaehler des Passes:
#   1. Abzug --dump-ir=nach: Befehle im Schleifenrumpf (vom Kopflabel bis zum
#      Rueckwaertssprung) und deren Multiplikationen, -O2 gegen -O0.
#   2. Disassemblat arm64 und riscv64 der ERSTEN Funktion: Befehle zwischen dem
#      Ziel des Rueckwaertssprungs und dem Sprung, davon `mul`.
#   3. Der WERT ueber einen Schwarm (n in {0,1,2,3,7,64} mal Vorzeichen von a, b)
#      unter qemu, -O0 bit-gleich -O2, und gleich dem x86-64-Erzeugnis.
#
# BEIDE SEITEN (#1823): neben dem, was wandern muss (a * b), stehen Faelle, die
# bleiben muessen -- b im Rumpf veraendert, Adresse von b genommen, Aufruf im
# Rumpf, Teiler als Variable (n = 0 und d = 0 darf nicht abbrechen). Ein Pass,
# der alles hebt, bestuende nur die erste Haelfte.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  no "qemu" "beide Emulatoren (arm64, riscv64) werden gebraucht"
fi

cat > "$TMP/w.lyx" <<'LYX'
import src.std.io;

// (1) invariant a*b, (2) b veraendert, (3) verschachtelt, (4) Aufruf, (5) Eintritt unter if
fn f1(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a * b; i := i + 1; }
  return s;
}
fn f2(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a * b; b := b + 1; i := i + 1; }
  return s;
}
fn f3(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    var j: int64 := 0;
    while (j < n) { s := s + a * b + i * b + j * a; j := j + 1; }
    i := i + 1;
  }
  return s;
}
var zaehl: int64 := 0;
fn g(x: int64): int64 { zaehl := zaehl + 1; return x * 3; }
fn f4(n: int64, a: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + g(a); i := i + 1; }
  return s * 1000 + zaehl;
}
fn f5(n: int64, a: int64, b: int64, c: int64): int64 {
  var s: int64 := 7; var i: int64 := 0;
  if (c > 0) {
    while (i < n) { s := s + a * b - 3; i := i + 1; }
  }
  return s;
}
// Teiler d kann 0 sein; bei n = 0 darf nichts abbrechen
fn f6(n: int64, a: int64, d: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a / d; i := i + 1; }
  return s;
}
fn f7(n: int64, a: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + (a * 5 + 3) / 7 + a % 4; i := i + 1; }
  return s;
}
// Adresse genommen: Schreiben ueber den Zeiger aendert b
fn f8(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  var p: int64 := @b;
  while (i < n) { s := s + a * b; poke64(p, b + 2); i := i + 1; }
  return s;
}
fn f9(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    i := i + 1;
    if (i == 2) { continue; }
    if (i == 6) { break; }
    s := s + (a - b) * (a + b) + i;
  }
  return s;
}
fn f10(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  repeat { s := s + (a ^ b) + (a << 2); i := i + 1; } until (i >= n);
  return s;
}
fn f11(n: int64, a: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    var t: int64 := a * 2;
    if (i > 2) { t := t + 100; }
    s := s + t;
    i := i + 1;
  }
  return s;
}
fn f12(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  var c: int64 := a + b;
  while (i < n) {
    var k: int64 := c * c - a;
    c := c + 1;
    s := s + k + (a * b);
    i := i + 1;
  }
  return s;
}
fn f13(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0; var c: int64 := b;
  while (i < n) { s := s + a * c; c := c + 1; i := i + 1; }
  return s;
}
fn main(): int64 {
  var ns: [6]int64;
  ns[0] := 0; ns[1] := 1; ns[2] := 2; ns[3] := 3; ns[4] := 7; ns[5] := 64;
  var vs: [5]int64;
  vs[0] := 0; vs[1] := 1; vs[2] := 0 - 1; vs[3] := 5; vs[4] := 0 - 9;
  var h: int64 := 0;
  var x: int64 := 0;
  while (x < 6) {
    var y: int64 := 0;
    while (y < 5) {
      var z: int64 := 0;
      while (z < 5) {
        var n: int64 := ns[x]; var a: int64 := vs[y]; var b: int64 := vs[z];
        h := h * 31 + f1(n, a, b);
        h := h * 31 + f2(n, a, b);
        h := h * 31 + f3(n % 8, a, b);
        h := h * 31 + f4(n, a);
        h := h * 31 + f5(n, a, b, b);
        h := h * 31 + f6(n, a, 0 - 3);
        if (n == 0) { h := h * 31 + f6(n, a, 0); }
        h := h * 31 + f7(n, a);
        h := h * 31 + f8(n, a, b);
        h := h * 31 + f9(n, a, b);
        if (n > 0) { h := h * 31 + f10(n, a, b); }
        h := h * 31 + f11(n, a);
        h := h * 31 + f12(n, a, b);
        h := h * 31 + f13(n, a, b);
        z += 1;
      }
      y += 1;
    }
    x += 1;
  }
  Print("h="c); PrintInt(h); PrintLn();
  return 0;
}
LYX

# rumpf DUMP FUNKTION -> "befehle mul div call ..." je Schleife (eine Zeile), aus dem Abzug
rumpf() {
  python3 -I - "$1" "$2" <<'PY'
import re,sys
t=open(sys.argv[1]).read().split('\n'); want=sys.argv[2]
ins={}; fn=None
for l in t:
    m=re.match(r'^fn \d+ (\w+) instrs@(\d+) n=(\d+)',l)
    if m and m.group(1)==want: fn=(int(m.group(2)),int(m.group(3)))
    m=re.match(r'^(\d+): (\w+) +(.*)',l)
    if m: ins[int(m.group(1))]=(m.group(2),m.group(3))
if fn is None: print("keine Funktion"); sys.exit()
a,c=fn; lab={}; out=[]
for i in range(a,a+c):
    op,r=ins[i]; mm=re.search(r'#(\d+)',r)
    if op=='irLabel' and mm: lab[mm.group(1)]=i
    if op in('irJmp','irBrTrue','irBrFalse') and mm and mm.group(1) in lab:
        body=[ins[k][0] for k in range(lab[mm.group(1)],i+1)]
        out.append("%d/%d/%d/%d"%(len(body),body.count('irMul'),body.count('irDiv')+body.count('irMod'),body.count('irCall')))
print(' '.join(out))
PY
}

# asmrumpf ARCH BINARY -> "befehle mul" der Schleife der ersten Funktion
asmrumpf() {
  local od mach
  if [ "$1" = arm64 ]; then od=aarch64-linux-gnu-objdump; mach=aarch64
  else od=riscv64-linux-gnu-objdump; mach=riscv:rv64; fi
  "$od" -b binary -m "$mach" -D -z --no-show-raw-insn "$2" | python3 -I -c '
import re,sys
arch=sys.argv[1]; L=[]; drin=False
for l in sys.stdin:
    m=re.match(r"^ *([0-9a-f]+):\t(\S+)\s*(.*)",l)
    if not m: continue
    a=int(m.group(1),16); mn=m.group(2); op=m.group(3).split("#")[0].strip()
    if not drin and ((arch=="arm64" and mn=="stp" and op.startswith("x29,")) or (arch!="arm64" and mn=="addi" and op=="sp,sp,-32")): drin=True
    if not drin or mn=="nop": continue
    L.append((a,mn,op))
    if mn=="ret": break
for i,(a,mn,op) in enumerate(L):
    if mn in ("b","j"):
        try: t=int(op.split(",")[-1].split()[0],16)
        except Exception: continue
        if t<=a:
            body=[x for x in L if t<=x[0]<=a]
            print(len(body), sum(1 for x in body if x[1]=="mul")); sys.exit()
print("keine Schleife")
' "$1"
}

QUELLE_A='fn rechne(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a * b; i := i + 1; }
  return s;
}
fn main(): int64 { PrintInt(rechne(5, 3, 4)); return 0; }'
printf 'import src.std.io;\n%s\n' "$QUELLE_A" > "$TMP/a.lyx"

for ziel in arm64 riscv; do
  qe="$QEMU_ARM64"; [ $ziel = riscv ] && qe="$QEMU_RISCV64"
  arch=$ziel
  "$LYXC" --std-path="$ROOT" --target=$ziel -O0 "$TMP/a.lyx" -o "$TMP/a0.$ziel" >/dev/null 2>&1
  "$LYXC" --std-path="$ROOT" --target=$ziel -O2 "$TMP/a.lyx" -o "$TMP/a2.$ziel" >/dev/null 2>&1
  r0="$(asmrumpf $arch "$TMP/a0.$ziel")"; r2="$(asmrumpf $arch "$TMP/a2.$ziel")"
  b0="${r0% *}"; m0="${r0#* }"; b2="${r2% *}"; m2="${r2#* }"
  # a * b ist in jeder Runde dasselbe: ein mul weniger im Rumpf, und der Rumpf ist kuerzer
  if [ "$m0" = 1 ] && [ "$m2" = 0 ] && [ "$b2" -lt "$b0" ] 2>/dev/null; then
    ok "$ziel: Rumpf von rechne -O0 $b0 Befehle/$m0 mul, -O2 $b2 Befehle/$m2 mul"
  else no "$ziel: invariantes mul aus dem Rumpf" "-O0 [$r0] -O2 [$r2]"; fi
  got="$(cd "$TMP" && timeout 60 $qe "$TMP/a2.$ziel" 2>&1)"
  if [ "$got" = 60 ]; then ok "$ziel: rechne(5,3,4) = 60"; else no "$ziel: Wert" "'$got' statt 60"; fi
done

# --- 1. IR-Abzug: Rumpfbefehle je Schleife (befehle/mul/divmod/call) ---
dump() { # opt -> Datei
  "$LYXC" --std-path="$ROOT" --target=arm64 $1 --dump-ir=nach "$TMP/w.lyx" -o "$TMP/w.bin" 2>&1 | sed -n '/nach Stage 6/,$p' > "$TMP/d$1"
}
dump -O0; dump -O2
# Funktion  erwartet (-O0)  erwartet (-O2)
fall() { # fn soll0 soll2 warum
  local i0 i2; i0="$(rumpf "$TMP/d-O0" $1)"; i2="$(rumpf "$TMP/d-O2" $1)"
  if [ "$i0" = "$2" ] && [ "$i2" = "$3" ]; then ok "$1: $4 (-O0 [$i0], -O2 [$i2])"
  else no "$1: $4" "-O0 [$i0] erwartet [$2], -O2 [$i2] erwartet [$3]"; fi
}
#       fn   -O0                -O2                Befehle/mul/divmod/call je Schleife
fall f1  "16/1/0/0"          "13/0/0/0"        "a*b wandert: Rumpf -3 Befehle, kein mul"
fall f2  "20/1/0/0"          "20/1/0/0"        "b im Rumpf veraendert: bleibt"
fall f3  "24/3/0/0 37/3/0/0" "18/1/0/0 34/2/0/0" "geschachtelt: a*b ganz hinaus, i*b vor die innere"
fall f4  "16/0/0/1"          "16/0/0/1"        "Aufruf im Rumpf: bleibt"
fall f6  "16/0/1/0"          "16/0/1/0"        "Teiler ist Variable (kann 0 sein): bleibt"
fall f7  "24/1/2/0"          "14/0/0/0"        "Division/Modulo durch Konstante ausser 0, -1: wandert"
fall f8  "23/1/0/0"          "23/1/0/0"        "Adresse von b genommen: bleibt"
fall f10 "20/0/0/0"          "14/0/0/0"        "repeat-until: wandert"
fall f13 "20/1/0/0"          "20/1/0/0"        "Schreiben in eine Variable, die der Faktor liest: bleibt"

# --- 3. Wert: Schwarm, -O0 gegen -O2 gegen x86-64 ---
"$LYXC" --std-path="$ROOT" "$TMP/w.lyx" -o "$TMP/w.x86" >/dev/null 2>&1
soll="$("$TMP/w.x86" 2>&1)"
for ziel in arm64 riscv; do
  qe="$QEMU_ARM64"; [ $ziel = riscv ] && qe="$QEMU_RISCV64"
  for o in -O0 -O2; do
    if ! "$LYXC" --std-path="$ROOT" --target=$ziel $o "$TMP/w.lyx" -o "$TMP/w.$ziel" >"$TMP/log" 2>&1; then
      no "$ziel $o uebersetzt" "$(tail -2 "$TMP/log")"; continue; fi
    got="$(cd "$TMP" && timeout 120 $qe "$TMP/w.$ziel" 2>&1)"
    if [ -n "$soll" ] && [ "$got" = "$soll" ]; then ok "$ziel $o: Schwarm $got"
    else no "$ziel $o: Schwarm" "'$got' statt x86-64 '$soll'"; fi
  done
done

echo "---- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
