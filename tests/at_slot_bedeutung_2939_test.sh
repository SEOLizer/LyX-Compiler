#!/usr/bin/env bash
# tests/at_slot_bedeutung_2939_test.sh — #2939 / #3358: was `@x` liefert.
#
# Skalares Local: der Slot ist der Speicherort des Wertes, `@x` die Adresse des
# Wertes. WERT-STRUCT (Local, Parameter, Modulvariable, verschachtelt): `@r` ist
# die Adresse des BLOCKS, also des ersten Feldes -- auf x86-64, arm64 und
# riscv64 gleich (Entscheidung des Nutzers zu #3358; bis 1.3.5H lieferte x86-64
# die Adresse des Zeigerslots, und der IR-Weg ebenfalls -- `memcpy(@q, @p, n)`
# ging dort nur, weil die Slots zufaellig aneinander grenzten).
#
# Gemessen wird die WIRKUNG: der Wert hinter `@r`, das Schreiben ueber `@r` ins
# Feld, die Kopie ueber memcpy (Repro aus #3358, wortlich), und dass eine Klasse
# von der Aenderung unberuehrt bleibt (`@c` ist weiter die Slotadresse).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

cat > "$TMP/at.lyx" <<'LYX'
import std.alloc;
type Reg = packed struct { status: int8; ctrl: int16; };
type Punkt = struct { x: int64; y: int64; };
type Aussen = struct { a: int64; p: Punkt; };
type Kl = class { f: int64; };
var gp: Punkt;

fn lies(q: Punkt): int64 { return peek64(@q) * 1000 + peek64(@q + 8); }
fn schreib(q: Punkt) { poke64(@q, 55); PrintStr("param="c); PrintLn(q.x); }

fn main(): int64 {
  var r: Reg;
  r.status := 65;
  r.ctrl   := 66;
  var skalar: int64 := 67;
  PrintStr("skalar="c);  PrintLn(peek8(@skalar));
  PrintStr("block="c);   PrintLn(peek8(@r));
  PrintStr("feld2="c);   PrintLn(r.ctrl);

  var p: Punkt;
  p.x := 3; p.y := 2;
  PrintStr("lies="c);    PrintLn(lies(p));
  schreib(p);
  poke64(@p, 77);
  PrintStr("poke="c);    PrintLn(p.x);

  gp.x := 9; gp.y := 8;
  PrintStr("glob="c);    PrintLn(peek64(@gp));
  poke64(@gp, 11);
  PrintStr("globpoke="c); PrintLn(gp.x);

  var o: Aussen;
  o.a := 5; o.p.x := 6; o.p.y := 7;
  PrintStr("nest="c);    PrintLn(peek64(@o) * 100 + peek64(@o + 8));

  // Repro aus #3358, wortlich
  var buf: int64 := alloc(4 * sizeof(Punkt));
  var pp: Punkt;
  pp.x := 3; pp.y := 2;
  memcpy(buf + 1 * sizeof(Punkt), @pp, sizeof(Punkt));
  var q: Punkt;
  memcpy(@q, buf + 1 * sizeof(Punkt), sizeof(Punkt));
  PrintStr("memcpy="c); PrintLn(q.x * 10 + q.y);

  // Klasse: weiter die Adresse des Slots, der die Referenz haelt.
  var c: Kl := new Kl();
  c.f := 41;
  if (peek64(@c) == (c as int64)) { PrintStr("klasse=SLOT\n"c); }
  else                            { PrintStr("klasse=ANDERS\n"c); }
  return 0;
}
LYX

SOLL="skalar=67 block=65 feld2=66 lies=3002 param=55 poke=77 glob=9 globpoke=11 nest=506 memcpy=32"
for t in linux arm64 riscv; do
  rm -f "$TMP/at.bin"
  "$LYXC" "$TMP/at.lyx" -o "$TMP/at.bin" --std-path=. --target=$t >"$TMP/bl.log" 2>&1
  if [ ! -x "$TMP/at.bin" ]; then no "#3358 [$t] uebersetzt" "$(grep -m1 -i error "$TMP/bl.log")"; continue; fi
  case $t in
    linux) AUS="$(timeout 30 "$TMP/at.bin" 2>&1)" ;;
    arm64) AUS="$(timeout 30 "$QEMU_ARM64" "$TMP/at.bin" 2>&1)" ;;
    riscv) AUS="$(timeout 30 "$QEMU_RISCV64" "$TMP/at.bin" 2>&1)" ;;
  esac
  for s in $SOLL; do
    case "$AUS" in *"$s"*) ok "#3358 [$t] $s" ;; *) no "#3358 [$t] $s" "Ausgabe: $(printf '%s' "$AUS" | tr '\n' ' ')" ;; esac
  done
  # Die Klasse ist KEIN Wert-Struct: @c liefert den Slot, nicht die Referenz.
  case "$AUS" in *"klasse=SLOT"*) ok "#3358 [$t] Klasse: @c bleibt die Slotadresse" ;;
                 *) no "#3358 [$t] Klasse: @c bleibt die Slotadresse" "Ausgabe: $(printf '%s' "$AUS" | tr '\n' ' ')" ;; esac
done

# Die Doku muss die Entscheidung nennen.
if grep -q 'ist `@r` die' docs/ebnf.md && grep -q 'Adresse des BLOCKS' docs/ebnf.md; then ok "#3358 docs/ebnf.md nennt den Block"
else no "#3358 docs/ebnf.md nennt den Block" "Absatz zu '@' Ident fehlt"; fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
