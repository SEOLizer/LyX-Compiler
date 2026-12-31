#!/usr/bin/env bash
# #3481 — die NDK-Signaturen in std/android/{input,sensor,native_window,
# native_activity,gles2,asset}: JEDE deklarierte Funktion wird einmal gerufen
# (toter Zweig), und am Erzeugnis muss jeder Name als UND-Symbol stehen, mit
# DT_NEEDED seiner Bibliothek. Alle acht Units zugleich importiert, damit
# doppelte Namen auffallen. Die Aufloesung am Bionic-Lader misst
# tools/android_avd_nachweis.sh.
set -u
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
for t in readelf python3; do command -v "$t" >/dev/null || { echo "FAIL $t fehlt"; exit 1; }; done

python3 -I "$ROOT/tests/lib/ndk_rufe.py" "$ROOT" > "$TMP/all.lyx" || { echo "FAIL Aufrufprogramm"; exit 1; }
if ! ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/all.lyx" --target=android-arm64 --shared -o "$TMP/all.so" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht: $(grep -m3 -i error "$TMP/log")"; exit 1
fi
python3 -I "$ROOT/tests/lib/ndk_rufe.py" "$ROOT" --pruefe "$TMP/all.so"
