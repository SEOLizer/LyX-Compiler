#!/usr/bin/env bash
# tests/at_slot_bedeutung_2939_test.sh — #2939: `@x` bedeutet zwei Dinge.
#
# Bei einem SKALAREN Local ist der Slot der Speicherort des Wertes, `@x` also
# die Adresse des Wertes. Bei einem Local vom STRUCT-/Klassentyp haelt der
# Slot einen ZEIGER -- `@r` ist die Adresse des Zeigers, der Wert liegt bei
# `peek64(@r)`. Dieselbe Schreibweise, zwei Bedeutungen, und nichts an der
# Syntax weist darauf hin.
#
# Das ist mehr als eine Feinheit: der README bewirbt `packed struct` als
# Hardware-Register-Abbildung, und dort ist `var basis: int64 := @mmio` die
# naheliegende Schreibweise -- sie trifft den Zeiger, nicht das Register. Im
# Audit zu #2939 hat genau dieser Griff zuerst zur Fehldiagnose "packed ist
# kaputt" gefuehrt; der Layouttest las Muell, obwohl das Layout stimmt.
#
# Dieser Test haelt BEIDE Bedeutungen fest, einschliesslich der Stelle, die
# ausdruecklich NICHT das Feld liefert. Ohne diese dritte Pruefung waere der
# Test auch von einer Semantikaenderung erfuellt, die niemand beschlossen hat
# (die Frage ist in #2939 offen) -- wird `@` auf Struct-Locals je umgestellt,
# muss dieser Test rot werden und die Entscheidung mit sich tragen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

cat > "$TMP/at.lyx" <<'LYX'
type Reg = packed struct { status: int8; ctrl: int16; };

fn main(): int64 {
  var r: Reg;
  r.status := 65;      // 'A'
  r.ctrl   := 66;
  var slot:  int64 := @r;
  var inner: int64 := peek64(slot);

  // Der Skalar: der Slot IST der Wert.
  var skalar: int64 := 67;   // 'C'
  PrintStr("skalar="c);  PrintLn(peek8(@skalar));

  // Das Struct: der Slot haelt den Zeiger, der Wert liegt eine Ebene tiefer.
  PrintStr("inner="c);   PrintLn(peek8(inner));

  // Und der Griff, der daneben geht: ein Byte des ZEIGERS.
  // Geprueft wird nur, dass es NICHT das Feld ist -- der Zeigerwert selbst
  // ist eine Adresse und von Lauf zu Lauf verschieden.
  if (peek8(slot) == 65) { PrintStr("slot=FELD\n"c); }
  else                   { PrintStr("slot=ZEIGER\n"c); }

  // Die Feldzugriffe selbst sind davon unberuehrt.
  PrintStr("feld="c);    PrintLn(r.status);
  PrintStr("feld2="c);   PrintLn(r.ctrl);
  return 0;
}
LYX
rm -f "$TMP/at.bin"
"$LYXC" "$TMP/at.lyx" -o "$TMP/at.bin" --std-path=. >/dev/null 2>&1
if [ ! -x "$TMP/at.bin" ]; then
  no "#2939 Messprogramm uebersetzt" "kein Erzeugnis"
  echo "---"; echo "PASS=$PASS FAIL=$FAIL"; exit 1
fi
AUS="$("$TMP/at.bin" 2>&1)"

pruef() {  # name, erwartete Zeile
  case "$AUS" in
    *"$2"*) ok "$1" ;;
    *) no "$1" "erwartet '$2', Ausgabe war: $(printf '%s' "$AUS" | tr '\n' ' ')" ;;
  esac
}
pruef "#2939 Skalar: @x ist die Adresse des WERTES (67)" "skalar=67"
pruef "#2939 Struct: peek64(@r) ist der Speicherort, erstes Feld 65" "inner=65"
pruef "#2939 Struct: @r ist NICHT das Feld, sondern der Zeiger" "slot=ZEIGER"
pruef "#2939 Feldzugriff unberuehrt: status" "feld=65"
pruef "#2939 Feldzugriff unberuehrt: ctrl" "feld2=66"

# Die Doku muss die Doppelbedeutung nennen -- sie war der eigentliche Befund.
if grep -q 'haelt der Slot einen ZEIGER' ebnf.md; then
  ok "#2939 ebnf.md nennt die Doppelbedeutung"
else
  no "#2939 ebnf.md nennt die Doppelbedeutung" "der Absatz zu '@' Ident sagt nichts dazu"
fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
