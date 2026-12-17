#!/usr/bin/env bash
# #3110 (WP-AND-09) — externe Library-Aufrufe ueber PLT. Ein extern-Aufruf an
# liblog.so soll einen R_AARCH64_JUMP_SLOT-Eintrag im .rela.plt erzeugen und
# DT_JMPREL/DT_PLTRELSZ setzen. Heute fehlt das: der Aufruf wird ueber GLOB_DAT
# (GOT) gebunden. Dieser Test ist bekannt rot und steht in tests/known-red.txt
# mit #3110; er wird gruen, sobald der PLT-Eintrag existiert.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/j3.lyx" <<'EOF2'
@capabilities([system.tty])
extern fn __android_log_write(prio: int64, tag: pchar, text: pchar): int64 link "liblog.so";
@jni(class="com.example.MyClass", method="nativeAdd")
pub fn nativeAdd(env: int64, thiz: int64, a: int64, b: int64): int64 { __android_log_write(4, "t"c, "x"c); return a + b; }
EOF2
if "$LYXC" "$TMP/j3.lyx" --target=android-arm64 --shared -o "$TMP/j3.so" >/dev/null 2>&1; then
  if readelf -W -r "$TMP/j3.so" | grep -q 'R_AARCH64_JUMP_SLOT.*__android_log_write'; then
    ok "PLT-Eintrag R_AARCH64_JUMP_SLOT fuer __android_log_write"
  else
    no "PLT-Eintrag R_AARCH64_JUMP_SLOT fuer __android_log_write" "kein JUMP_SLOT (#3110)"
  fi
  if readelf -W -d "$TMP/j3.so" | grep -q 'JMPREL'; then ok "DT_JMPREL gesetzt"
  else no "DT_JMPREL gesetzt" "fehlt im .dynamic (#3110)"; fi
else
  no "Uebersetzung" "lyxc scheitert"
fi
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
