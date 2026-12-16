#!/usr/bin/env bash
# tests/data_join_string_3319_test.sh -- #3319.
#
# Join-Ergebnisspalten fuer String-Nutzdaten wurden als COL_INT64 angelegt; der
# Zeiger erschien als Zahl. Gemessen wird der WERT am Programmlauf: Spaltentyp,
# Zeilen- und Spaltenzahl, jede Zelle als Text (NULL, wo keine Zeile passt) und
# bei GetDummies der Spaltenname samt Einsen und Nullen. Dazu IsDuplicated mit
# gleichem Text in zwei Puffern (1) und mit verschiedenem Text (0).
#
# Der Schluesselname wird fuer den Join aus einem eigenen Puffer uebergeben
# (gleicher Inhalt, andere Adresse): ein Zeigervergleich der Namen liesse die
# Schluesselspalte der rechten Seite doppelt stehen (#3310-Klasse).

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/j.lyx" <<'LYX'
import data.core;

fn testCopyStr(s: pchar): pchar {
  var n: int64 := 0;
  while (peek8(s + n) != 0) { n += 1; }
  var p: int64 := mmap(0, n + 1, PROT_RW, MAP_ANON, FD_NONE, 0);
  var i: int64 := 0;
  while (i < n) { poke8(p + i, peek8(s + i)); i += 1; }
  poke8(p + n, 0);
  return p as pchar;
}

fn ShowStr(v: pchar) {
  var vi: int64 := v as int64;
  if (vi == 0) { Print("NULL"); } else { Print(v); }
}

fn ShowType(tag: pchar, df: DataFrame, col: pchar) {
  var s: Series := DataFrameGetSeries(df, col);
  Print(tag); Print(" type "); Print(col); Print("="); PrintInt(s.colType); Print("\n");
}

fn ShowRows(tag: pchar, df: DataFrame) {
  Print(tag); Print(" cols="); PrintInt(df.colCount); Print(" rows="); PrintInt(df.rowCount); Print("\n");
  var r: int64 := 0;
  while (r < df.rowCount) {
    Print(tag); Print(" r="); PrintInt(r);
    Print(" id="); PrintInt(DataFrameGetInt(df, "id", r));
    Print(" city="); ShowStr(DataFrameGetString(df, "city", r));
    Print(" town="); ShowStr(DataFrameGetString(df, "town", r));
    Print("\n");
    r += 1;
  }
}

fn BuildLeft(): DataFrame {
  var df: DataFrame := DataFrameNew();
  DataFrameAddColumn(df, "id", COL_INT64);
  DataFrameAddColumn(df, "city", COL_STRING);
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 0, 1); DataFrameSetString(df, "city", 0, "Berlin");
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 1, 2); DataFrameSetString(df, "city", 1, "Munich");
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 2, 3); DataFrameSetString(df, "city", 2, "Hamburg");
  return df;
}

fn BuildRight(): DataFrame {
  var df: DataFrame := DataFrameNew();
  DataFrameAddColumn(df, "id", COL_INT64);
  DataFrameAddColumn(df, "town", COL_STRING);
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 0, 1); DataFrameSetString(df, "town", 0, testCopyStr("Berlin"));
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 1, 2); DataFrameSetString(df, "town", 1, "Dresden");
  DataFrameAppendRow(df); DataFrameSetInt(df, "id", 2, 4); DataFrameSetString(df, "town", 2, "Koeln");
  return df;
}

