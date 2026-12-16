#!/usr/bin/env bash
# tests/data_ref_3223_test.sh — #3223.
#
# Seit #1528 ist ein Struct-Parameter ohne `ref` ein WERT. Die Units unter data/
# hatten ihre Struct-Parameter aber weiter als Referenz gemeint: Buffer wuchs
# nur in einer Kopie, DataFrame blieb leer, DataFrameReadCsv stuerzte ab, weil
# der Puffer in der Kopie umzog und der Aufrufer ins Leere zeigte.
#
# Gemessen wird der WERT am Programmlauf: Laenge, Zeilenzahl, Summe, Feldinhalt
# und der Nichtabsturz. Nicht das Vorhandensein eines Aufrufs (#1789).

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# Eine kleine CSV mit bekannten Werten: Summe score = 225, Zeile 2 (cid) = 60.
printf 'name,score,qty\nann,90,3\nbob,75,4\ncid,60,5\n' > "$TMP/k.csv"

# ── Buffer waechst im Aufrufer (data.kernel) ──────────────────────────────
cat > "$TMP/buf.lyx" <<'LYX'
import std.io;
import data.kernel;
fn main(): int64 {
    var b: Buffer := BufferNew(4);
    var i: int64 := 0;
    while (i < 8) {
        BufferPushByte(b, 65 + i);
        i := i + 1;
    }
    PrintLn(IntToStr(b.len));
    return 0;
}
LYX

# ── DataFrame aus data.frame: Zeilen und Summe, Ueberlauf der Spalten ────
cat > "$TMP/frame.lyx" <<'LYX'
import std.io;
import std.string;
import data.kernel;
import data.frame;
import data.ops;
fn main(): int64 {
    var df: DataFrame := DataFrameNew();
    DataFrameAddColumn(df, "score" as int64, 5, dtNew(DT_INT64), 0);
    var r: int64 := 0;
    while (r < 5) { DataFrameAppendRow(df); DataFrameSetInt64(df, 0, r, (r + 1) * 10); r := r + 1; }
    Print("rows="); PrintLn(IntToStr(DataFrameRowCount(df)));
    Print("sum="); PrintLn(IntToStr(DataFrameSumInt64(df, 0)));
    return 0;
}
LYX

# ── DataFrameReadCsv und ReadCSV: Zeilen, Spalten, Feldwert ─────────────
cat > "$TMP/csv.lyx" <<LYX
import std.io;
import std.string;
import data.kernel;
import data.frame;
import data.csv;
fn main(): int64 {
    var df: DataFrame := DataFrameReadCsv("$TMP/k.csv" as int64);
    Print("csv.rows="); PrintLn(IntToStr(DataFrameRowCount(df)));
    Print("csv.cols="); PrintLn(IntToStr(DataFrameColCount(df)));
    Print("csv.cid="); PrintLn(IntToStr(DataFrameGetInt64(df, 1, 2)));
    var r: int64 := 0;
    var sum: int64 := 0;
    while (r < DataFrameRowCount(df)) { sum := sum + DataFrameGetInt64(df, 1, r); r := r + 1; }
    Print("csv.sum="); PrintLn(IntToStr(sum));
    return 0;
}
LYX

# ── ReadCSV aus data.io: Zeilenzahl als Rueckgabewert (data.io zieht data.core
# nach sich; std.io dazu fuehrt dort zu einer Namenskollision, daher kein Print) ──
cat > "$TMP/io.lyx" <<LYX
import data.io;
fn main(): int64 {
    var df: DataFrame := ReadCSV("$TMP/k.csv" as int64);
    return df.rowCount;
}
LYX

# ── data.core: Spalten- und Zeilenzaehler landen im Aufrufer ─────────────
# Ohne std.io (Namenskollision StrToUpper mit std.string); der Wert kommt als
# Rueckgabe: colCount*10 + rowCount, erwartet 11.
cat > "$TMP/core.lyx" <<'LYX'
import data.core;
fn main(): int64 {
    var df: DataFrame := DataFrameNew();
    DataFrameAddColumn(df, "revenue"c, COL_INT64);
    DataFrameAppendRow(df);
    return df.colCount * 10 + df.rowCount;
}
LYX

# ── GroupBy ueber Ganzzahl-Schluessel: vorher SIGSEGV, sobald eine Zeile da ist.
# Die Zeilenliste trug die Zeilenzahl bei rows-8, der mmap-Block begann aber
# genau dort (Seitengrenze). Erwartet: 2 Gruppen (7 und 9) und 3 Zeilen, also 23.
cat > "$TMP/gb.lyx" <<'LYX'
import data.core;
fn main(): int64 {
    var df: DataFrame := DataFrameNew();
    DataFrameAddColumn(df, "k"c, COL_INT64);
    DataFrameAddColumn(df, "v"c, COL_INT64);
    DataFrameAppendRow(df);
    DataFrameSetInt(df, "k"c, 0, 7);
    DataFrameSetInt(df, "v"c, 0, 5);
    DataFrameAppendRow(df);
    DataFrameSetInt(df, "k"c, 1, 9);
    DataFrameSetInt(df, "v"c, 1, 6);
    DataFrameAppendRow(df);
    DataFrameSetInt(df, "k"c, 2, 7);
    DataFrameSetInt(df, "v"c, 2, 8);
    var gb: GroupByResult := DataFrameGroupBy(df, "k"c);
    return gb.groupCount * 10 + df.rowCount;
}
LYX

