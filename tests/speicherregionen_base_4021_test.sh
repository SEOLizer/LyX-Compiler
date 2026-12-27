#!/usr/bin/env bash
# tests/speicherregionen_base_4021_test.sh -- #4021: `region ... base=ADRESSE` auf arm-cm,
# xtensa und (als virtuelle Adresse) Linux x86-64/arm64/riscv64. Gemessen an der Wirkung: das Programm liest die Zelle ueber die nackte Adresse.
# arm-cm laeuft auf qemu-system-arm (CCM-RAM des STM32F405), xtensa im User-Mode mit einem
# zweiten Segment an der Adresse.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf 'region CCM size=64 base=0x10000000\nregion S size=64\n' > "$TMP/p.txt"

# a an base+0, b an base+8 (Zellen im 8-Byte-Abstand); c ohne feste Adresse.
cat > "$TMP/q.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var a: int64 region CCM := 1200;
var b: int64 region CCM;
var z: int64 region CCM;
var c: int64 region S := 5;
var d: int64 := 6;
var s: P region CCM;
fn main(): int64 {
  if (z != 0) { return 1; }
  b := a + 34;
  if (peek32(268435456) != 1200) { return 2; }
  if (peek32(268435464) != 1234) { return 3; }
  poke32(268435456, 77);
  if (a != 77) { return 4; }
  if (c + d != 11) { return 5; }
  s.y := 9;
  var p: int64 := s as int64;
  if (p < 268435456 || p >= 268435520 || s.y != 9) { return 6; }
  return 42;
}
LYX

if command -v qemu-system-arm >/dev/null 2>&1; then
  cat > "$TMP/m.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var a: int64 region CCM := 1200;
var b: int64 region CCM;
var z: int64 region CCM;
var c: int64 region S := 5;
var d: int64 := 6;
var s: P region CCM;
fn main(): int64 {
  b := a + 34;
  PrintInt(z); PrintLn("");
  PrintInt(peek32(268435456)); PrintLn("");
  PrintInt(peek32(268435464)); PrintLn("");
  poke32(268435456, 77);
  PrintInt(a); PrintLn("");
  PrintInt(c + d); PrintLn("");
  s.y := 9;
  var p: int64 := s as int64;
  if (p >= 268435456 && p < 268435520) { PrintInt(s.y); PrintLn(""); }
  return 0;
}
LYX
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=arm-cm4 "$TMP/m.lyx" -o "$TMP/m.elf" >"$TMP/cc" 2>&1; then
    got="$(timeout 6 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/m.elf" 2>&1 | grep -v '^qemu' | tr -d '\r' | paste -sd,)"
    [ "$got" = "0,1200,1234,77,11,9" ] && ok arm-cm-feste-adresse || no arm-cm-feste-adresse "Ausgabe '$got'"
  else no arm-cm-feste-adresse "$(grep -i error "$TMP/cc" | head -2)"; fi
else
  echo "HINWEIS: qemu-system-arm fehlt"
fi

if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=esp32 "$TMP/q.lyx" -o "$TMP/x.elf" >"$TMP/cc" 2>&1; then
  if [ -n "$QEMU_XTENSA" ]; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/x.elf" "$TMP/x.user" 0x10000000 4096 >/dev/null
    timeout 10 "$QEMU_XTENSA" "$TMP/x.user"; rc=$?
    [ $rc = 42 ] && ok xtensa-feste-adresse || no xtensa-feste-adresse "rc=$rc"
  else echo "HINWEIS: qemu-xtensa fehlt"; fi
else no xtensa-feste-adresse "$(grep -i error "$TMP/cc" | head -2)"; fi

weg() {   # NAME ZIEL PROFILZEILE MELDUNG
  printf '%s\n' "$3" > "$TMP/w.txt"
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/w.txt" --target="$2" "$TMP/w.lyx" -o "$TMP/w.bin" >"$TMP/cc" 2>&1; then no "$1" "uebersetzt"
  elif grep -q "$4" "$TMP/cc"; then ok "$1"; else no "$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
}
printf 'var a: int64 region A := 1;\nfn main(): int64 { return a; }\n' > "$TMP/w.lyx"
weg lyxos lyxos 'region A size=64 base=0x10000000' "auf diesem Ziel nicht umgesetzt"
weg wasm32 wasm32 'region A size=64 base=0x10000000' "auf diesem Ziel nicht umgesetzt"
weg linux-unausgerichtet linux 'region A size=64 base=0x10000008' "seitenausgerichtete"
# #4125: arm64-Kerne mit 16/64-KiB-Seiten lehnen mmap an einer nur 4096-ausgerichteten Adresse ab.
weg arm64-4k arm64 'region A size=64 base=0x20001000' "arm64: 65536"
weg arm64-16k arm64 'region A size=64 base=0x20004000' "arm64: 65536"
# Gegenseite: x86-64 und riscv64 haben 4-KiB-Seiten, dort bleibt 0x20001000 erlaubt.
printf 'region A size=64 base=0x20001000\n' > "$TMP/w.txt"
for z in linux linux-riscv64; do
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/w.txt" --target="$z" "$TMP/w.lyx" -o "$TMP/w.bin" >"$TMP/cc" 2>&1; then ok "4k.$z"
  else no "4k.$z" "$(grep -i error "$TMP/cc" | head -2)"; fi
