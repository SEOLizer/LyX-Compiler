#!/usr/bin/env bash
# #3115 (WP-AND-11) — Stufen qemu und readelf des Android-Testaufbaus, ohne
# AVD-Start und ohne Geraet. Gemessen am ERZEUGNIS, nicht an der Ausgabe des
# Compilers.
#   Stufe qemu:   statisches arm64-Programm, Maschinentyp AArch64, unter
#                 qemu-aarch64 ausgefuehrt, Ausgabe wortgleich.
#   Stufe readelf: android-arm64-.so mit einem @jni-Export und einem externen
#                 Aufruf an liblog.so. Geprueft: Sektionstabelle, der Export
#                 steht definiert im .dynsym, DT_NEEDED liblog.so, die
#                 Bindung des externen Symbols. Gegenprobe ohne extern.
# Nicht hier: der PLT-Eintrag (R_AARCH64_JUMP_SLOT) -- das ist #3110 und
# steht als bekannter Rot-Eintrag in tests/known-red.txt.
# Stufe Emulator: benannter Rest (braucht AVD-Start und adb, siehe #3115).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

for t in readelf python3; do command -v "$t" >/dev/null 2>&1 || { echo "FAIL Werkzeug fehlt: $t"; exit 1; }; done

echo "=== Stufe qemu: statisches arm64-Erzeugnis unter qemu-aarch64 ==="
. "$(dirname "$0")/lib/qemu.sh"
QEMU="$QEMU_ARM64"
if [ -z "$QEMU" ]; then no "arm64-Emulator vorhanden" "fehlt: ohne Ausfuehrung keine Wirkung"
else
  printf 'import std.io;\nfn main(): int64 { PrintLn("HalloVonLyx"); return 0; }\n' > "$TMP/s1.lyx"
  if "$LYXC" --std-path="$ROOT" --target=linux-arm64 "$TMP/s1.lyx" -o "$TMP/s1_arm" >/dev/null 2>&1; then
    em="$(python3 -I -c "
import struct
d=open('$TMP/s1_arm','rb').read(); print(struct.unpack_from('<H',d,18)[0])")"
    if [ "$em" = "183" ]; then ok "Erzeugnis ist AArch64 (e_machine 183)"
    else no "Erzeugnis ist AArch64 (e_machine 183)" "gemessen e_machine=$em"; fi
    aus="$("$QEMU" "$TMP/s1_arm" 2>&1)"
    if [ "$aus" = "HalloVonLyx" ]; then ok "arm64-Emulator: Ausgabe HalloVonLyx"
    else no "arm64-Emulator: Ausgabe HalloVonLyx" "gemessen: $aus"; fi
  else
    no "--target=linux-arm64 uebersetzt" "lyxc scheitert"
  fi
fi

echo "=== Stufe readelf: android-arm64-.so, Sektionen, Export, DT_NEEDED, Bindung ==="
cat > "$TMP/j3.lyx" <<'EOF2'
@capabilities([system.tty])
extern fn __android_log_write(prio: int64, tag: pchar, text: pchar): int64 link "liblog.so";
@jni(class="com.example.MyClass", method="nativeAdd")
pub fn nativeAdd(env: int64, thiz: int64, a: int64, b: int64): int64 { __android_log_write(4, "t"c, "x"c); return a + b; }
EOF2
cat > "$TMP/j0.lyx" <<'EOF2'
@jni(class="com.example.MyClass", method="nativeAdd")
pub fn nativeAdd(env: int64, thiz: int64, a: int64, b: int64): int64 { return a + b; }
EOF2
if "$LYXC" "$TMP/j3.lyx" --target=android-arm64 --shared -o "$TMP/j3.so" >/dev/null 2>&1; then
  shnum="$(python3 -I -c "
import struct
d=open('$TMP/j3.so','rb').read(); print(struct.unpack_from('<H',d,60)[0])")"
  if [ "$shnum" -gt 0 ] 2>/dev/null && readelf -S -W "$TMP/j3.so" | grep -q '\.dynsym'; then ok "Sektionstabelle mit .dynsym lesbar (e_shnum=$shnum)"
  else no "Sektionstabelle mit .dynsym lesbar" "e_shnum=$shnum"; fi

  if readelf -W --dyn-syms "$TMP/j3.so" | awk '$7!="UND" && $8=="Java_com_example_MyClass_nativeAdd"{f=1} END{exit !f}'; then
    ok "Export Java_com_example_MyClass_nativeAdd definiert im .dynsym"
  else no "Export Java_com_example_MyClass_nativeAdd definiert" "nicht im .dynsym"; fi

  if readelf -W -d "$TMP/j3.so" | grep -q 'NEEDED.*\[liblog.so\]'; then ok "DT_NEEDED liblog.so"
  else no "DT_NEEDED liblog.so" "fehlt im .dynamic"; fi

  if readelf -W -r "$TMP/j3.so" | grep -q 'R_AARCH64_GLOB_DAT.*__android_log_write'; then ok "Bindung __android_log_write (GLOB_DAT) vorhanden"
  else no "Bindung __android_log_write vorhanden" "keine Relokation"; fi
else
  no "--target=android-arm64 --shared (extern) uebersetzt" "lyxc scheitert"
fi

# Gegenprobe: ohne externen Aufruf keine DT_NEEDED-Zeile für liblog
if "$LYXC" "$TMP/j0.lyx" --target=android-arm64 --shared -o "$TMP/j0.so" >/dev/null 2>&1; then
  if readelf -W -d "$TMP/j0.so" | grep -q 'liblog.so'; then no "Gegenprobe: ohne extern kein liblog.so" "DT_NEEDED da"
  else ok "Gegenprobe: ohne extern kein liblog.so"; fi
else
  no "Gegenprobe uebersetzt" "lyxc scheitert"
fi

echo "Stufe Emulator: benannter Rest (AVD-Start, adb install, Logcat) -- nicht in diesem Test"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
