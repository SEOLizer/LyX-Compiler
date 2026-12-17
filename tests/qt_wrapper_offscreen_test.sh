#!/usr/bin/env bash
# tests/qt_wrapper_offscreen_test.sh — #3381: der Wirkungstest der Qt5-Huelle (#3350,
# qt_wrapper/qt_wrapper_offscreen_test.cpp) hing an keinem Ziel und lief nie im Lauf.
# Hier wird die Huelle in ein TEMP-Verzeichnis gebaut (nicht in den Baum, anders als
# `make -C qt_wrapper test`) und der Test offscreen gefahren; jede PASS-/FAIL-Zeile
# des Harness zaehlt. Ohne Qt5-Entwicklungspakete oder g++ ist das SKIP, nicht gruen
# gemeldet (0 PASS) -- die Meldung nennt, was fehlt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
command -v g++ >/dev/null 2>&1 && command -v pkg-config >/dev/null 2>&1 && pkg-config --exists Qt5Widgets Qt5Core Qt5Gui 2>/dev/null \
  || { echo "SKIP g++/pkg-config/Qt5 (Qt5Widgets) fehlt: qt_wrapper nicht gebaut"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
CF="-std=c++17 -fPIC -O2 -Wall $(pkg-config --cflags Qt5Widgets Qt5Core Qt5Gui)"
LF="$(pkg-config --libs Qt5Widgets Qt5Core Qt5Gui)"
( ulimit -v 8000000
  g++ $CF -shared -o "$TMP/libqtlyx.so" "$ROOT/qt_wrapper/qt_wrapper.cpp" $LF &&
  g++ $CF -o "$TMP/harness" "$ROOT/qt_wrapper/qt_wrapper_offscreen_test.cpp" -L"$TMP" -lqtlyx $LF -Wl,-rpath,"$TMP" ) >"$TMP/bau.log" 2>&1 \
  || { echo "FAIL Huelle/Harness bauen nicht: $(grep -m1 -i error "$TMP/bau.log")"; echo "--- 0 PASS, 1 FAIL"; exit 1; }
OUT="$( cd "$TMP" && ulimit -v 8000000 && QT_QPA_PLATFORM=offscreen timeout 120 ./harness 2>&1 )"; rc=$?
echo "$OUT" | grep -E '^(PASS|FAIL)'
P=$(echo "$OUT" | grep -c '^PASS'); F=$(echo "$OUT" | grep -c '^FAIL')
[ "$rc" -ge 128 ] && { echo "FAIL Absturz rc=$rc"; F=$((F+1)); }
[ "$P" -ge 1 ] || { echo "FAIL Harness meldete keine Pruefung (rc=$rc)"; F=$((F+1)); }
echo "--- $P PASS, $F FAIL"; [ "$F" -eq 0 ] && [ "$rc" -eq 0 ]
