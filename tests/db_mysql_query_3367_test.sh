#!/usr/bin/env bash
# tests/db_mysql_query_3367_test.sh — #3367: MySQLQuery verwarf Zeilen ab der 256.
# still (row_count zaehlte sie trotzdem); die Text-Getter lasen die BINAERzeilen
# aus MySQLStmtExecute als Text. Gemessen wird der WERT gegen den mariadb-Client.
#
# Gemessen gegen einen WEGWERF-MariaDB auf 127.0.0.1 (eigener Datendir, freier
# Port, --skip-grant-tables, nur Loopback). Gegengelesen wird mit dem
# mariadb-Client: die Zeilen, die Fetch liefert, muessen dieselben sein wie
# das SELECT auf dem Server. Fehlt der Server, ist das ROT ("NICHT gemessen"),
# nicht gruen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
ulimit -c 0
TMP="$(mktemp -d /tmp/lyxmy.XXXXXX)"   # kurzer Pfad: Unix-Socket-Pfade sind auf 107 Byte begrenzt
export TMPDIR="$TMP"   # mariadb-install-db legt seinen Socket unter TMPDIR an: ein langes TMPDIR (Laeufer) sprengt die 107 Byte
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
MPID=""
aufraeumen() {
  [ -n "$MPID" ] && kill "$MPID" 2>/dev/null
  rm -rf "$TMP"
}
trap aufraeumen EXIT

MARIADB="$(command -v mariadbd || command -v mysqld)"
MCLIENT="$(command -v mariadb || command -v mysql)"
if [ -z "$MARIADB" ] || [ -z "$MCLIENT" ]; then
  nok "MariaDB-Server/Client fehlt — die Fetch-Faelle wurden NICHT gemessen"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
