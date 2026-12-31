#!/usr/bin/env bash
# tools/android_avd_nachweis.sh — #3481/#3115, Stufe Emulator: android-arm64-
# Erzeugnisse am Bionic-Lader eines laufenden Geraets/AVD messen.
#   1. statisches Programm  2. dynamisches Programm (PIE, linker64)
#   3. dlopen der .so mit allen NDK-Signaturen aus std/android
#   4. APK: System.loadLibrary + JNI-Aufruf nativeAdd(3,4) == 7
# Exit 0 = alles gemessen und gruen, 1 = rot, 77 = Voraussetzung fehlt (KEIN
# Nachweis). Nicht Teil von `make test`. Vorher starten:
#   $ANDROID_HOME/emulator/emulator -avd <name> -no-window -read-only &
# Auf einem x86_64-AVD laeuft arm64 ueber die Befehlssatz-Uebersetzung
# (ndk_translation) -- das ersetzt kein arm64-Geraet.
set -u
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
skip() { echo "SKIP $1 -- NICHT gemessen"; exit 77; }
ADB="$SDK/platform-tools/adb"   # ein zweites adb anderer Version beendet den Server
[ -x "$ADB" ] || skip "kein adb unter $SDK"
[ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] || skip "kein gebootetes Geraet"
"$ADB" shell getprop ro.product.cpu.abilist | grep -q arm64-v8a || skip "Geraet ohne arm64-v8a"
API="$("$ADB" shell getprop ro.build.version.sdk | tr -d '\r')"
CC="$(ls "$SDK"/ndk/*/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android30-clang 2>/dev/null | tail -1)"
BT="$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)"
JAR="$SDK/platforms/android-$API/android.jar"
[ -n "$CC" ] || skip "kein NDK"

TMP="$(mktemp -d)"; D=/data/local/tmp/lyx3481; PKG=org.lyx.t3481
trap 'rm -rf "$TMP"; "$ADB" shell rm -rf $D >/dev/null 2>&1; "$ADB" uninstall $PKG >/dev/null 2>&1' EXIT
FAIL=0
ok() { echo "PASS $1"; }; no() { echo "FAIL $1"; FAIL=1; }
lyx() { ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=android-arm64 "$@" ) >"$TMP/log" 2>&1 || no "uebersetzt: $(grep -m2 -i error "$TMP/log")"; }

cat > "$TMP/s.lyx" <<'LYX'
import std.io;
var g: int64 := 40;
fn main(): int64 { g := g + 2; PrintLn("HalloVonLyx"); return g; }
LYX
cat > "$TMP/d.lyx" <<'LYX'
import std.io;
@capabilities([system.tty])
extern fn __android_log_write(prio: int64, tag: pchar, text: pchar): int64 link "liblog.so";
var g: int64 := 40;
var name: pchar := "HalloVonLyx";
fn main(): int64 { __android_log_write(4, "lyx"c, "x"c); g := g + 2; PrintLn(name); return g; }
LYX
cat > "$TMP/j.lyx" <<'LYX'
@jni(class="org.lyx.t3481.Main", method="nativeAdd")
pub fn nativeAdd(env: int64, thiz: int64, a: int32, b: int32): int32 { return a + b; }
LYX
cat > "$TMP/dl.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
int main(int c, char **v) {
  if (!dlopen(v[1], RTLD_NOW)) { printf("%s\n", dlerror()); return 1; }
  puts("geladen"); return 0;
}
C
lyx "$TMP/s.lyx" -o "$TMP/s"
lyx "$TMP/d.lyx" -o "$TMP/d"
python3 -I "$ROOT/tests/lib/ndk_rufe.py" "$ROOT" --max-api "$API" > "$TMP/n.lyx" || no "Aufrufprogramm"
lyx "$TMP/n.lyx" --shared -o "$TMP/n.so"
"$CC" "$TMP/dl.c" -o "$TMP/dl" -ldl || no "dlopen-Helfer"
"$ADB" shell mkdir -p $D
for f in s d dl n.so; do "$ADB" push "$TMP/$f" $D/$f >/dev/null 2>&1 || no "push $f"; done
"$ADB" shell "chmod 755 $D/*"
for f in s d; do
  aus="$("$ADB" shell "$D/$f; echo rc=\$?" 2>&1 | tr -d '\r' | tr '\n' ' ')"
  [ "$aus" = "HalloVonLyx rc=42 " ] && ok "Programm $f: $aus" || no "Programm $f: $aus"
done
aus="$("$ADB" shell "$D/dl $D/n.so" 2>&1 | tr -d '\r')"
[ "$aus" = geladen ] && ok "dlopen: alle NDK-Symbole bis API $API aufgeloest" || no "dlopen: $aus"

# --- APK ---------------------------------------------------------------------
if [ -x "$BT/aapt2" ] && [ -f "$JAR" ] && command -v javac >/dev/null && command -v keytool >/dev/null; then
  mkdir -p "$TMP/apk/lib/arm64-v8a" "$TMP/cls"
  lyx "$TMP/j.lyx" --shared -o "$TMP/apk/lib/arm64-v8a/liblyxt.so"
  cat > "$TMP/AndroidManifest.xml" <<XML
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="$PKG">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="$API"/>
  <application android:hasCode="true" android:extractNativeLibs="true"><activity android:name=".Main" android:exported="true"/></application>
</manifest>
XML
  cat > "$TMP/Main.java" <<'JAVA'
package org.lyx.t3481;
public class Main extends android.app.Activity {
  static native int nativeAdd(int a, int b);
  protected void onCreate(android.os.Bundle s) {
    super.onCreate(s);
    System.loadLibrary("lyxt");
    android.util.Log.i("lyx3481", "nativeAdd=" + nativeAdd(3, 4));
    finish();
  }
}
JAVA
  ( set -e; cd "$TMP"
    javac -source 11 -target 11 -classpath "$JAR" -d cls Main.java
    "$BT/d8" --lib "$JAR" --output apk cls/org/lyx/t3481/*.class
    "$BT/aapt2" link -I "$JAR" --manifest AndroidManifest.xml -o roh.apk
    cd apk; zip -qr ../roh.apk classes.dex lib; cd ..
    "$BT/zipalign" -f -p 4 roh.apk app.apk
    keytool -genkeypair -keystore k -storepass android -keypass android -alias a -keyalg RSA -dname CN=t -validity 2
    "$BT/apksigner" sign --ks k --ks-pass pass:android app.apk ) >"$TMP/apk.log" 2>&1 || no "APK-Bau: $(tail -3 "$TMP/apk.log")"
  "$ADB" install "$TMP/app.apk" >"$TMP/inst.log" 2>&1 || no "adb install: $(tail -2 "$TMP/inst.log")"
  "$ADB" logcat -c
  "$ADB" shell am start -W -n $PKG/.Main >/dev/null 2>&1
  aus=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    aus="$("$ADB" logcat -d -s lyx3481 2>/dev/null | grep -o 'nativeAdd=.*' | tr -d '\r')"; [ -n "$aus" ] && break; sleep 1
  done
  [ "$aus" = "nativeAdd=7" ] && ok "APK: JNI $aus" || no "APK: '$aus' $("$ADB" logcat -d | grep -m3 -E 'UnsatisfiedLink|dlopen failed')"
else
  echo "SKIP APK-Stufe (aapt2/android.jar/javac/keytool fehlt)"; [ $FAIL = 0 ] && exit 77
fi
[ $FAIL = 0 ]
