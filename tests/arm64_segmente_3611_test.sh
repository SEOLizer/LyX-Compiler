#!/usr/bin/env bash
# tests/arm64_segmente_3611_test.sh — #3611: arm64-Erzeugnisse haben kein
# PT_LOAD-Segment mit W und X zugleich (W^X), und Zeichenkettenliterale sind
# beschreibbar.
#
# Ursache (gemessen vor dem Fix): Zeichenkettenliterale lagen inline im Code
# (R-X), StrSetChar darauf gab SIGSEGV. writeELFExecDynamic (extern fn) legte
# Code, GOT und Modulvariablen in EIN Segment mit RWX. Der Fix legt Literale
# und GOT-Plaetze in den beschreibbaren Pool (RW-Segment), adressiert ueber
# ADRP+ADD bzw. ADRP+LDR.
#
# Gemessen wird die WIRKUNG an drei Erzeugnisarten (statisch, dynamisch mit
# extern fn, --shared) und in beiden Richtungen:
#   - kein LOAD-Segment mit W und X zugleich (readelf -lW);
#   - das Codesegment ist genau R E (nicht beschreibbar);
#   - ein Schreibzugriff auf ein Literal kommt an (qemu-aarch64 gibt den
#     geaenderten Text aus; bei .so ruft ein C-Wirt dlopen/dlsym auf);
#   - die Modulvariable und der GOT-Platz (extern fn) laufen ebenfalls.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! command -v readelf >/dev/null 2>&1; then echo "FAIL readelf fehlt — NICHT gemessen"; exit 1; fi
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt — NICHT gemessen"; exit 1; fi
CC=aarch64-linux-gnu-gcc
command -v "$CC" >/dev/null || { echo "FAIL $CC fehlt — NICHT gemessen"; exit 1; }
SYSROOT=/usr/aarch64-linux-gnu
[ -d "$SYSROOT" ] || { echo "FAIL $SYSROOT fehlt — NICHT gemessen"; exit 1; }

# Flags aller PT_LOAD-Segmente, eine Zeile je Segment, z. B. "RE" / "RW" / "RWE".
loads() { readelf -lW "$1" | awk '/^ *LOAD/ { s=$0; gsub(/0x[0-9a-fA-F]+/,"",s); gsub(/LOAD/,"",s); gsub(/ /,"",s); print s }'; }
# Kein Segment zugleich schreib- und ausfuehrbar? (exit 0 = ja, W^X haelt)
wx_frei2() { loads "$1" | awk '/W/ && /E/ {bad=1} END {exit bad+0}'; }

# --- Programme -------------------------------------------------------------
cat > "$TMP/gbl.lyx" <<'LYX'
unit main;
var g: int64 := 5;
fn main(): int64 { g := g + 37; PrintInt(g); PrintStr(" "); return 0; }
LYX

# Literal beschreiben, statisch (kein extern fn).
cat > "$TMP/lit.lyx" <<'LYX'
fn main(): int64 {
    var a: pchar := "abc";
    StrSetChar(a, 0, 88);
    PrintStr(a);
    PrintStr(" ");
    return 0;
}
LYX

# extern fn (writeELFExecDynamic): Literal, GOT-Platz und Modulvariable zugleich.
cat > "$TMP/dyn.lyx" <<'LYX'
import std.io;
var g: int64 := 5;
@cap(system.ffi)
extern fn labs(x: int64): int64 link "libc.so.6";
fn main(): int64 {
    var a: pchar := "abc";
    StrSetChar(a, 0, 88);
    g := g + 37;
    PrintStr(a);
    PrintStr(" ");
    PrintInt(labs(0 - 42));
    PrintStr(" ");
    PrintInt(g);
    PrintStr(" ");
    return 0;
}
LYX

