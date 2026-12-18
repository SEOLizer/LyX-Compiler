#!/usr/bin/env bash
# tests/alias_namensraum_3442_test.sh -- #3442, Teile 2 bis 4 der Nachbesserung.
#   A. Vorgabewerte bei Alias-Aufrufen (x86, arm64, riscv64): `m.addd(1)` mit
#      `b: int64 = 5` ergibt 6. Vorher Muell auf x86 und arm64 (x86: Vorgabe unter
#      der Marke "m_addd" gesucht; IR: Vorgabe nur bei Aufruf ohne Namensraum).
#   B. Gleichnamige oeffentliche Funktionen zweier Units (`e.Wert()`, `z.Wert()`):
#      x86 richtig (11 22). Auf dem IR-Weg (arm64, riscv64) gibt es keinen Namensraum
#      fuer oeffentliche Funktionen; der Aufruf bricht beim Uebersetzen LAUT ab,
#      statt die falsche Fassung zu rufen (vorher "11 11").
#   C. lyxos emitAlloc: die Fehlschlagspruefung steht am Erzeugnis (Bytemuster
#      `mov rax,rdx; test rax,rax; jnz +12; mov edi,1; mov eax,60; syscall`).
#      Vorher 0 Treffer. Kein Lauf: der LyxOS-Kern braucht KVM und das Abbild.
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
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

printf 'unit mylib2;\npub fn addd(a: int64, b: int64 = 5): int64 { return a + b; }\n' > "$TMP/mylib2.lyx"
printf 'unit eins3;\npub fn Wert(): int64 { return 11; }\n' > "$TMP/eins3.lyx"
printf 'unit zwei3;\npub fn Wert(): int64 { return 22; }\n' > "$TMP/zwei3.lyx"
printf 'import mylib2 as m;\nimport std.io;\nfn main(): int64 {\n  PrintStr(IntToStr(m.addd(1)));\n  PrintStr("\\n");\n  return 0;\n}\n' > "$TMP/d.lyx"
printf 'import eins3 as e;\nimport zwei3 as z;\nimport std.io;\nfn main(): int64 {\n  PrintStr(IntToStr(e.Wert()));\n  PrintStr(" ");\n  PrintStr(IntToStr(z.Wert()));\n  PrintStr("\\n");\n  return 0;\n}\n' > "$TMP/c.lyx"

tg_of() { case "$1" in x86) echo "";; arm64) echo "--target=arm64";; riscv) echo "--target=riscv64";; esac; }
run_of() { case "$1" in x86) echo "";; arm64) echo "$QEMU_ARM64";; riscv) echo "$QEMU_RISCV64";; esac; }

# A. Vorgabewert
for t in x86 arm64 riscv; do
  if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $(tg_of $t) d.lyx -o "$TMP/d_$t" ) >"$TMP/d_$t.log" 2>&1; then
    nok "[$t] Vorgabe: uebersetzt nicht"; continue; fi
  aus="$( ( ulimit -v 400000; timeout 60 $(run_of $t) "$TMP/d_$t" ) 2>&1 | tr -d '\n')"
  if [ "$aus" = "6" ]; then ok "[$t] m.addd(1) mit Vorgabe b=5 = 6"; else nok "[$t] m.addd(1) = '$aus' statt 6"; fi
done

# B. Gleichnamige pub-Funktionen
if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" c.lyx -o "$TMP/c_x86" ) >"$TMP/c_x86.log" 2>&1; then
  aus="$( ( ulimit -v 400000; timeout 60 "$TMP/c_x86" ) 2>&1 | tr -d '\n')"
  if [ "$aus" = "11 22" ]; then ok "[x86] e.Wert() und z.Wert() = 11 22"; else nok "[x86] '$aus' statt '11 22'"; fi
else nok "[x86] uebersetzt nicht"; fi
for t in arm64 riscv; do
  if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $(tg_of $t) c.lyx -o "$TMP/c_$t" ) >"$TMP/c_$t.log" 2>&1; then
    nok "[$t] Namensraum-Kollision uebersetzt (falsche Fassung moeglich)"
  elif grep -q "nicht eindeutig" "$TMP/c_$t.log"; then
    ok "[$t] Namensraum-Kollision bricht beim Uebersetzen laut ab"
  else nok "[$t] Abbruch ohne Meldung: $(head -c 200 "$TMP/c_$t.log")"; fi
done

# C. lyxos: Fehlschlagspruefung am Erzeugnis
printf 'import std.alloc;\nfn main(): int64 {\n  var p: int64 := alloc(64);\n  poke8(p, 65);\n  return 0;\n}\n' > "$TMP/al.lyx"
if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target=lyxos al.lyx -o "$TMP/al_los" ) >"$TMP/al.log" 2>&1; then
  n=$(python3 -I -c 'import sys;d=open(sys.argv[1],"rb").read();print(d.count(bytes.fromhex("4889d04885c0750cbf01000000b83c0000000f05")))' "$TMP/al_los")
  if [ "$n" -ge 1 ]; then ok "[lyxos] alloc-Fehlschlag: $n Stelle(n) mit Abbruch am Erzeugnis"; else nok "[lyxos] keine Fehlschlagspruefung im Erzeugnis"; fi
else nok "[lyxos] uebersetzt nicht"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