done
weg linux-hoch arm64 'region A size=64 base=0x80000000' "seitenausgerichtete"
weg sram arm-cm4 'region A size=64 base=0x20001000' "SRAM des Compilers"
weg schief arm-cm4 'region A size=64 base=0x10000004' "durch 8 teilbare"
weg zahl arm-cm4 'region A size=64 base=0xZZ' "durch 8 teilbare"
printf 'region A size=64 base=0x10000000\nregion B size=64 base=0x10000020\n' > "$TMP/w.txt"
weg ueberlapp arm-cm4 "$(cat "$TMP/w.txt")" "ueberlappen"

# Linux (x86-64, arm64, riscv64): mmap an die Adresse, Anfangswerte, Laufzeit-Anfangswert,
# @-Adresse; ro dort per mprotect.
printf 'region IO size=4096 base=0x20000000\nregion RO size=64 base=0x30000000 ro\n' > "$TMP/l.txt"
cat > "$TMP/l.lyx" <<'LYX'
fn w(): int64 { return 30; }
var vor: int64 := 5;
var a: int64 region IO := 11;
var arr: [3]int32 region IO;
var b: int64 region IO := 2;
var y: int64 region IO := w();
var k: int64 region RO := 4;
var p: int64 := @a;
fn f(): int64 { a := a + 1; return a; }
fn main(argc: int64, argv: int64): int64 {
  arr[1] := 7;
  var i: int64 := 2; arr[i] := 3;
  if (peek64(0x20000000) != 11) { return 1; }
  if (f() != 12) { return 2; }
  if (peek64(p) != 12 || p != 0x20000000) { return 3; }
  b += 1;
  if (peek64(0x30000000) != 4) { return 4; }
  if (y != 30 || argc != 3) { return 5; }
  return a + arr[1] + arr[i] + b + k + vor;
}
LYX
printf 'var k: int64 region RO := 4;\nfn main(): int64 { poke64(@k, 1); return 0; }\n' > "$TMP/lro.lyx"
printf 'var k: int64 region IO := 4;\nfn main(): int64 { return k; }\n' > "$TMP/lk.lyx"
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  [ "$2" = qemu-fehlt ] && { echo "SKIP base.$1"; continue; }
  for fall in "l 34" "lro 139"; do
    read -r f soll <<<"$fall"
    if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/l.txt" --target="$1" "$TMP/$f.lyx" -o "$TMP/$f.$1" >"$TMP/cc" 2>&1; then
      ( "$2" "$TMP/$f.$1" x y ) >/dev/null 2>&1; rc=$?
      [ $rc = $soll ] && ok "base.$f.$1" || no "base.$f.$1" "rc=$rc soll $soll"
    else no "base.$f.$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
  done
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/l.txt" --target="$1" "$TMP/lk.lyx" -o "$TMP/lk.o" --emit=obj >"$TMP/cc" 2>&1; then no "base.obj.$1" uebersetzt
  elif [ "$1" = linux-riscv64 ] || grep -q "base= braucht ein Linux-Programm" "$TMP/cc"; then ok "base.obj.$1"
  else no "base.obj.$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
