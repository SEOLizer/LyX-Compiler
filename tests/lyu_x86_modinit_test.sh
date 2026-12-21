#!/usr/bin/env bash
# x86-64: Anfangswerte einer Unit im Objektabbild der .lyu (--with-objcode).
#
# Das Abbild nimmt vom Datenbereich nur den Code der Unit mit; die Slots ihrer
# Modulvariablen gehoeren dem Wirt und hatten dort keinen Anfangswert. Folgen:
#   * `con T: [N]int64` (#3174): der Slot blieb 0 -- jeder Zugriff ein SIGSEGV;
#   * `var X: int64 := 5`, Zeichenkette, Laufzeitwert: still 0;
#   * eine Unit, die eine solche Unit einbindet, trug eine Sammelfunktion mit
#     UNDEF-Verweis `__lyx_modinit_0`: "undefined function" beim Binden
#     (std.crypto.aesgcm -> aescore und alle TLS-Units).
# Jetzt traegt das Abbild "__lyx_modinit@<unit>" als Funktionssymbol; der
# einbindende Compiler ruft es aus seiner Sammelfunktion.
#
# GEMESSEN WIRD AUSGEFUEHRT, gegen einen reinen .lyu-Baum (keine Quelle im
# Suchpfad) und gegen die Quelle als Gegenprobe. Beide Seiten: ohne die
# Zwischenunit, mit ihr, und mit beiden (die Init-Funktion laeuft genau einmal).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$T/src/mi" "$T/lyu/mi" "$T/leer"

cat > "$T/src/mi/a.lyx" <<'LYX'
unit mi.a;
con TAB: [4]int64 := [10, 20, 30, 40];
var RT: int64 := Sieben();
var K: int64 := 5;
var S: pchar := "hallo"c;
var N: int64 := 0;
var C: int64 := Zaehle();
// #3849: beschreibbare Felder der Unit (der Block des Abbilds liegt im nicht
// beschreibbaren Codesegment des Wirts) und ein `pub con` Feld in der .lyu.
var BUF: [4]int64;
var INI: [3]int64 := [5, 6, 7];
pub con PT: [4]int64 := [1, 2, 3, 0 - 4];
pub var PV: [2]int64;
fn Sieben(): int64 { return 7; }
pub fn Schreib(i: int64, v: int64): int64 { BUF[i] := v; return BUF[i]; }
pub fn Zaehl(i: int64): int64 { BUF[i] := BUF[i] + 1; return BUF[i]; }
pub fn Zaehl2(i: int64): int64 { var a: int64 := Zaehl(i); var b: int64 := Zaehl(i); return a * 10 + b; }
pub fn IniZaehl(i: int64): int64 { INI[i] := INI[i] + 1; return INI[i]; }
pub fn PvSetze(i: int64, v: int64): int64 { PV[i] := v; return PV[i]; }
fn Zaehle(): int64 { N := N + 1; return N; }
pub fn TabAt(i: int64): int64 { return TAB[i]; }
pub fn Rt(): int64 { return RT; }
pub fn Kk(): int64 { return K; }
pub fn Zweites(): int64 { return S[1] as int64; }
pub fn Einmal(): int64 { return C; }
LYX
cat > "$T/src/mi/b.lyx" <<'LYX'
unit mi.b;
import mi.a;
var Q: int64 := Rt() * 2;
pub fn ViaA(i: int64): int64 { return TabAt(i) + 1; }
pub fn Abgeleitet(): int64 { return Q; }
LYX

for u in a b; do
  "$LYXC" --std-path="$T/src" --with-objcode --compile-unit "$T/src/mi/$u.lyx" -o "$T/lyu/mi/$u.lyu" > "$T/bau_$u.log" 2>&1 \
    && ok "Unit mi.$u als .lyu mit Objektabbild" || nok "mi.$u nicht uebersetzbar: $(grep -i error "$T/bau_$u.log" | head -1)"
done

# prog <Name> <Importe> <Ausdruck> <erwartet>; liest nur die .lyu
prog() {
  local n="$1" imp="$2" ex="$3" want="$4" rc
  printf '%s\nfn main(): int64 { return %s; }\n' "$imp" "$ex" > "$T/$n.lyx"
  if ! ( cd "$T/leer" && "$LYXC" --std-path="$T/lyu" -I"$T/lyu" "$T/$n.lyx" -o "$T/$n" ) > "$T/$n.log" 2>&1; then
    nok "$n: Binden scheitert: $(grep -iE 'error' "$T/$n.log" | head -1)"; return
  fi
  "$T/$n" >/dev/null 2>&1; rc=$?
  [ "$rc" = "$want" ] && ok "$n .lyu: $ex = $rc" || nok "$n .lyu: $ex lieferte $rc statt $want"
  # Gegenprobe: dieselbe Rechnung aus der Quelle
  ( cd "$T/leer" && "$LYXC" --std-path="$T/src" "$T/$n.lyx" -o "$T/$n.q" ) > "$T/$n.qlog" 2>&1
  "$T/$n.q" >/dev/null 2>&1; rc=$?
  [ "$rc" = "$want" ] && ok "$n Quelle: gleiche Zahl" || nok "$n Quelle: $rc statt $want"
}

# ohne Zwischenunit
prog p_tab   'import mi.a;' 'TabAt(2)' 30
prog p_rt    'import mi.a;' 'Rt()' 7
prog p_k     'import mi.a;' 'Kk()' 5
# #3849: beschreibbare Felder -- vor dem Fix SIGSEGV beim ersten Schreiben (Slot 0)
prog p_schr  'import mi.a;' 'Schreib(2, 77)' 77
prog p_zaehl 'import mi.a;' 'Zaehl2(1)' 12
prog p_ini   'import mi.a;' 'IniZaehl(1)' 7
prog p_pv    'import mi.a;' 'PvSetze(1, 9)' 9
# pub con Feld: die .lyu beschreibt es, der Einbindende liest es (vorher: "Quelle der
# importierten Unit nicht lesbar", die Unit blieb quellpflichtig)
prog p_pt    'import mi.a;' 'PT[2]' 3
prog p_ptn   'import mi.a;' '0 - PT[3]' 4
prog p_s     'import mi.a;' 'Zweites()' 97
# ueber die Zwischenunit: nur mi.b wird genannt, mi.a kommt als Import der .lyu
prog p_via   'import mi.b;' 'ViaA(2)' 31
# Reihenfolge: b rechnet mit RT aus a -- a muss VOR b initialisieren (7 * 2)
prog p_ord   'import mi.b;' 'Abgeleitet()' 14
# beide genannt: die Init-Funktion von a laeuft genau einmal (Zaehler 1, nicht 2)
prog p_zwei  'import mi.a; import mi.b;' 'Einmal() * 100 + Abgeleitet()' 114
prog p_zwei2 'import mi.b; import mi.a;' 'Einmal() * 100 + Abgeleitet()' 114

# Die Sammelfunktion einer Unit ist kein Symbol des Abbilds mehr (UNDEF-Verweis)
python3 -I - "$T/lyu/mi/b.lyu" > "$T/sym.txt" 2>&1 <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
i = d.find(b'\x7fELF')
print('UNDEF_MODINIT' if i >= 0 and b'__lyx_modinit_' in d[i:] else 'sauber')
PY
[ "$(cat "$T/sym.txt")" = sauber ] && ok "b.lyu traegt keinen Verweis auf __lyx_modinit_<n>" || nok "b.lyu verweist auf __lyx_modinit_<n>"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
