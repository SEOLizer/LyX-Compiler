#!/usr/bin/env bash
# tests/de_passport_td3_3452_test.sh -- #3452: DEPassportValidate pruefte die
# Pruefziffern an Positionen, die nicht zum TD3-Format passen, und wies das
# ICAO-9303-Muster mit DE_IDCARD_ERR_CHECK (3) ab.
#
# Sollwerte: Muster muss 0 liefern. Je eine verfaelschte Pruefziffer
# (Nummer 9, Geburt 19, Ablauf 27, Gesamt 43) muss 3 liefern. Gegenprobe: eine
# Stelle AUSSERHALB aller Pruefziffernfelder (Staatsangehoerigkeit 10..12)
# darf die Pruefung nicht ausloesen.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/p.lyx" <<'EOF'
import std.io;
import std.validate.de_personal;
import std.alloc;
// Verfaelscht Zeichen pos in Kopie von src und prueft die Zeile.
fn mit(l1: int64, src: int64, pos: int64, zeichen: int64): int64 {
  var k: int64 := alloc(48);
  var i: int64 := 0;
  while (i < 44) { poke8(k + i, peek8(src + i)); i += 1; }
  poke8(k + pos, zeichen);
  var r: int64 := DEPassportValidate(l1, k, 0);
  free(k, 48);
  return r;
}
pub fn main(argc: int64, argv: pchar): int64 {
  var l1: int64 := alloc(48);
  var l2: int64 := alloc(48);
  var s1: pchar := "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<"c;
  var s2: pchar := "L898902C36UTO7408122F1204159ZE184226B<<<<<10"c;
  var i: int64 := 0;
  while (i < 44) { poke8(l1 + i, peek8(s1 + i)); poke8(l2 + i, peek8(s2 + i)); i += 1; }
  PrintStr("muster="c); PrintInt(DEPassportValidate(l1, l2, 0));
  PrintStr(" nummer="c); PrintInt(mit(l1, l2, 9, 55));    // Pruefziffer 9 -> '7'
  PrintStr(" geburt="c); PrintInt(mit(l1, l2, 19, 55));   // Pruefziffer 19 -> '7'
  PrintStr(" ablauf="c); PrintInt(mit(l1, l2, 27, 48));   // Pruefziffer 27 -> '0'
  PrintStr(" gesamt="c); PrintInt(mit(l1, l2, 43, 49));   // Gesamtpruefziffer 43 -> '1'
  PrintStr(" staat="c); PrintInt(mit(l1, l2, 11, 88));    // Staatsangehoerigkeit: nicht geprueft
  PrintStr("\n"c);
  return 0;
}
EOF

if ! "$LYXC" --std-path=. "$TMP/p.lyx" -o "$TMP/p" > "$TMP/p.log" 2>&1; then
  nok "uebersetzt nicht -- $(grep -m1 -i error "$TMP/p.log")"
else
  OUT="$(timeout 10 "$TMP/p")"
  ZEILE="$(echo "$OUT" | head -1)"
  if [ "$ZEILE" = "muster=0 nummer=3 geburt=3 ablauf=3 gesamt=3 staat=0" ]; then
    ok "#3452: ICAO-Muster ergibt 0, jede verfaelschte Pruefziffer ergibt 3, Staatsangehoerigkeit bleibt 0"
  else
    nok "#3452: erwartet 'muster=0 nummer=3 geburt=3 ablauf=3 gesamt=3 staat=0', war '$ZEILE'"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