done
# Arrays, Structs und erste Zelle liegen wirklich AN der Adresse, -O0 und -O2.
cat > "$TMP/lg.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var a: int64 region IO := 1;
var arr: [4]int64 region IO;
var s: P region IO;
var m: [2][3]int32 region IO;
fn in_(p: int64): bool { return p >= 0x20000000 && p < 0x20001000; }
fn main(): int64 {
  a := 5; if (peek64(@a) != 5) { return 1; }
  a++; a += 1000; if (a != 1006 || peek64(0x20000000) != 1006) { return 2; }
  var i: int64 := 0; while (i < 4) { arr[i] := 40 + i; i := i + 1; }
  if (!in_(@arr[0]) || !in_(@arr[3])) { return 3; }
  if (peek64(@arr[0]) != 40 || peek64(@arr[3]) != 43) { return 4; }
  s.y := 9; var p: int64 := s as int64;
  if (!in_(p)) { return 5; }
  if (peek64(p + 8) != 9) { return 6; }
  m[1][2] := 77; if (m[1][2] != 77) { return 7; }
  var j: int64 := 0; var hit: int64 := 0; while (j < 4096) { if (peek32(0x20000000 + j) == 77) { hit := 1; } j := j + 4; }
  if (hit == 0) { return 8; }
  return 42;
}
LYX
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  [ "$2" = qemu-fehlt ] && continue
  for o in -O0 -O2; do
    if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/l.txt" --target="$1" $o "$TMP/lg.lyx" -o "$TMP/lg.bin" >"$TMP/cc" 2>&1; then
      ( "$2" "$TMP/lg.bin" ) >/dev/null 2>&1; rc=$?
      [ $rc = 42 ] && ok "base.aggregat.$1$o" || no "base.aggregat.$1$o" "rc=$rc"
    else no "base.aggregat.$1$o" "$(grep -i error "$TMP/cc" | head -2)"; fi
  done
