#!/usr/bin/env bash
# tests/db_mysql_real_3381_test.sh — #3381: FLOAT/DOUBLE aus Binaerzeilen (MySQLStmtExecute) als
# Text waren auf 6 bzw. 15 NACHKOMMAstellen gerundet (0.1e0+0.2e0 -> "0.3", 1e-30 -> "0", 123456789.12345679
# verstuemmelt). Jetzt wie der Server: DOUBLE kuerzeste Rundreise, FLOAT 6 geltende Stellen,
# Exponentform ab Zehnerexponent < -15 / > 14. Gemessen wird der WERT gegen das Textprotokoll
# desselben Servers (MySQLQuery) UND gegen den mariadb-Client; beide Richtungen.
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
sql "CREATE TABLE r (id INT, d DOUBLE, f FLOAT);
     INSERT INTO r VALUES
      (1, 0.1e0+0.2e0, 1.1), (2, 1e-5, 1e-5), (3, 1e15, 1e10), (4, 1e16, 16777216), (5, 123456789.123456789e0, 123456789),
      (6, 1e0/3e0, 1e0/3e0), (7, 1e-300, 1e-30), (8, -2.5, -2.5), (9, 0, 0), (10, 100, 100), (11, 1e21, 3e38),
      (12, 1.5e14, 1.5e14), (13, 1.5e15, 1.5e15), (14, 1e-15, 1e-15), (15, 1.2e-16, 1.2e-16), (16, 5e-324, 1e-45),
      (17, 1.7976931348623157e308, 3.4e38), (18, 123456.7e0, 123456.7), (19, 0.123456789012345678e0, 0.123456789),
      (20, 9.99999e14, 999999.5), (21, 4.35e0, 4.35), (22, 2e0/3e0, 2e0/3e0), (23, -1.5e-9, -1.5e-9), (24, 12345678901234567890e0, 12345678),
      (25, 9007199254740993e0, 16777217), (26, 0.5e0, 0.000123456789), (27, 99999.95e0, 99999.95), (28, 1e23, 1e-5);"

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
  var sqlm: pchar := "SELECT id, d, f FROM r ORDER BY id"c;
  var q: MySQLResult := MySQLQuery(conn, sqlm);
  var r: int64 := MySQLFetchRow(q);
  while (r != 0) { zeile(q, r, "Q"c); r := MySQLFetchRow(q); }
  MySQLFreeResult(q);
  var st: MySQLStmt := MySQLStmtPrepare(conn, sqlm);
  var s: MySQLResult := MySQLStmtExecute(conn, st);
  var r2: int64 := MySQLFetchRow(s);
  while (r2 != 0) { zeile(s, r2, "S"c); r2 := MySQLFetchRow(s); }
  MySQLFreeResult(s);
  MySQLStmtClose(st);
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
exp="$(sql "SELECT id, d, f FROM r ORDER BY id" | tr '\t' '|')"
qgot="$(printf '%s\n' "$got" | grep '^Q|' | cut -d'|' -f2-)"
sgot="$(printf '%s\n' "$got" | grep '^S|' | cut -d'|' -f2-)"
[ "$qgot" = "$exp" ] && ok "Textprotokoll (Referenz) stimmt mit dem mariadb-Client ueberein" || nok "Referenz weicht ab: [$qgot]"
n=$(printf '%s\n' "$exp" | wc -l)
[ "$n" -eq 28 ] || nok "erwartet 28 Zeilen, Server lieferte $n"
if [ "$sgot" = "$exp" ]; then ok "Binaerzeilen: alle 28 DOUBLE/FLOAT-Werte wie der Server (kuerzeste Rundreise / 6 Stellen / Exponentform)"
else
  nok "Binaerzeilen weichen ab"
  diff <(printf '%s\n' "$exp") <(printf '%s\n' "$sgot") | head -20
fi
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
