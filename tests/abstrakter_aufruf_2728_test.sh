#!/bin/bash
# #2728  Ein Aufruf einer ABSTRAKTEN virtuellen Methode ueber den Basistyp
#        lieferte auf den IR-Zielen still den Inhalt eines Registers, statt
#        abzubrechen. Gemessen bei 1.2.55J, vor dem Fix:
#
#          x86_64   bricht ab (richtig, seit #1643)
#          arm64    rc=0, "NACH dem Aufruf, r=124621852667904"
#          riscv64  rc=0, "NACH dem Aufruf, r=0"
#
#        Die riscv-Form ist die gefaehrliche: eine plausible 0.
#
#        Ursache: _classOwnHasMethod fragte nur, ob die Methode DEKLARIERT
#        ist. Bit 3 von iVal (abstrakt) wurde nicht ausgewertet, also loeste
#        die abstrakte Deklaration auf, der Aufruf wurde emittiert und sprang
#        in einen leeren Eintrag. Der laute Zweig aus #2709 greift nur, wenn
#        GAR NICHTS aufloest -- hier loeste etwas auf, nur ohne Rumpf.
#
#        Dieser Test prueft die WIRKUNG, nicht das Vorhandensein der Meldung:
#        die Zeichenkette steht im Erzeugnis beider Faelle, weil der
#        Panikzweig immer erzeugt wird und nur zur Laufzeit genommen wird.
#        Ein Test auf "Meldung im Binary" waere also gruen gewesen, obwohl
#        der Defekt offen ist.
#
# lyxos geht denselben ir_lower-Weg, ist lokal aber nicht ausfuehrbar: der
# LBF-Lader scheitert an `new` (LyxOS liefert Syscall-Ergebnisse in rdx,
# Linux in rax). arm64 und riscv64 sind die Gegenmessung auf demselben Weg.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. tests/lib/qemu.sh                                      # #2048: beide Paketnamen
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── Fall 1: Aufruf der abstrakten Methode ueber die Basis
cat > "$T/ab.lyx" <<'LYX'
import std.io;
type TBasis = class {
  w: int64;
  virtual abstract fn Fehlt(): int64;
  fn Ruf(): int64 { return self.Fehlt(); }
}
fn main(): int64 {
  var o: TBasis := new TBasis();
  PrintLn("VOR");
  var r: int64 := o.Ruf();
  Print("NACH r="); PrintInt(r); PrintLn("");
  return 0;
}
LYX

# ── Fall 2: Ueberschreibung, dritte Stufe, Basisbezug, nie gerufen
cat > "$T/ok.lyx" <<'LYX'
import std.io;
type TBasis = class {
  w: int64;
  virtual abstract fn Fehlt(): int64;
  fn Ruf(): int64 { return self.Fehlt(); }
}
type TKind  = class extends TBasis { override fn Fehlt(): int64 { return 42; } }
type TEnkel = class extends TKind { }
fn main(): int64 {
  var k: TKind := new TKind();
  Print("KIND "); PrintInt(k.Ruf()); PrintLn("");
  var e: TEnkel := new TEnkel();
  Print("ENKEL "); PrintInt(e.Ruf()); PrintLn("");
  var b: TBasis := k as TBasis;
  Print("BASIS "); PrintInt(b.Ruf()); PrintLn("");
  PrintLn("NIEGERUFEN ok");
  return 0;
}
LYX

mess() { # $1 ziel, $2 emulator ("" = direkt)
  local ziel="$1" emu="$2" lauf
  for f in ab ok; do
    if ! timeout 300 "$LYXC" --std-path="$ROOT" --target="$ziel" "$T/$f.lyx" -o "$T/$f.$ziel" >"$T/$f.$ziel.log" 2>&1; then
      pr no "$ziel: $f.lyx uebersetzt nicht: $(grep -iE 'error' "$T/$f.$ziel.log" | head -1)"
      return
    fi
  done

  if [ -z "$emu" ]; then lauf=""; else lauf="$emu"; fi

  # Fall 1: muss abbrechen, die Namen nennen, und NACH darf nicht erscheinen.
  ( ulimit -v 4000000; timeout 120 $lauf "$T/ab.$ziel" ) > "$T/ab.$ziel.out" 2>&1
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    pr ok "$ziel: abstrakter Aufruf bricht ab (rc=$rc)"
  else
    pr no "$ziel: abstrakter Aufruf laeuft durch (rc=0) -- stiller Registerinhalt"
  fi
  if grep -q "abstrakte Methode TBasis.Fehlt" "$T/ab.$ziel.out"; then
    pr ok "$ziel: die Meldung nennt Klasse und Methode"
  else
    pr no "$ziel: Meldung fehlt oder nennt die Namen nicht: '$(head -c 120 "$T/ab.$ziel.out" | tr -d '\n')'"
  fi
  # Der eigentliche Beweis: die Zeile NACH dem Aufruf wurde nie erreicht.
  if grep -q "^VOR" "$T/ab.$ziel.out" && ! grep -q "NACH r=" "$T/ab.$ziel.out"; then
    pr ok "$ziel: der Lauf endet VOR der Zeile nach dem Aufruf"
  else
    pr no "$ziel: der Lauf lief weiter -- '$(grep 'NACH r=' "$T/ab.$ziel.out" | head -1)'"
  fi

  # Fall 2: beide Seiten messen -- der Abbruch darf die normale Dispatch nicht treffen.
  ( ulimit -v 4000000; timeout 120 $lauf "$T/ok.$ziel" ) > "$T/ok.$ziel.out" 2>&1
  local rc2=$?
  local kind enkel basis
  kind=$(sed -n 's/^KIND //p' "$T/ok.$ziel.out" | tail -1)
  enkel=$(sed -n 's/^ENKEL //p' "$T/ok.$ziel.out" | tail -1)
  basis=$(sed -n 's/^BASIS //p' "$T/ok.$ziel.out" | tail -1)
  if [ "$rc2" -eq 0 ] && [ "$kind" = "42" ] && [ "$enkel" = "42" ] && [ "$basis" = "42" ]; then
    pr ok "$ziel: Ueberschreibung, dritte Stufe und Basisbezug liefern weiter 42"
  else
    pr no "$ziel: rc=$rc2 KIND='$kind' ENKEL='$enkel' BASIS='$basis' (je 42 erwartet)"
  fi
  if grep -q "NIEGERUFEN ok" "$T/ok.$ziel.out"; then
    pr ok "$ziel: eine nie gerufene abstrakte Methode bleibt zulaessig"
  else
    pr no "$ziel: Programm mit nie gerufener abstrakter Methode laeuft nicht durch"
  fi
}

# x86 ging schon vor dem Fix (#1643) -- bleibt als Gegenmessung im Lauf.
mess linux ""

if [ -n "$QEMU_ARM64" ]; then
  mess arm64 "$QEMU_ARM64"
else
  echo "SKIP arm64: kein qemu-aarch64 gefunden"
fi

if [ -n "$QEMU_RISCV64" ]; then
  mess riscv "$QEMU_RISCV64"
else
  echo "SKIP riscv64: kein qemu-riscv64 gefunden"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: der Aufruf einer abstrakten Methode bricht auf allen Zielen laut ab (#2728)"