done
# Region ohne Variablen: wird trotzdem angelegt (peek/poke ueber die nackte Adresse), `ro`
# auch dort geschuetzt, und ungenutzt kostet sie keinen Platz im Erzeugnis.
printf 'region IO size=4096 base=0x20000000\nregion RO size=64 base=0x30000000 ro\nregion GROSS size=536870912 base=0x40000000\n' > "$TMP/e.txt"
printf 'fn main(): int64 { poke64(0x20000ff8, 41); poke64(0x40000000, 1); return peek64(0x20000ff8) + peek64(0x40000000) + peek64(0x30000000); }\n' > "$TMP/leer.lyx"
printf 'fn main(): int64 { poke64(0x30000000, 1); return 0; }\n' > "$TMP/leerro.lyx"
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  [ "$2" = qemu-fehlt ] && continue
  for fall in "leer 42" "leerro 139"; do
    read -r f soll <<<"$fall"
    if (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/e.txt" --target="$1" "$TMP/$f.lyx" -o "$TMP/$f.bin") >"$TMP/cc" 2>&1; then
      ( "$2" "$TMP/$f.bin" ) >/dev/null 2>&1; rc=$?
      [ $rc = $soll ] && ok "base.$f.$1" || no "base.$f.$1" "rc=$rc soll $soll"
      n=$(stat -c %s "$TMP/$f.bin"); [ "$n" -lt 2000000 ] && ok "base.$f.klein.$1" || no "base.$f.klein.$1" "$n Byte"
    else no "base.$f.$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
  done
done
# Lokale Variable in einer base=-Region, Funktion NACH main: der Block steht erst spaeter fest.
printf 'fn main(): int64 { return f(); }\nfn f(): int64 { var k: int64 region IO := 7; return peek64(0x20000000) + k; }\n' > "$TMP/sp.lyx"
if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/e.txt" "$TMP/sp.lyx" -o "$TMP/sp.bin" >"$TMP/cc" 2>&1; then
  "$TMP/sp.bin"; rc=$?; [ $rc = 14 ] && ok base.lokal-nach-main || no base.lokal-nach-main "rc=$rc soll 14"
else no base.lokal-nach-main "$(grep -i error "$TMP/cc" | head -2)"; fi
# Mit Variablen gilt die Grenze der IR-Ziele (1 MiB).
printf 'region GROSS size=2097152\n' > "$TMP/g.txt"
printf 'var a: int64 region GROSS := 1;\nfn main(): int64 { return a; }\n' > "$TMP/gr.lyx"
if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/g.txt" "$TMP/gr.lyx" -o "$TMP/gr.bin" >"$TMP/cc" 2>&1; then no base.x86-deckel "uebersetzt"
else grep -q "hoechstens 1048576" "$TMP/cc" && ok base.x86-deckel || no base.x86-deckel "$(grep -i error "$TMP/cc" | head -2)"; fi

# x86-64: dynamisch gebundene Programme und @redundant werden abgewiesen.
printf '@capabilities([system.unsafe.ffi])\nextern fn abs(x: int64): int64 link "libc.so.6";\nvar k: int64 region IO := 1;\nfn main(): int64 { return abs(k); }\n' > "$TMP/w.lyx"
weg linux-extern linux "$(cat "$TMP/l.txt")" "statisch gebundenen"
printf '@redundant var k: int64 region IO := 1;\nfn main(): int64 { return k; }\n' > "$TMP/w.lyx"
weg linux-redundant linux 'region IO size=65536 base=0x20000000' "@redundant in einer Region mit base="

# Zwei Structs hintereinander: mit base= unversehrt; ohne base= unten.
cd "$TMP" || exit 1
cat > st.lyx <<'LYX'
type P = struct { a: int64; b: int64; c: int64; e: int64; };
var s: P region CCM;
var t: P region CCM;
fn main(): int64 {
  s.a := 1; s.b := 2; s.c := 3; s.e := 4;
  t.a := 5; t.b := 6; t.c := 7; t.e := 8;
  if (s.a*1000+s.b*100+s.c*10+s.e != 1234) { return 1; }
  if (t.a*1000+t.b*100+t.c*10+t.e != 5678) { return 2; }
  return 42;
}
LYX
printf 'region CCM size=4096 base=0x10000000\n' > st.txt
printf 'region CCM size=4096\n' > so.txt
if [ -n "$QEMU_XTENSA" ]; then
  if "$LYXC" --std-path="$ROOT" --speicherprofil=st.txt --target=esp32 st.lyx -o st.elf >cc 2>&1; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" st.elf st.user 0x10000000 4096 >/dev/null
    ( timeout 10 "$QEMU_XTENSA" ./st.user ) 2>/dev/null; rc=$?
    [ $rc = 42 ] && ok "xtensa-zwei-structs" || no "xtensa-zwei-structs" "rc=$rc"
  else no "xtensa-zwei-structs" "$(grep -i error cc | head -2)"; fi
fi
# Ohne base= (SRAM des Compilers): Arrays jeder Elementbreite, 2D, Struct-Arrays und Structs;
# die Skalare davor, dazwischen und dahinter bleiben unversehrt.
cat > ag.lyx <<'LYX'
type P = struct { x: int64; y: int64; };
var vor: int64 region CCM := 11;
var a: int64[4] region CCM;
var nach: int64 region CCM := 12;
var b: int8[5] region CCM;
var c: uint16[3] region CCM;
var d: int32[3] region CCM;
var m: [2][3]int64 region CCM;
var s: P region CCM;
var ps: P[2] region CCM;
var ende: int64 region CCM := 13;
fn pruefe(): int64 {
  var i: int64 := 0;
  while (i < 4) { a[i] := 100000000000 + i; i := i + 1; }
  i := 0;
  while (i < 5) { b[i] := 0 - i; i := i + 1; }
  c[0] := 65535; c[2] := 7; d[1] := 0 - 123456; m[1][2] := 9000000000; s.y := 5; ps[1].x := 6;
  if (a[0] != 100000000000 || a[3] != 100000000003) { return 1; }
  if (b[4] != 0 - 4 || b[1] != 0 - 1) { return 2; }
  if (c[0] != 65535 || c[2] != 7 || c[1] != 0) { return 3; }
  if (d[1] != 0 - 123456 || d[0] != 0) { return 4; }
  if (m[1][2] != 9000000000 || m[0][0] != 0) { return 5; }
  if (s.y != 5 || s.x != 0 || ps[1].x != 6 || ps[0].x != 0) { return 6; }
  if (vor != 11 || nach != 12 || ende != 13) { return 7; }
  if (len(a) != 4) { return 8; }
  return 42;
}
LYX
{ cat ag.lyx; echo 'fn main(): int64 { return pruefe(); }'; } > agx.lyx
{ cat ag.lyx; echo 'fn main(): int64 { PrintInt(pruefe()); PrintLn(""); return 0; }'; } > aga.lyx
if [ -n "$QEMU_XTENSA" ]; then
  if "$LYXC" --std-path="$ROOT" --speicherprofil=so.txt --target=esp32 agx.lyx -o ag.elf >cc 2>&1; then
    python3 -I "$ROOT/tests/lib/xtensa_huelle.py" ag.elf ag.user >/dev/null
    ( timeout 10 "$QEMU_XTENSA" ./ag.user ) 2>/dev/null; rc=$?
    [ $rc = 42 ] && ok xtensa-aggregate-ohne-base || no xtensa-aggregate-ohne-base "rc=$rc"
  else no xtensa-aggregate-ohne-base "$(grep -i error cc | head -2)"; fi
fi
if command -v qemu-system-arm >/dev/null 2>&1; then
  if "$LYXC" --std-path="$ROOT" --speicherprofil=so.txt --target=arm-cm4 aga.lyx -o ag.arm >cc 2>&1; then
    got="$(timeout 6 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel ag.arm 2>&1 | grep -v '^qemu' | tr -d '\r' | head -1)"
    [ "$got" = 42 ] && ok arm-cm-aggregate-ohne-base || no arm-cm-aggregate-ohne-base "Ausgabe '$got'"
  else no arm-cm-aggregate-ohne-base "$(grep -i error cc | head -2)"; fi
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