fn main(): int64 {
  var left: DataFrame := BuildLeft();
  var right: DataFrame := BuildRight();

  var inner: DataFrame := DataFrameJoinInner(left, "id", right, testCopyStr("id"));
  ShowType("inner", inner, "city");
  ShowType("inner", inner, "town");
  ShowRows("inner", inner);

  var lj: DataFrame := DataFrameJoinLeft(left, "id", right, testCopyStr("id"));
  ShowType("left", lj, "city");
  ShowType("left", lj, "town");
  ShowRows("left", lj);

  var rj: DataFrame := DataFrameJoinRight(left, "id", right, testCopyStr("id"));
  ShowRows("right", rj);

  var oj: DataFrame := DataFrameJoinOuter(left, "id", right, testCopyStr("id"));
  ShowType("outer", oj, "city");
  ShowType("outer", oj, "town");
  ShowRows("outer", oj);

  // Tabellendruck: wirkt ueber colType; eine String-Spalte als INT64 druckte den Zeiger.
  DataFramePrint(inner);
  DataFramePrint(lj);

  // GetDummies auf einer String-Spalte: Spaltenname = Text, Werte 0/1.
  var dd: DataFrame := DataFrameNew();
  DataFrameAddColumn(dd, "city", COL_STRING);
  DataFrameAppendRow(dd); DataFrameSetString(dd, "city", 0, "Berlin");
  DataFrameAppendRow(dd); DataFrameSetString(dd, "city", 1, "Munich");
  DataFrameAppendRow(dd); DataFrameSetString(dd, "city", 2, testCopyStr("Berlin"));
  var dum: DataFrame := DataFrameGetDummies(dd, "city");
  Print("dummies cols="); PrintInt(dum.colCount); Print(" rows="); PrintInt(dum.rowCount); Print("\n");
  var c: int64 := 0;
  while (c < dum.colCount) {
    Print("dummies name="); Print(peek64(dum.columns + c * 16) as pchar); Print("\n");
    c += 1;
  }
  var r: int64 := 0;
  while (r < dum.rowCount) {
    Print("dummies r="); PrintInt(r);
    Print(" city_Berlin="); PrintInt(DataFrameGetInt(dum, "city_Berlin", r));
    Print(" city_Munich="); PrintInt(DataFrameGetInt(dum, "city_Munich", r));
    Print("\n");
    r += 1;
  }

  // IsDuplicated: gleicher Text in zwei Puffern ist ein Duplikat (1), verschiedener nicht (0).
  var dupS: Series := DataFrameGetSeries(dd, "city");
  Print("dup same:");
  r := 0;
  while (r < dupS.length) { Print(" "); PrintInt(SeriesIsDuplicated(dupS, r)); r += 1; }
  Print("\n");

  var dv: DataFrame := DataFrameNew();
  DataFrameAddColumn(dv, "city", COL_STRING);
  DataFrameAppendRow(dv); DataFrameSetString(dv, "city", 0, "Berlin");
  DataFrameAppendRow(dv); DataFrameSetString(dv, "city", 1, "Munich");
  DataFrameAppendRow(dv); DataFrameSetString(dv, "city", 2, "Hamburg");
  var dupT: Series := DataFrameGetSeries(dv, "city");
  Print("dup diff:");
  r := 0;
  while (r < dupT.length) { Print(" "); PrintInt(SeriesIsDuplicated(dupT, r)); r += 1; }
  Print("\n");

  // NULL-Zellen (Left-Join ohne Treffer): GetDummies nennt sie NULL, IsDuplicated
  // gleicht NULL nur mit NULL, nie mit dem leeren Text.
  var dn: DataFrame := DataFrameGetDummies(lj, "town");
  Print("nulldum cols="); PrintInt(dn.colCount); Print(" rows="); PrintInt(dn.rowCount); Print("\n");
  c := 0;
  while (c < dn.colCount) { Print("nulldum name="); Print(peek64(dn.columns + c * 16) as pchar); Print("\n"); c += 1; }
  r := 0;
  while (r < dn.rowCount) {
    Print("nulldum r="); PrintInt(r);
    Print(" town_Berlin="); PrintInt(DataFrameGetInt(dn, "town_Berlin", r));
    Print(" town_Dresden="); PrintInt(DataFrameGetInt(dn, "town_Dresden", r));
    Print(" town_NULL="); PrintInt(DataFrameGetInt(dn, "town_NULL", r));
    Print("\n");
    r += 1;
  }

  var dnl: DataFrame := DataFrameNew();
  DataFrameAddColumn(dnl, "city", COL_STRING);
  DataFrameAppendRow(dnl);
  DataFrameAppendRow(dnl); DataFrameSetString(dnl, "city", 1, "");
  DataFrameAppendRow(dnl);
  var dupN: Series := DataFrameGetSeries(dnl, "city");
  Print("dup null:");
  r := 0;
  while (r < dupN.length) { Print(" "); PrintInt(SeriesIsDuplicated(dupN, r)); r += 1; }
  Print("\n");
  return 0;
}
LYX

cat > "$TMP/exp.txt" <<'EXP'
inner type city=3
inner type town=3
inner cols=3 rows=2
inner r=0 id=1 city=Berlin town=Berlin
inner r=1 id=2 city=Munich town=Dresden
| 1 | Berlin | Berlin | 
| 2 | Munich | Dresden | 
left type city=3
left type town=3
left cols=3 rows=3
left r=0 id=1 city=Berlin town=Berlin
left r=1 id=2 city=Munich town=Dresden
left r=2 id=3 city=Hamburg town=NULL
| 3 | Hamburg | NULL | 
right cols=3 rows=3
right r=0 id=1 city=Berlin town=Berlin
right r=1 id=2 city=Munich town=Dresden
right r=2 id=4 city=NULL town=Koeln
outer type city=3
outer type town=3
outer cols=3 rows=4
outer r=0 id=1 city=Berlin town=Berlin
outer r=1 id=2 city=Munich town=Dresden
outer r=2 id=3 city=Hamburg town=NULL
outer r=3 id=4 city=NULL town=Koeln
dummies cols=2 rows=3
dummies name=city_Berlin
dummies name=city_Munich
dummies r=0 city_Berlin=1 city_Munich=0
dummies r=1 city_Berlin=0 city_Munich=1
dummies r=2 city_Berlin=1 city_Munich=0
dup same: 0 0 1
dup diff: 0 0 0
nulldum cols=3 rows=3
nulldum name=town_Berlin
nulldum name=town_Dresden
nulldum name=town_NULL
nulldum r=0 town_Berlin=1 town_Dresden=0 town_NULL=0
nulldum r=1 town_Berlin=0 town_Dresden=1 town_NULL=0
nulldum r=2 town_Berlin=0 town_Dresden=0 town_NULL=1
dup null: 0 0 1
EXP

( cd "$ROOT" && ulimit -v 8000000; "$LYXC" "$TMP/j.lyx" --std-path=. -o "$TMP/j" ) > "$TMP/build.log" 2>&1
if [ $? -ne 0 ]; then
  echo "FAIL uebersetzt nicht: $(grep -i error "$TMP/build.log" | head -1)"
  echo "--- 0 PASS, 1 FAIL"; exit 1
fi
( cd "$TMP" && ulimit -v 8000000; timeout 60 "$TMP/j" ) > "$TMP/out.txt" 2>&1; rc=$?
if [ "$rc" -ge 128 ]; then echo "FAIL Lauf rc=$rc (Absturz)"; echo "--- 0 PASS, 1 FAIL"; exit 1; fi

FAIL=0; PASS=0
# Jede erwartete Zeile einzeln: Zeile fehlt oder weicht ab -> FAIL mit Ist-Zeile.
while IFS= read -r want; do
  if grep -qxF -- "$want" "$TMP/out.txt"; then PASS=$((PASS+1))
  else
    FAIL=$((FAIL+1))
    echo "FAIL erwartet: $want"
  fi
done < "$TMP/exp.txt"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
