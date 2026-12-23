#!/usr/bin/env bash
# tests/ndk_extern_units_3110_test.sh — #3110: extern-Funktionen aus libandroid.so
# in std/android/asset.lyx (12) und std/android/looper.lyx (8).
#
# Vor dem Fix waren beide Units leer: `import` + Aufruf ergab "undefined function"
# (rot). Gemessen wird am ERZEUGNIS (android-arm64 --shared):
#   - DT_NEEDED libandroid.so ist da, und nur dort, wo die Unit importiert wird;
#   - jeder aufgerufene Name ist ein UND-FUNC-Symbol;
#   - je Aufruf genau ein R_AARCH64_GLOB_DAT auf einen GOT-Platz (der Aufruf
#     geht ueber BLR, nicht ueber einen PLT-Eintrag).
# Die Wirkung (bionic loest jedes Symbol auf) ist am AVD nexus_api36 gemessen,
# nicht in diesem Test: der Lauf braucht kein Geraet.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

command -v readelf >/dev/null || { echo "FAIL readelf fehlt — NICHT gemessen"; exit 1; }

baue() {  # quelle, ziel
  ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" "$1" --target=android-arm64 --shared -o "$2" ) >"$TMP/bl.log" 2>&1
}

# --- asset: 12 Funktionen, alle aufgerufen (Aufrufe im toten Zweig) ----------
ASSET_SYMS="AAssetManager_openDir AAssetDir_getNextFileName AAssetDir_rewind AAssetDir_close AAssetManager_open AAsset_read AAsset_seek AAsset_close AAsset_getBuffer AAsset_getLength AAsset_getRemainingLength AAsset_openFileDescriptor"
cat > "$TMP/asset.lyx" <<'LYX'
import std.android.asset;
@export
fn probe(a: int64, b: int64, c: int64): int64 {
  if a == 999 {
    var d: int64 := AAssetManager_openDir(0, "x"c as pchar);
    var n: pchar := AAssetDir_getNextFileName(d);
    AAssetDir_rewind(d);
    AAssetDir_close(d);
    var s: int64 := AAssetManager_open(0, "x"c as pchar, AASSET_MODE_RANDOM as int32);
    var r: int32 := AAsset_read(s, a, b);
    var k: int64 := AAsset_seek(s, 0, 0 as int32);
    var bf: pchar := AAsset_getBuffer(s);
    var l: int64 := AAsset_getLength(s);
    var rl: int64 := AAsset_getRemainingLength(s);
    var fd: int32 := AAsset_openFileDescriptor(s, a, b);
    AAsset_close(s);
  }
  return 1;
}
LYX
if baue "$TMP/asset.lyx" "$TMP/asset.so"; then ok "asset: uebersetzt fuer android-arm64 --shared"
else nok "asset: uebersetzt nicht ($(grep -m1 -i 'error' "$TMP/bl.log"))"; fi

# --- looper: 8 Funktionen ---------------------------------------------------
LOOPER_SYMS="ALooper_forThread ALooper_prepare ALooper_acquire ALooper_release ALooper_pollOnce ALooper_wake ALooper_addFd ALooper_removeFd"
cat > "$TMP/looper.lyx" <<'LYX'
import std.android.looper;
@export
fn probe(a: int64, b: int64, c: int64): int64 {
  if a == 999 {
    var l: int64 := ALooper_forThread();
    var p: int64 := ALooper_prepare(1 as int32);
    ALooper_acquire(l);
    var r: int32 := ALooper_pollOnce(0 as int32, a, b, c);
    ALooper_wake(l);
    var f: int32 := ALooper_addFd(l, 0 as int32, 1 as int32, 1 as int32, 0, 0);
    var g: int32 := ALooper_removeFd(l, 0 as int32);
    ALooper_release(l);
  }
  return 1;
}
LYX
if baue "$TMP/looper.lyx" "$TMP/looper.so"; then ok "looper: uebersetzt fuer android-arm64 --shared"
else nok "looper: uebersetzt nicht ($(grep -m1 -i 'error' "$TMP/bl.log"))"; fi

# --- Messung am Erzeugnis ----------------------------------------------------
pruefe() {  # so, anzahl-aufrufe, symbole...
  local so="$1" n="$2"; shift 2
  local need syms glob
  need="$(readelf -dW "$so" 2>/dev/null | grep -c 'NEEDED.*libandroid.so')"
  if [ "$need" = 1 ]; then ok "$(basename "$so" .so): DT_NEEDED libandroid.so"
  else nok "$(basename "$so" .so): DT_NEEDED libandroid.so fehlt (gefunden $need)"; fi
  syms="$(readelf --dyn-syms -W "$so" 2>/dev/null)"
  local miss=""
  for s in "$@"; do
    echo "$syms" | grep >/dev/null -c " FUNC .*UND .*$s\$" || miss="$miss $s"
  done
  if [ -z "$miss" ]; then ok "$(basename "$so" .so): alle $# Symbole als UND FUNC"
  else nok "$(basename "$so" .so): UND FUNC fehlt:$miss"; fi
  glob="$(readelf -rW "$so" 2>/dev/null | grep -c 'R_AARCH64_GLOB_DAT')"
  if [ "$glob" = "$n" ]; then ok "$(basename "$so" .so): $n GOT-Plaetze (GLOB_DAT), je Aufruf einer"
  else nok "$(basename "$so" .so): GLOB_DAT $glob statt $n"; fi
}
[ -f "$TMP/asset.so" ] && pruefe "$TMP/asset.so" 12 $ASSET_SYMS
[ -f "$TMP/looper.so" ] && pruefe "$TMP/looper.so" 8 $LOOPER_SYMS

# --- Gegenseite: ohne Import kein libandroid -------------------------------
cat > "$TMP/none.lyx" <<'LYX'
@export
fn probe(a: int64, b: int64, c: int64): int64 { return a + b; }
LYX
if baue "$TMP/none.lyx" "$TMP/none.so"; then
  if readelf -dW "$TMP/none.so" 2>/dev/null | grep >/dev/null -c libandroid; then nok "ohne Import: libandroid.so trotzdem eingetragen"
  else ok "ohne Import: kein DT_NEEDED libandroid.so"; fi
else nok "ohne Import uebersetzt nicht"; fi

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
