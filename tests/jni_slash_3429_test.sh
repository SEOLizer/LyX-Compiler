#!/usr/bin/env bash
# #3429 — @jni(class="com/example/MyApp") muss das JNI-Symbol
# Java_com_example_MyApp_add exportieren, nicht Java_com_0002fexample_....
# Die JNI-Konvention macht aus '/' und '.' im Klassenpfad je ein '_'; der
# Escape _0xxxx gilt nur fuer Nicht-ASCII-Zeichen. Gemessen an der .so
# (readelf --dyn-syms), beidseitig: Schrägstrich- und Punktform setzen dasselbe
# Symbol, und ein echtes '_' im Namen bleibt _1.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

command -v readelf >/dev/null 2>&1 || { echo "FAIL readelf fehlt"; exit 1; }

# baut eine .so mit @jni(class=$1, method="add") und liefert die dynsym-Namen
syms() {
  local cls="$1" name="$2"
  printf '@jni(class="%s", method="add")\npub fn Add(a: int64, b: int64): int64 { return a + b; }\n' "$cls" > "$TMP/$name.lyx"
  "$LYXC" "$TMP/$name.lyx" --target=android-arm64 --shared -o "$TMP/$name.so" >/dev/null 2>&1 || return 1
  readelf -W --dyn-syms "$TMP/$name.so" 2>/dev/null | awk '{print $NF}' | grep '^Java_' | sort
}

echo "=== #3429: Schraegstrich im class-Wert wird wie Punkt gemangelt ==="
s_slash="$(syms com/example/MyApp slash)" || { no "Uebersetzung (Schraegstrich)" "lyxc scheitert"; s_slash=""; }
s_dot="$(syms com.example.MyApp dot)" || { no "Uebersetzung (Punkt)" "lyxc scheitert"; s_dot=""; }

if [ "$s_slash" = "Java_com_example_MyApp_add" ]; then
  ok "class=com/example/MyApp exportiert Java_com_example_MyApp_add"
else
  no "class=com/example/MyApp exportiert Java_com_example_MyApp_add" "gemessen: $s_slash"
fi
case "$s_slash" in *0002f*) no "kein Escape _0002f im Symbol" "$s_slash" ;;
  *) ok "kein Escape _0002f im Symbol" ;; esac
if [ -n "$s_dot" ] && [ "$s_slash" = "$s_dot" ]; then
  ok "Schraegstrich- und Punktform setzen dasselbe Symbol"
else
  no "Schraegstrich- und Punktform setzen dasselbe Symbol" "slash=[$s_slash] dot=[$s_dot]"
fi

echo "=== #3429: Gegenprobe: echtes Unterstrich-Zeichen bleibt _1 ==="
s_us="$(syms com/my_app/Core under)" || s_us=""
if [ "$s_us" = "Java_com_my_1app_Core_add" ]; then
  ok "Unterstrich im Klassennamen wird _1"
else
  no "Unterstrich im Klassennamen wird _1" "gemessen: $s_us"
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