# --shared: exportierte Funktion, die ein Literal beschreibt; ausgefuehrt von einem C-Wirt.
cat > "$TMP/so.lyx" <<'LYX'
@export
fn w(): int64 {
    var a: pchar := "abc";
    StrSetChar(a, 0, 88);
    return StrCharAt(a, 0);
}
fn main(): int64 { return 0; }
LYX
cat > "$TMP/host.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
int main(void) {
  void *h = dlopen("./libw.so", RTLD_NOW);
  if (!h) { puts(dlerror()); return 1; }
  long (*f)(void) = (long (*)(void))dlsym(h, "w");
  if (!f) { puts("kein Symbol w"); return 1; }
  printf("%ld\n", f());
  return 0;
}
C

# --- Erzeugnisse -----------------------------------------------------------
build() { ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=arm64 "$1" -o "$2" ) >"$2.log" 2>&1; }

build "$TMP/gbl.lyx" "$TMP/gbl" || nok "gbl: Uebersetzung rc!=0"
build "$TMP/lit.lyx" "$TMP/lit" || nok "lit: Uebersetzung rc!=0"
build "$TMP/dyn.lyx" "$TMP/dyn" || nok "dyn: Uebersetzung rc!=0"
( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=arm64 --shared "$TMP/so.lyx" -o "$TMP/libw.so" ) >"$TMP/so.log" 2>&1 \
  || nok "so: --shared-Uebersetzung rc!=0"

# --- 1. W^X: kein LOAD mit W und X zugleich, je Erzeugnis -------------------
for f in gbl lit dyn libw.so; do
  [ -f "$TMP/$f" ] || { nok "$f: kein Erzeugnis"; continue; }
  if wx_frei2 "$TMP/$f"; then ok "$f: kein LOAD-Segment mit W und X zugleich ($(loads "$TMP/$f" | tr '\n' ' '))"
  else nok "$f: LOAD-Segment mit W und X zugleich ($(loads "$TMP/$f" | tr '\n' ' '))"; fi
done

# --- 2. Gegenseite: das Codesegment ist genau R E (nicht beschreibbar) ------
for f in gbl lit dyn libw.so; do
  [ -f "$TMP/$f" ] || continue
  if loads "$TMP/$f" | grep >/dev/null -cx 'RE'; then ok "$f: Codesegment ist R E"
  else nok "$f: kein Codesegment R E ($(loads "$TMP/$f" | tr '\n' ' '))"; fi
done

# --- 3. Wirkung: Schreibzugriffe kommen an ----------------------------------
out="$(timeout 60 "$QEMU_ARM64" "$TMP/lit" 2>&1; echo "rc=$?")"
if [ "$out" = "Xbc rc=0" ]; then ok "lit laeuft unter qemu: Literal beschrieben"
else nok "lit unter qemu: erwartet 'Xbc rc=0', bekam '$out'"; fi

out="$(timeout 60 "$QEMU_ARM64" "$TMP/gbl" 2>&1; echo "rc=$?")"
if [ "$out" = "42 rc=0" ]; then ok "gbl laeuft unter qemu: 42"
else nok "gbl unter qemu: erwartet '42 rc=0', bekam '$out'"; fi

out="$(timeout 60 "$QEMU_ARM64" -L "$SYSROOT" "$TMP/dyn" 2>&1; echo "rc=$?")"
if [ "$out" = "Xbc 42 42 rc=0" ]; then ok "dyn laeuft unter qemu: Literal, extern fn (labs) und Modulvariable"
else nok "dyn unter qemu: erwartet 'Xbc 42 42 rc=0', bekam '$out'"; fi

# .so: C-Wirt laedt die Bibliothek, ruft w(), erwartet 'X' = 88.
"$CC" -O0 -o "$TMP/host" "$TMP/host.c" -ldl 2>"$TMP/host.log" || { nok "C-Wirt uebersetzt nicht"; }
if [ -x "$TMP/host" ]; then
  out="$(cd "$TMP" && timeout 60 "$QEMU_ARM64" -L "$SYSROOT" "$TMP/host" 2>&1; echo "rc=$?")"
  if [ "$out" = $'88\nrc=0' ]; then ok "libw.so laeuft unter qemu: Literal beschrieben (w() = 88)"
  else nok "libw.so unter qemu: erwartet '88 rc=0', bekam '$out'"; fi
fi

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
