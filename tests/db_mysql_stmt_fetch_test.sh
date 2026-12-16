#!/usr/bin/env bash
# tests/db_mysql_stmt_fetch_test.sh — #3344: MySQLStmtBindResult/MySQLStmtFetch
# (std.db.mysql). Vorher: BindResult gab immer false, Fetch immer 0 ("Ende") —
# jede Prepared-Statement-Abfrage war damit unlesbar, ohne Fehlermeldung.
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
sql "CREATE TABLE ft (id BIGINT, nm VARCHAR(40), f DOUBLE, sm SMALLINT UNSIGNED, n INT);
     INSERT INTO ft VALUES (1,'eins',1.5,65535,-7),(2,NULL,-2.25,0,NULL),(-9,'drei',0,1,3);
     CREATE TABLE big (id BIGINT);
     INSERT INTO big SELECT seq FROM seq_1_to_600;
     CREATE TABLE dt (id INT, d DATE);
     INSERT INTO dt VALUES (1,'2026-12-16'),(2,NULL);"

cat > "$TMP/f.lyx" <<EOF
import std.io;
import std.db.mysql;
fn main(): int64 {
  var conn: MySQLConn := MySQLConnect("127.0.0.1"c, $PORT, "root"c, ""c, "lyxt"c);
  if (conn.fd < 0) { PrintLn("keine Verbindung"); return 1; }

  // 1) Zeilen mit Ganzzahl, Text, Gleitkomma, UNSIGNED, NULL
  var st: MySQLStmt := MySQLStmtPrepare(conn, "SELECT id, nm, f, sm, n FROM ft ORDER BY id"c);
  var bid: int64 := alloc(8);
  var bnm: int64 := alloc(41);
  var bf: int64 := alloc(8);
  var bsm: int64 := alloc(8);
  var bn: int64 := alloc(8);
  PrintStr("NOEXEC="); PrintLn(IntToStr(MySQLStmtFetch(st)));
  PrintStr("B0="); PrintBoolLn(MySQLStmtBindResult(st, 0, MYSQL_TYPE_LONGLONG, bid, 8));
  PrintStr("B1="); PrintBoolLn(MySQLStmtBindResult(st, 1, MYSQL_TYPE_STRING, bnm, 41));
  PrintStr("B2="); PrintBoolLn(MySQLStmtBindResult(st, 2, MYSQL_TYPE_DOUBLE, bf, 8));
  PrintStr("B3="); PrintBoolLn(MySQLStmtBindResult(st, 3, MYSQL_TYPE_LONGLONG, bsm, 8));
  PrintStr("B4="); PrintBoolLn(MySQLStmtBindResult(st, 4, MYSQL_TYPE_LONGLONG, bn, 8));
  PrintStr("BADTYPE="); PrintBoolLn(MySQLStmtBindResult(st, 0, MYSQL_TYPE_TINY, bid, 8));
  var res: MySQLResult := MySQLStmtExecute(conn, st);
  var rows: int64 := 0;
  var rc: int64 := MySQLStmtFetch(st);
  while (rc == 1) {
    rows += 1;
    PrintStr("R|"); PrintStr(IntToStr(peek64(bid)));
    if (MySQLStmtIsNull(st, 1)) { PrintStr("|<NULL>"); } else { PrintStr("|"); PrintStr(bnm as pchar); }
    PrintStr("|"); PrintStr(IntToStr(peek64(bf)));
    PrintStr("|"); PrintStr(IntToStr(peek64(bsm)));
    if (MySQLStmtIsNull(st, 4)) { PrintStr("|<NULL>"); } else { PrintStr("|"); PrintStr(IntToStr(peek64(bn))); }
    PrintLn("");
    rc := MySQLStmtFetch(st);
  }
  PrintStr("END="); PrintLn(IntToStr(rc));
  PrintStr("AFTER="); PrintLn(IntToStr(MySQLStmtFetch(st)));
  PrintStr("ROWS="); PrintLn(IntToStr(rows));
  MySQLFreeResult(res);
  MySQLStmtClose(st);

  // 2) 600 Zeilen: nichts darf still wegfallen (Ergebnisliste kappt bei 256)
  var st2: MySQLStmt := MySQLStmtPrepare(conn, "SELECT id FROM big"c);
  var bb: int64 := alloc(8);
  MySQLStmtBindResult(st2, 0, MYSQL_TYPE_LONGLONG, bb, 8);
  var r2: MySQLResult := MySQLStmtExecute(conn, st2);
  var n2: int64 := 0;
  var sum2: int64 := 0;
  while (MySQLStmtFetch(st2) == 1) { n2 += 1; sum2 += peek64(bb); }
  PrintStr("BIG="); PrintStr(IntToStr(n2)); PrintStr(" "); PrintLn(IntToStr(sum2));
  MySQLFreeResult(r2);
  MySQLStmtClose(st2);

  // 3) Puffer zu klein: Fehler, kein Abschneiden
  var st3: MySQLStmt := MySQLStmtPrepare(conn, "SELECT nm FROM ft WHERE id = 1"c);
  var bs: int64 := alloc(3);
  MySQLStmtBindResult(st3, 0, MYSQL_TYPE_STRING, bs, 3);
  var r3: MySQLResult := MySQLStmtExecute(conn, st3);
  PrintStr("TRUNC="); PrintLn(IntToStr(MySQLStmtFetch(st3)));
  MySQLFreeResult(r3);
  MySQLStmtClose(st3);

  // 4) DATE gebunden: Fehler; ungebunden: Zeilen kommen trotzdem
  var st4: MySQLStmt := MySQLStmtPrepare(conn, "SELECT id, d FROM dt ORDER BY id"c);
  var bi4: int64 := alloc(8);
  MySQLStmtBindResult(st4, 0, MYSQL_TYPE_LONGLONG, bi4, 8);
  var r4: MySQLResult := MySQLStmtExecute(conn, st4);
  var n4: int64 := 0;
  while (MySQLStmtFetch(st4) == 1) { n4 += 1; }
  PrintStr("DATE_UNBOUND="); PrintLn(IntToStr(n4));
  MySQLFreeResult(r4);
  MySQLStmtClose(st4);
  var st5: MySQLStmt := MySQLStmtPrepare(conn, "SELECT d FROM dt WHERE id = 1"c);
  var bd: int64 := alloc(16);
  MySQLStmtBindResult(st5, 0, MYSQL_TYPE_STRING, bd, 16);
  var r5: MySQLResult := MySQLStmtExecute(conn, st5);
  PrintStr("DATE_BOUND="); PrintLn(IntToStr(MySQLStmtFetch(st5)));
  MySQLFreeResult(r5);
  MySQLStmtClose(st5);

  MySQLClose(conn);
  return 0;
}
EOF
if ! ( ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/f.lyx" -o "$TMP/f" ) >"$TMP/bau.log" 2>&1; then
  nok "uebersetzt nicht: $(grep -m1 -i error "$TMP/bau.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
got="$(cd "$TMP" && timeout 60 "$TMP/f" 2>&1)"; rc=$?
[ "$rc" -ge 128 ] && { nok "Absturz rc=$rc"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }

# Erwartung 1: Zeilen wie auf dem Server (ORDER BY id: -9, 1, 2); Gleitkomma als Bitmuster
exp_rows="$(sql "SELECT id, IFNULL(nm,'<NULL>'), sm, IFNULL(n,'<NULL>') FROM ft ORDER BY id" | tr '\t' '|')"
exp_bits="$(python3 -c 'import struct; print("\n".join(str(struct.unpack("<q", struct.pack("<d", v))[0]) for v in (0.0,1.5,-2.25)))')"
ist_rows="$(printf '%s\n' "$got" | grep '^R|' | awk -F'|' '{print $2"|"$3"|"$5"|"$6}')"
ist_bits="$(printf '%s\n' "$got" | grep '^R|' | awk -F'|' '{print $4}')"
if [ "$ist_rows" = "$exp_rows" ]; then
  ok "Fetch liefert die Zeilen des SELECT (Ganzzahl, Text, NULL, UNSIGNED, -7 mit Vorzeichen)"
else
  nok "Fetch liefert die Zeilen des SELECT: erwartet [$(printf '%s' "$exp_rows" | tr '\n' ';')] bekam [$(printf '%s' "$ist_rows" | tr '\n' ';')]"
fi
if [ "$ist_bits" = "$exp_bits" ]; then
  ok "Gleitkomma-Spalte DOUBLE kommt als Bitmuster an (0.0, 1.5, -2.25 in ID-Reihenfolge)"
else
  nok "Gleitkomma-Spalte: erwartet [$(printf '%s' "$exp_bits" | tr '\n' ' ')] bekam [$(printf '%s' "$ist_bits" | tr '\n' ' ')]"
fi
printf '%s\n' "$got" | grep -q '^NOEXEC=-1$' && ok "Fetch ohne Execute meldet Fehler (-1), kein Ende" \
  || nok "Fetch ohne Execute: $(printf '%s' "$got" | grep '^NOEXEC=')"
printf '%s\n' "$got" | grep -q '^END=0$' && printf '%s\n' "$got" | grep -q '^AFTER=0$' && ok "nach der letzten Zeile liefert Fetch 0 (Ende), auch danach" \
  || nok "Ende: $(printf '%s' "$got" | grep -E '^(END|AFTER)=' | tr '\n' ' ')"
printf '%s\n' "$got" | grep -q '^B0=true$' && printf '%s\n' "$got" | grep -q '^B1=true$' && printf '%s\n' "$got" | grep -q '^B2=true$' \
  && printf '%s\n' "$got" | grep -q '^B3=true$' && printf '%s\n' "$got" | grep -q '^B4=true$' \
  && ok "BindResult nimmt die unterstuetzten Zieltypen an" || nok "BindResult lehnt gueltige Zieltypen ab"
printf '%s\n' "$got" | grep -q '^BADTYPE=false$' && ok "BindResult weist Zieltyp TINY laut ab (false)" || nok "BindResult: TINY-Ziel nicht abgewiesen"
big="$(printf '%s\n' "$got" | grep '^BIG=')"
want_big="BIG=600 $(sql "SELECT SUM(id) FROM big")"
[ "$big" = "$want_big" ] && ok "600 Zeilen kommen vollstaendig an (Anzahl und Summe wie auf dem Server)" \
  || nok "600 Zeilen: erwartet $want_big bekam $big"
printf '%s\n' "$got" | grep -q '^TRUNC=-1$' && ok "Puffer zu klein: Fehler (-1), keine abgeschnittene Zeichenkette" \
  || nok "Puffer zu klein: $(printf '%s' "$got" | grep '^TRUNC=')"
printf '%s\n' "$got" | grep -q '^DATE_UNBOUND=2$' && ok "ungebundene DATE-Spalte wird uebersprungen, beide Zeilen kommen" \
  || nok "ungebundene DATE-Spalte: $(printf '%s' "$got" | grep '^DATE_UNBOUND=')"
printf '%s\n' "$got" | grep -q '^DATE_BOUND=-1$' && ok "gebundene DATE-Spalte wird laut abgewiesen (-1)" \
  || nok "gebundene DATE-Spalte: $(printf '%s' "$got" | grep '^DATE_BOUND=')"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