mariadb-install-db --no-defaults --datadir="$TMP/data" --auth-root-authentication-method=normal \
  --user="$(id -un)" >"$TMP/install.log" 2>&1 || { nok "mariadb-install-db scheitert: $(tail -1 "$TMP/install.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
"$MARIADB" --no-defaults --datadir="$TMP/data" --socket="$TMP/s.sock" --port="$PORT" \
  --bind-address=127.0.0.1 --skip-grant-tables --pid-file="$TMP/pid" --user="$(id -un)" \
  >"$TMP/server.log" 2>&1 &
MPID=$!
for _ in $(seq 1 60); do
  "$MCLIENT" --no-defaults -h127.0.0.1 -P"$PORT" -uroot -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 0.5
done
if ! "$MCLIENT" --no-defaults -h127.0.0.1 -P"$PORT" -uroot -e "SELECT 1" >/dev/null 2>&1; then
  nok "MariaDB startet nicht auf 127.0.0.1:$PORT: $(tail -1 "$TMP/server.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "eigener MariaDB-Server auf 127.0.0.1:$PORT"

sql() { "$MCLIENT" --no-defaults -h127.0.0.1 -P"$PORT" -uroot lyxt -N -B -e "$1" 2>/dev/null; }
"$MCLIENT" --no-defaults -h127.0.0.1 -P"$PORT" -uroot -e "CREATE DATABASE lyxt" >/dev/null 2>&1
sql "CREATE TABLE mix (id BIGINT, nm VARCHAR(40), f DOUBLE, sm SMALLINT UNSIGNED, n INT, d DATE, dt DATETIME, u BIGINT UNSIGNED, t TIME, fl FLOAT);
     INSERT INTO mix VALUES (1,'eins',1.5,65535,-7,'2026-12-16','2026-12-16 10:20:30',18446744073709551615,'-12:30:05',0.5),
                            (2,NULL,-2.25,0,NULL,NULL,NULL,0,'00:00:09',-3),
                            (3,'drei',0.1,1,3,'0001-02-03','2000-01-01 00:00:00',7,'101:02:03',2.25);
     CREATE TABLE big (id BIGINT);
     INSERT INTO big SELECT seq FROM seq_1_to_600;"

cat > "$TMP/f.lyx" <<EOF
import std.io;
import std.db.mysql;

fn zeile(res: MySQLResult, row: int64, tag: pchar): void {
  PrintStr(tag);
  var i: int64 := 0;
  while (i < MySQLNumFields(res)) {
    PrintStr("|");
    if (MySQLIsNull(res, row, i)) { PrintStr("<NULL>"); } else { PrintStr(MySQLGetRowStr(res, row, i)); }
    i += 1;
  }
  PrintLn("");
}

fn main(): int64 {
  var conn: MySQLConn := MySQLConnect("127.0.0.1"c, $PORT, "root"c, ""c, "lyxt"c);
  if (conn.fd < 0) { PrintLn("keine Verbindung"); return 1; }
  var sqlm: pchar := "SELECT id, nm, f, sm, n, d, dt, u, t, fl FROM mix ORDER BY id"c;

  // 1) Textprotokoll (Referenz)
  var q: MySQLResult := MySQLQuery(conn, sqlm);
  var r: int64 := MySQLFetchRow(q);
  while (r != 0) { zeile(q, r, "Q"c); r := MySQLFetchRow(q); }
  MySQLFreeResult(q);

  // 2) Binaerprotokoll ueber dieselben Text-Getter
  var st: MySQLStmt := MySQLStmtPrepare(conn, sqlm);
  var s: MySQLResult := MySQLStmtExecute(conn, st);
  var r2: int64 := MySQLFetchRow(s);
  while (r2 != 0) { zeile(s, r2, "S"c); r2 := MySQLFetchRow(s); }
  MySQLDataSeek(s, 0);
  var r2b: int64 := MySQLFetchRow(s);
  PrintStr("INT="); PrintLn(IntToStr(MySQLGetRowInt(s, r2b, 0)));
  MySQLFreeResult(s);
  MySQLStmtClose(st);

  // 3) 600 Zeilen: MySQLQuery darf nichts fallen lassen
  var b: MySQLResult := MySQLQuery(conn, "SELECT id FROM big ORDER BY id"c);
  PrintStr("QNUM="); PrintLn(IntToStr(MySQLNumRows(b)));
  var n3: int64 := 0;
  var sum3: int64 := 0;
  var r3: int64 := MySQLFetchRow(b);
  while (r3 != 0) { n3 += 1; sum3 += MySQLGetRowInt(b, r3, 0); r3 := MySQLFetchRow(b); }
  PrintStr("QBIG="); PrintStr(IntToStr(n3)); PrintStr(" "); PrintLn(IntToStr(sum3));
  MySQLFreeResult(b);

  // 4) 600 Zeilen im Ergebnis eines Statements
  var st2: MySQLStmt := MySQLStmtPrepare(conn, "SELECT id FROM big ORDER BY id"c);
  var b2: MySQLResult := MySQLStmtExecute(conn, st2);
  PrintStr("SNUM="); PrintLn(IntToStr(MySQLNumRows(b2)));
  var n4: int64 := 0;
  var sum4: int64 := 0;
  var r4: int64 := MySQLFetchRow(b2);
  while (r4 != 0) { n4 += 1; sum4 += MySQLGetRowInt(b2, r4, 0); r4 := MySQLFetchRow(b2); }
  PrintStr("SBIG="); PrintStr(IntToStr(n4)); PrintStr(" "); PrintLn(IntToStr(sum4));
  MySQLFreeResult(b2);
  MySQLStmtClose(st2);
  MySQLClose(conn);
  return 0;
}
EOF
if ! ( ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/f.lyx" -o "$TMP/f" ) >"$TMP/bau.log" 2>&1; then
  nok "uebersetzt nicht: $(grep -m1 -i error "$TMP/bau.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
got="$(cd "$TMP" && ( ulimit -v 4000000; timeout 60 "$TMP/f" ) 2>&1)"; rc=$?
[ "$rc" -ge 128 ] && { nok "Absturz rc=$rc"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }

exp="$(sql "SELECT id, IFNULL(nm,'<NULL>'), IFNULL(f,'<NULL>'), sm, IFNULL(n,'<NULL>'), IFNULL(d,'<NULL>'), IFNULL(dt,'<NULL>'), u, t, fl FROM mix ORDER BY id" | tr '\t' '|')"
qgot="$(printf '%s\n' "$got" | grep '^Q|' | cut -d'|' -f2-)"
sgot="$(printf '%s\n' "$got" | grep '^S|' | cut -d'|' -f2-)"
[ "$qgot" = "$exp" ] && ok "Textprotokoll: MySQLGetRowStr/IsNull liefern die Werte des Servers" \
  || nok "Textprotokoll: erwartet [$(printf '%s' "$exp" | tr '\n' ';')] bekam [$(printf '%s' "$qgot" | tr '\n' ';')]"
[ "$sgot" = "$exp" ] && ok "Binaerzeilen aus MySQLStmtExecute: Text-Getter liefern dieselben Werte (Ganzzahl, UNSIGNED 64, Text, NULL, DOUBLE, FLOAT, DATE, DATETIME, TIME)" \
  || nok "Binaerzeilen: erwartet [$(printf '%s' "$exp" | tr '\n' ';')] bekam [$(printf '%s' "$sgot" | tr '\n' ';')]"
printf '%s\n' "$got" | grep -q '^INT=1$' && ok "MySQLGetRowInt auf Binaerzeile nach DataSeek = 1" || nok "GetRowInt Binaerzeile: $(printf '%s' "$got" | grep '^INT=')"
want="$(sql "SELECT COUNT(*), SUM(id) FROM big" | tr '\t' ' ')"
for k in QBIG SBIG; do
  printf '%s\n' "$got" | grep -q "^$k=$want$" && ok "$k: 600 Zeilen, Summe wie auf dem Server ($want)" \
    || nok "$k: erwartet $want bekam $(printf '%s' "$got" | grep "^$k=")"
done
for k in QNUM SNUM; do
  printf '%s\n' "$got" | grep -q "^$k=600$" && ok "$k: MySQLNumRows = 600" || nok "$k: $(printf '%s' "$got" | grep "^$k=")"
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
