#!/usr/bin/env bash
# tests/lyxos_printchar_3874_test.sh -- #3874: PrintChar auf LyxOS.
#   Vorher: "unbekannter Name im Aufruf: PrintChar" -- die Lowerung (#2687) gab
#   es nur fuer arm64/riscv64; std/lyxvision/consts.lyx ruft PrintChar, damit
#   fehlten 16 lyxvision-Units im lyxos-Baum.
#   A. PrintChar uebersetzt fuer lyxos; die Unit-Quelle std/lyxvision/*.lyx auch.
#   B. Gegenseite: arm64 gibt dieselben Bytes weiter richtig aus (qemu).
#   Nicht gemessen: die Ausgabe am Geraet. Der lokale LBF-Lader liefert
#   Syscall-Ergebnisse in rax statt rdx (siehe CLAUDE.md, Messsonden), ein
#   Byte-Schreiben ueber Speicher bleibt dort ohne Wirkung.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
printf 'fn main(): int64 { PrintChar(72); PrintChar(105); PrintChar(10); return 7; }\n' > "$TMP/pc.lyx"
if ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/pc.lyx" -o "$TMP/pc.lbf" ) >"$TMP/pc.log" 2>&1; then ok "PrintChar uebersetzt fuer lyxos"
else nok "PrintChar lyxos: $(grep -E '^(lyxc|error)' "$TMP/pc.log" | tail -1)"; fi
fehl=""
for u in "$ROOT"/std/lyxvision/*.lyx; do
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=lyxos --with-objcode --compile-unit "$u" -o "$TMP/u.lyu" ) >"$TMP/u.log" 2>&1 || fehl="$fehl $(basename "$u")"
done
if [ -z "$fehl" ]; then ok "alle std/lyxvision-Units uebersetzen fuer lyxos"; else nok "lyxvision auf lyxos fehlt:$fehl"; fi
if [ -n "${QEMU_ARM64:-}" ]; then
  if ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/pc.lyx" -o "$TMP/pc_a" ) >"$TMP/a.log" 2>&1; then
    aus="$( ( ulimit -v 4000000; timeout 30 $QEMU_ARM64 "$TMP/pc_a" ) | od -An -c | tr -s ' ' | tr -d '\n')"; rc=${PIPESTATUS[0]}
    ( ulimit -v 4000000; timeout 30 $QEMU_ARM64 "$TMP/pc_a" >/dev/null ); rc=$?
    if [ "$aus" = " H i \\n" ] && [ "$rc" -eq 7 ]; then ok "arm64: Ausgabe 'Hi\\n', rc 7"; else nok "arm64: '$aus' rc $rc"; fi
  else nok "arm64 uebersetzt nicht"; fi
else nok "qemu arm64 fehlt -- NICHT gemessen"; fi
echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