bau() {   # $1 Name; baut $TMP/$1.lyx nach $TMP/$1
  rm -f "$TMP/$1"
  ( cd "$ROOT" && "$LYXC" "$TMP/$1.lyx" --std-path=. -o "$TMP/$1" ) > "$TMP/b_$1.log" 2>&1
  [ -s "$TMP/$1" ]
}

# lauf $1 Name; schreibt die Ausgabe nach $TMP/o_$1, Absturz (rc >= 128) ist rot
lauf() {
  ( cd "$TMP" && ulimit -v 8000000; timeout 60 "$TMP/$1" ) > "$TMP/o_$1" 2>&1
  local rc=$?
  if [ $rc -ge 128 ]; then no "$1: Absturz rc=$rc"; return 1; fi
  if [ $rc -ne 0 ]; then no "$1: rc=$rc"; return 1; fi
  return 0
}

pruef() {  # $1 Name, $2 Erwartete Zeile, $3 Text
  if grep -qxF "$2" "$TMP/o_$1"; then ok "$3"; else no "$3" "erwartet '$2', Ausgabe: $(tr '\n' ' ' < "$TMP/o_$1")"; fi
}

if bau buf && lauf buf; then pruef buf "8" "Buffer waechst im Aufrufer: len 8 nach 8 Bytes (vorher 0)"; else no "buf" "uebersetzt oder laeuft nicht: $(grep -i error "$TMP/b_buf.log" | head -1)"; fi

if bau frame && lauf frame; then
  pruef frame "rows=5" "DataFrame: 5 Zeilen nach 5 AppendRow (vorher 0)"
  pruef frame "sum=150" "DataFrame: Summe der Spalte 150 = 10+20+30+40+50 (vorher 0)"
else no "frame" "uebersetzt oder laeuft nicht: $(grep -i error "$TMP/b_frame.log" | head -1)"; fi

if bau io; then
  ( cd "$TMP" && ulimit -v 8000000; timeout 60 "$TMP/io" ); rc=$?
  if [ "$rc" -eq 3 ]; then ok "ReadCSV aus data.io: 3 Zeilen (vorher 0 rows x 0 columns)"; else no "ReadCSV aus data.io: 3 Zeilen" "rc=$rc (vorher 0)"; fi
else no "io" "uebersetzt nicht: $(grep -i error "$TMP/b_io.log" | head -1)"; fi

if bau csv && lauf csv; then
  pruef csv "csv.rows=3" "DataFrameReadCsv: 3 Datenzeilen (vorher SIGSEGV)"
  pruef csv "csv.cols=3" "DataFrameReadCsv: 3 Spalten"
  pruef csv "csv.cid=60" "DataFrameReadCsv: Feld (Zeile cid, score) ist 60 -- der Wert, nicht nur die Form"
  pruef csv "csv.sum=225" "DataFrameReadCsv: Summe score = 90+75+60 = 225"
else no "csv" "uebersetzt oder laeuft nicht: $(grep -i error "$TMP/b_csv.log" | head -1)"; fi

if bau core; then
  ( cd "$TMP" && ulimit -v 8000000; timeout 60 "$TMP/core" ); rc=$?
  if [ "$rc" -eq 11 ]; then ok "data.core: colCount 1 und rowCount 1 beim Aufrufer (vorher 0)"; else no "data.core: colCount 1, rowCount 1" "rc=$rc (vorher 0)"; fi
else no "core" "uebersetzt nicht: $(grep -i error "$TMP/b_core.log" | head -1)"; fi

if bau gb; then
  ( cd "$TMP" && ulimit -v 8000000; timeout 60 "$TMP/gb" ); rc=$?
  if [ "$rc" -ge 128 ]; then no "GroupBy Ganzzahl-Schluessel: Absturz rc=$rc (vorher SIGSEGV)"
  elif [ "$rc" -eq 23 ]; then ok "GroupBy Ganzzahl-Schluessel: 2 Gruppen bei 3 Zeilen, kein Absturz"
  else no "GroupBy Ganzzahl-Schluessel: 2 Gruppen, 3 Zeilen" "rc=$rc, erwartet 23"; fi
else no "gb" "uebersetzt nicht: $(grep -i error "$TMP/b_gb.log" | head -1)"; fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
