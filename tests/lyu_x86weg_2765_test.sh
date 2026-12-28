#!/usr/bin/env bash
# #2765  Der Vorkompilatbaum fuer win64 war nicht konsumierbar: jede
#        Uebersetzung dagegen scheiterte an
#
#          .lyu: Layout von 'StringBuilder' weicht ab:
#                Datei Groesse 24 Typwort 0, dieses Ziel Groesse 32 Typwort 1
#
#        Ursache war EINE Bedingung in src/lyxc.lyx: `if self.target !=
#        LYX_TC_X86_64` schickte beim Schreiben der .lyu jedes andere Ziel ueber
#        den IR-Weg -- win64 eingeschlossen, obwohl dessen Code der x86-Codegen
#        erzeugt. In der Datei stand damit das IR-Layout, der Verbraucher
#        erwartete das x86-Layout.
#
#        Belegt am Erzeugnis: `k.a := …` wird fuer win64 als
#        `mov %rsi,0x8(%rax)` emittiert -- erstes Feld auf +8, VMT auf 0, also
#        x86-Layout. Und macos-x86_64 war genauso betroffen (dieselbe
#        Dateigroesse, derselbe IR-Weg) -- das war eine VORHERSAGE aus der
#        Codelage und hat sich bestaetigt.
#
#        Zwei Teile, beide noetig:
#          (a) Die Bedingung fragt jetzt nach der CODEERZEUGUNG (x86_64,
#              macos-x86_64, windows-x86_64 nehmen den x86-Codegen).
#          (b) Das Objektabbild wurde fuer diese Ziele gar nicht geschrieben
#              (Bedingung hing an LYU_ARCH_X86_64, und die Ebene heisst
#              x86_64_win bzw. macosx64), und der Verbraucher fragte mit einer
#              FESTEN Konstante danach. Ohne (b) uebersetzt `import std.io;`,
#              aber jeder Methodenaufruf scheitert an "stammt aus einer .lyu
#              ohne Objektcode" -- dieselbe Lage wie #2766.
#
# Geprueft wird selbsttragend: eine eigene Unit, eine eigene Klasse, kein
# Baumbau. Und beide Seiten -- ohne Abbild MUSS es weiter laut scheitern.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/vb.lyx" <<'LYX'
unit vb;
pub type TK = class {
  a: int64;
  b: int64;
  virtual fn Wert(): int64 { return 42; }
  fn Ohne(): int64 { return 43; }
};
LYX
cat > "$T/p.lyx" <<'LYX'
import vb;
import std.io;
fn main(): int64 {
  var k: TK := new TK();
  k.a := 1; k.b := 2;
  Print("NV "); PrintInt(k.Ohne()); PrintLn("");
  return 0;
}
LYX

# ── 1) Die .lyu traegt fuer beide x86-Codegen-Ziele ein Abbild
for z in win64 macos-x86_64; do
  case "$z" in
    win64)        ebene="x86_64_win" ;;
    macos-x86_64) ebene="macosx64" ;;
  esac
  if ( cd "$T" && timeout 300 "$LYXC" --std-path="$ROOT" --target="$z" --with-objcode \
         --compile-unit vb.lyx -o "vb_$z.lyu" ) > "$T/u_$z.log" 2>&1; then
    info="$( timeout 120 "$LYXC" --unit-info "$T/vb_$z.lyu" 2>&1 )"
    if printf '%s' "$info" | grep >/dev/null -c "Objekt:.*fuer $ebene"; then
      pr ok "#2765 $z: die .lyu traegt ein Objektabbild fuer $ebene"
    else
      pr no "#2765 $z: kein Abbild -- '$(printf '%s' "$info" | grep -i 'Objekt:' | head -1)'"
    fi
  else
    pr no "#2765 $z: die Unit uebersetzt nicht: $(grep -iE 'error' "$T/u_$z.log" | head -1)"
  fi
done

# ── 2) Ein Programm MIT Methodenaufruf uebersetzt gegen die .lyu
#
# Gebaut wird in einem Verzeichnis, in dem nur die .lyu liegt -- sonst
# bevorzugt der Resolver die Quelle und die Messung ist wertlos.
mkdir -p "$T/nur"
cp "$T/vb_win64.lyu" "$T/nur/vb.lyu" 2>/dev/null || true
cp "$T/p.lyx" "$T/nur/"
if ( cd "$T/nur" && timeout 300 "$LYXC" --std-path="$ROOT" -I. --target=win64 --format=pe \
       p.lyx -o p.exe ) > "$T/p.log" 2>&1; then
  pr ok "#2765 ein Methodenaufruf aus der .lyu uebersetzt fuer win64"
  if [ -s "$T/nur/p.exe" ]; then
    pr ok "#2765 und es entsteht ein PE ($(stat -c%s "$T/nur/p.exe") Byte)"
  else
    pr no "#2765 kein Erzeugnis, obwohl der Aufruf gelang"
  fi
else
  pr no "#2765 Methodenaufruf scheitert: $(grep -iE 'error' "$T/p.log" | head -1)"
fi

# ── 3) Die WIRKUNG, wenn wine da ist
if command -v wine >/dev/null 2>&1 && [ -s "$T/nur/p.exe" ]; then
  aus="$( cd "$T/nur" && WINEDEBUG=-all timeout 120 wine p.exe 2>/dev/null | tr -d '\r' )"
  if printf '%s' "$aus" | grep >/dev/null -c "NV 43"; then
    pr ok "#2765 das Erzeugnis LAEUFT unter wine und rechnet richtig (NV 43)"
  else
    pr no "#2765 unter wine kommt '$(printf '%s' "$aus" | head -c 80)' statt 'NV 43'"
  fi
