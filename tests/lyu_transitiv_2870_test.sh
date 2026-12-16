#!/usr/bin/env bash
# tests/lyu_transitiv_2870_test.sh — #2870: Funktionen einer .lyu, die nur
# TRANSITIV (ueber die .lyu einer anderen Unit) erreicht wird, lieferten auf dem
# IR-Weg einen Fremdwert (lyxos: 0x1000E000 statt 772). Gleiche Konstruktion
# hier mit zwei Mini-Units, gemessen auf arm64 und riscv64 unter qemu (gemeinsamer
# IR-Weg mit lyxos) und am IR von lyxos selbst.
#
# Ursache: lowerModule meldet die Funktionen der Deklarationen einer .lyu als
# body-lose Huellen an; die .lyu der nur transitiv erreichten Unit wurde danach
# angehaengt, ihr echter Eintrag stand HINTER der Huelle, und Aufrufe loesen den
# ERSTEN Eintrag eines Namens auf -- die Huelle (leerer Rumpf).
#
# Beide Seiten: die transitive Unit (bb) liefert richtig, und die direkt
# importierte (aa, ruft bb) tut es weiterhin. Ohne qemu entfaellt der Laufzeitteil.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

mkdir -p "$TMP/q/std"
printf 'unit std.bb;\npub fn V13(): int64 { return 0x0304; }\npub fn V12(): int64 { return 0x0303; }\n' > "$TMP/q/std/bb.lyx"
# aa nennt bb NUR im Kopf: keine Kopie von V13 im IR von aa
printf 'unit std.aa;\nimport std.bb;\npub fn Foo(x: int64): int64 { return x + 5; }\n' > "$TMP/q/std/aa.lyx"
printf 'import src.std.io;\nimport std.aa;\nfn main(): int64 {\n  PrintLn(V13());\n  PrintLn(V12());\n  PrintLn(Foo(1));\n  return 0;\n}\n' > "$TMP/m.lyx"

baum() { # ziel -> $TMP/t_<ziel>
  d="$TMP/t_$1"; mkdir -p "$d/std"; ln -sfn "$ROOT/src" "$d/src"; ln -sf "$ROOT/std/io.lyx" "$d/std/io.lyx"
  for u in bb aa; do
    "$LYXC" --std-path="$d:$TMP/q" -I "$TMP/q" --target="$1" --with-objcode --compile-unit "$TMP/q/std/$u.lyx" -o "$d/std/$u.lyu" >"$TMP/log" 2>&1 \
      || { no "$1: .lyu $u" "$(grep -i error "$TMP/log" | head -1)"; return 1; }
  done
}

for z in arm64 riscv64; do
  case $z in arm64) Q="$QEMU_ARM64" ;; riscv64) Q="$QEMU_RISCV64" ;; esac
  if [ -z "$Q" ]; then echo "SKIP $z: Emulator fehlt"; continue; fi
  baum $z || continue
  if ! "$LYXC" --std-path="$TMP/t_$z" --target=$z "$TMP/m.lyx" -o "$TMP/m_$z" >"$TMP/log" 2>&1; then no "$z: Uebersetzung" "$(grep -i error "$TMP/log" | head -1)"; continue; fi
  got="$(timeout 20 $Q "$TMP/m_$z" 2>&1 | tr '\n' ' ')"
  if [ "$got" = "772 771 6 " ]; then ok "$z: transitive .lyu liefert 772 771, direkte 6"; else no "$z" "erwartet '772 771 6 ', bekam '$got'"; fi
done

# lyxos laeuft hier nicht (braucht den Kernel): am IR messen. Die Eintraege, die ein
# Aufruf trifft (der ERSTE je Name), muessen Instruktionen tragen.
if baum lyxos; then
  "$LYXC" --std-path="$TMP/t_lyxos" --target=lyxos --dump-ir "$TMP/m.lyx" -o "$TMP/m.lbf" 2>&1 | grep '^fn [0-9]* \(V13\|V12\|Foo\) ' > "$TMP/fn.txt"
  for n in V13 V12 Foo; do
    erst="$(grep " $n " "$TMP/fn.txt" | head -1)"
    case "$erst" in
      *" n=0") no "lyxos: erster Eintrag $n ist leer" "$erst" ;;
      "") no "lyxos: $n fehlt in der Funktionstabelle" ;;
      *) ok "lyxos: erster Eintrag $n traegt Rumpf" ;;
    esac
  done
fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