else
  echo "HINWEIS wine fehlt -- die Laufpruefung wurde uebersprungen"
fi

# ── 4) Eine VIRTUELLE Methode aus dem Abbild muss LAUFEN
#
# #2777: Hier stand die umgekehrte Pruefung -- "bricht laut ab, statt
# abzustuerzen". Der Grund war ein Riegel in cg_lyuVmtNachziehen, und der ist
# weg, weil die Ursache gefunden ist: fuer denselben VMT-Platz meldeten zwei
# Aufrufer einen Patch an (Melderumpf und echter Rumpf), und die
# Basisrelokation wurde je Patch registriert. Das PE-Backend addierte sein
# Delta damit ZWEIMAL -- der Platz trug 0x27FC02FB0 statt der Methodenadresse,
# und der Aufruf lief in einen Seitenfehler.
#
# Nicht eine FEHLENDE Verschiebung also, sondern eine doppelte. Seit #2777
# schreibt und registriert nur der letzte Patch je Platz.
#
# Der Absturzfall bleibt als eigene Pruefung stehen: wer die Entdoppelung
# entfernt, bekommt ihn wieder, und dann soll es hier stehen und nicht in
# einem Protokoll von wine.
cat > "$T/nur/v.lyx" <<'LYX'
import vb;
import std.io;
fn main(): int64 {
  var k: TK := new TK();
  k.a := 1;
  Print("V "); PrintInt(k.Wert()); PrintLn("");
  return 0;
}
LYX
if ( cd "$T/nur" && timeout 300 "$LYXC" --std-path="$ROOT" -I. --target=win64 --format=pe \
       v.lyx -o v.exe ) > "$T/v.log" 2>&1 && [ -s "$T/nur/v.exe" ]; then
  if command -v wine >/dev/null 2>&1; then
    vaus="$( cd "$T/nur" && WINEDEBUG=-all timeout 120 wine v.exe 2>&1 | tr -d '\r' )"
    if printf '%s' "$vaus" | grep >/dev/null -c "V 42"; then
      pr ok "#2777 ein virtueller Aufruf aus dem Abbild LAEUFT (V 42)"
    elif printf '%s' "$vaus" | grep >/dev/null -ciE "page fault|Unhandled"; then
      pr no "#2777 ein virtueller Aufruf STUERZT AB -- die Entdoppelung der Basisrelokation fehlt"
    elif printf '%s' "$vaus" | grep >/dev/null -c "liegt nur als .lyu vor"; then
      pr no "#2777 der Melde-Stub steht noch im VMT-Platz -- cg_lyuVmtNachziehen zieht nicht nach"
    else
      pr no "#2777 virtueller Aufruf: unerwartete Ausgabe '$(printf '%s' "$vaus" | head -c 80)'"
    fi
  else
    echo "HINWEIS wine fehlt -- der virtuelle Fall wurde nicht ausgefuehrt"
  fi
else
  pr no "#2777 das Programm mit virtuellem Aufruf uebersetzt nicht: $(grep -iE 'error' "$T/v.log" | head -1)"
fi

# ── 5) Gegenprobe: OHNE Abbild traegt die .lyu keines, und das Erzeugnis
#      traegt den Melde-Stub.
#
# Die Uebersetzung GELINGT dabei: eine virtuelle Methode aus einer .lyu bekommt
# seit #2014 einen Rumpf, der sich meldet -- der Abbruch kommt zur Laufzeit.
# Ein Test, der hier einen Uebersetzungsfehler erwartet, misst das Falsche;
# genau darauf bin ich beim Schreiben hereingefallen.
rm -rf "$T/ohne"; mkdir -p "$T/ohne"
if ( cd "$T" && timeout 300 "$LYXC" --std-path="$ROOT" --target=win64 \
       --compile-unit --without-objcode vb.lyx -o "$T/ohne/vb.lyu" ) > "$T/uo.log" 2>&1; then
  info2="$( timeout 120 "$LYXC" --unit-info "$T/ohne/vb.lyu" 2>&1 )"
  if printf '%s' "$info2" | grep >/dev/null -c "Objekt:  keines"; then
    pr ok "#2765 Gegenprobe: mit --without-objcode traegt die .lyu kein Abbild"
  else
    pr no "#2765 Gegenprobe: '$(printf '%s' "$info2" | grep -i 'Objekt:' | head -1)'"
  fi
  cp "$T/nur/v.lyx" "$T/ohne/"
  if ( cd "$T/ohne" && timeout 300 "$LYXC" --std-path="$ROOT" -I. --target=win64 --format=pe \
         v.lyx -o vo.exe ) > "$T/vo.log" 2>&1 && [ -s "$T/ohne/vo.exe" ]; then
    if strings -a "$T/ohne/vo.exe" | grep >/dev/null -c "liegt nur als .lyu vor"; then
      pr ok "#2765 Gegenprobe: ohne Abbild traegt das Erzeugnis den Melde-Stub"
    else
      pr no "#2765 Gegenprobe: der Melde-Stub fehlt im Erzeugnis -- der Waechter ist stillgelegt"
    fi
  else
    pr no "#2765 Gegenprobe: das Programm ohne Abbild uebersetzt nicht"
  fi
else
  pr no "#2765 Gegenprobe: die Unit ohne Abbild uebersetzt nicht"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: x86-Codegen-Ziele schreiben das x86-Layout und ein Abbild; ohne Abbild bleibt der Waechter laut (#2765)"
