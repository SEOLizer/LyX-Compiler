#!/usr/bin/env bash
# tests/db_grenzen_2975_2978_test.sh — #2975, #2976, #2977, #2978.
#
# Vier Befunde aus dem Audit der Doku-Seite "guides:datenbanken", gemessen
# gegen echte Server (Redis, MariaDB, PostgreSQL):
#
#   #2975 std.db.redis: `RedisReply.str_val` zeigte auf den GANZEN
#         Empfangspuffer samt RESP-Typzeichen, Laengenzeile und CRLF
#         ("$6\r\nWert42\r\n", str_len=12). Ein fehlender Schluessel kam als
#         REDIS_REPLY_BULK mit dem Inhalt "$-1" zurueck, nicht als NIL --
#         "kein Wert" und "kein Server" waren nicht unterscheidbar. Und
#         gelesen wurde mit EINEM read: eine Antwort ueber die Puffergroesse
#         kam still gekuerzt zurueck, der Rest blieb im Socket liegen.
#   #2976 std.db.redis: Anfragen wurden in alloc(256)/alloc(512) gebaut und
#         Schluessel und Wert ungeprueft hineinkopiert -- fremder Heap
#         ueberschrieben, die Anfrage verstuemmelt, die Verbindung danach um
#         eine Antwort versetzt.
#   #2977 std.db.mysql: MySQLStmtClose sendete ab `closeBuf + 1` mit Laenge 4
#         -- das Kommandobyte fiel vorn heraus, der Server las ein stmt_id-Byte
#         als Kommando, und die Verbindung war danach unbrauchbar
#         ("#42000 Incorrect database name ''"). Dieselbe Ursache wie #1332,
#         an der dritten Stelle nicht nachgezogen.
#   #2978 std.db.mysql/postgres: ein Hostname ergab die Adresse 0.0.0.0, und
#         `connect` wartete darauf UNBEGRENZT -- kein Rueckgabewert, keine
#         Meldung, kein Abbruch.
#
# BEIDE SEITEN werden gemessen. Ein Test, der nur `kind == REDIS_REPLY_BULK`
# prueft, war vor dem Fix schon gruen -- und zwar auch fuer den fehlenden
# Schluessel. Darum wird der WERT geprueft, nicht die Art; bei #2978 das
# ZURUECKKOMMEN unter Zeitgrenze, nicht die Meldung; bei #2977 die WIRKUNG
# auf die Verbindung, nicht der Rueckgabewert (die Funktion gibt void).
#
# Ohne den jeweiligen Server wird dieser Teil uebersprungen: eine Attrappe
# haette genau die Protokollfehler nicht gesehen, um die es hier geht.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d /tmp/lyxdb.XXXXXX)"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

PGBIN=""
for d in /usr/lib/postgresql/*/bin; do [ -x "$d/initdb" ] && PGBIN="$d"; done
[ -z "$PGBIN" ] && command -v initdb >/dev/null 2>&1 && PGBIN="$(dirname "$(command -v initdb)")"
aufraeumen() {
  [ -n "$PGBIN" ] && [ -d "$TMP/data" ] && "$PGBIN/pg_ctl" -D "$TMP/data" -m immediate stop >/dev/null 2>&1
  rm -rf "$TMP"
}
trap aufraeumen EXIT

uebersetze() {   # $1 = Quelle, $2 = Ziel
  ( cd "$ROOT" && "$LYXC" "$1" --std-path=. -o "$2" ) >"$TMP/build.log" 2>&1
  if [ ! -x "$2" ]; then echo "--- Uebersetzung fehlgeschlagen:"; tail -5 "$TMP/build.log"; return 1; fi
  return 0
}

# ============================================================================
# #2975 + #2976: std.db.redis
# ============================================================================
RHOST="${LYX_REDIS_HOST:-127.0.0.1}"
RPORT="${LYX_REDIS_PORT:-6379}"
if timeout 2 bash -c "echo > /dev/tcp/$RHOST/$RPORT" 2>/dev/null; then
  cat > "$TMP/r.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.db.redis;

fn main(): int64 {
    var conn: RedisConn := RedisConnect("127.0.0.1"c, 6379);
    if (conn.fd < 0) { PrintLn("KEINE-VERBINDUNG"); return 1; }

    // #2975 (1): fehlender Schluessel ist NIL, nicht BULK mit "$-1"
    RedisDel(conn, "t2975:fehlt"c);
    var m: RedisReply := RedisGet(conn, "t2975:fehlt"c);
    Print("fehlt-kind="); PrintLn(IntToStr(m.kind));
    Print("fehlt-len="); PrintLn(IntToStr(m.str_len));

    // #2975 (2): str_val sind die NUTZDATEN
    RedisSet(conn, "t2975:k"c, "Wert42"c);
    var g: RedisReply := RedisGet(conn, "t2975:k"c);
    Print("wert-kind="); PrintLn(IntToStr(g.kind));
    Print("wert-len="); PrintLn(IntToStr(g.str_len));
    Print("wert="); PrintLn(g.str_val);
    Print("wert-erstesbyte="); PrintLn(IntToStr(peek8(g.str_val as int64)));

    // #2975 (3) + #2976: 69000 Byte -- groesser als der alte 64-KB-Puffer
    // und 134-mal so gross wie der alte 512-Byte-Anfragepuffer.
    var big: int64 := alloc(70000);
    var i: int64 := 0;
    while (i < 69000) { poke8(big + i, 65 + (i % 26)); i := i + 1; }
    poke8(big + 69000, 0);
    RedisSet(conn, "t2975:gross"c, big as pchar);
    var gr: RedisReply := RedisGet(conn, "t2975:gross"c);
    Print("gross-kind="); PrintLn(IntToStr(gr.kind));
    Print("gross-len="); PrintLn(IntToStr(gr.str_len));
    // Inhalt stichprobenartig: erstes, letztes Byte und die Mitte
    Print("gross-b0="); PrintLn(IntToStr(peek8(gr.str_val as int64)));
    Print("gross-b34500="); PrintLn(IntToStr(peek8(gr.str_val as int64 + 34500)));
    Print("gross-b68999="); PrintLn(IntToStr(peek8(gr.str_val as int64 + 68999)));

    // #2976: nach dem uebergrossen Wert muss die Verbindung noch stimmen.
    // Vor dem Fix gehoerte ab hier jede Antwort zum vorherigen Befehl.
    RedisDel(conn, "t2976:q"c);
    RedisRPush(conn, "t2976:q"c, "a"c);
    RedisRPush(conn, "t2976:q"c, "b"c);
    var lr: RedisReply := RedisLRange(conn, "t2976:q"c, 0, 9);
    Print("lrange-kind="); PrintLn(IntToStr(lr.kind));
    Print("lrange-anzahl="); PrintLn(IntToStr(lr.elem_count));
    var pp: int64 := alloc(8);
    var l0: int64 := RedisArrayGet(lr, 0, pp);
    Print("lrange-0="); PrintLn(peek64(pp) as pchar);
    var l1: int64 := RedisArrayGet(lr, 1, pp);
    Print("lrange-1="); PrintLn(peek64(pp) as pchar);
    Print("llen="); PrintLn(IntToStr(RedisLLen(conn, "t2976:q"c)));
    // Gegenseite: der vorhandene Schluessel 1, der fehlende 0. Ein Test, der
    // nur den vorhandenen prueft, waere auch von "gib immer 1" erfuellt.
    Print("exists-k="); PrintLn(IntToStr(RedisExists(conn, "t2975:k"c)));
    Print("exists-fehlt="); PrintLn(IntToStr(RedisExists(conn, "t2975:fehlt"c)));

    RedisDel(conn, "t2975:gross"c);
    RedisDel(conn, "t2975:k"c);
    RedisDel(conn, "t2976:q"c);
    RedisClose(conn);
    return 0;
}
EOF
  if uebersetze "$TMP/r.lyx" "$TMP/r"; then
    ( ulimit -v 4000000; timeout 60 "$TMP/r" ) > "$TMP/r.out" 2>&1
    RRC=$?
    hole() { awk -F= -v k="$1" '$1==k {print $2}' "$TMP/r.out" | tr -d '\r'; }
    if [ $RRC -ne 0 ]; then
      nok "#2975/#2976 Redis-Programm endet mit rc=$RRC: $(tail -2 "$TMP/r.out" | tr '\n' ' ')"
    else
      [ "$(hole fehlt-kind)" = "0" ] && ok "#2975 fehlender Schluessel ist REDIS_REPLY_NIL (0)" \
        || nok "#2975 fehlender Schluessel: kind=$(hole fehlt-kind), erwartet 0 (NIL); 4 waere der alte BULK mit Inhalt \$-1"
      [ "$(hole fehlt-len)" = "0" ] && ok "#2975 fehlender Schluessel hat str_len 0" \
        || nok "#2975 fehlender Schluessel: str_len=$(hole fehlt-len), erwartet 0 (alt: 5 fuer \"\$-1\\r\\n\")"
      [ "$(hole wert-kind)" = "4" ] && ok "#2975 vorhandener Schluessel ist REDIS_REPLY_BULK (4)" \
        || nok "#2975 vorhandener Schluessel: kind=$(hole wert-kind), erwartet 4"
      [ "$(hole wert)" = "Wert42" ] && ok "#2975 str_val ist der WERT (\"Wert42\")" \
        || nok "#2975 str_val=\"$(hole wert)\", erwartet \"Wert42\" (alt: \"\$6\\r\\nWert42\\r\\n\")"
      [ "$(hole wert-len)" = "6" ] && ok "#2975 str_len ist die Bulk-Laenge (6)" \
        || nok "#2975 str_len=$(hole wert-len), erwartet 6 (alt: 12 -- Rahmen mitgezaehlt)"
      [ "$(hole wert-erstesbyte)" = "87" ] && ok "#2975 erstes Nutzbyte ist 'W' (87), nicht '\$' (36)" \
        || nok "#2975 erstes Byte=$(hole wert-erstesbyte), erwartet 87 ('W'); 36 ist das RESP-'\$'"
      [ "$(hole gross-kind)" = "4" ] && ok "#2975 69000-Byte-Wert kommt als BULK" \
        || nok "#2975 69000-Byte-Wert: kind=$(hole gross-kind), erwartet 4"
      [ "$(hole gross-len)" = "69000" ] && ok "#2975 69000-Byte-Wert kommt VOLLSTAENDIG (str_len 69000)" \
        || nok "#2975 69000-Byte-Wert: str_len=$(hole gross-len), erwartet 69000 (alt: 65535, still gekuerzt)"
      [ "$(hole gross-b0)" = "65" ] && ok "#2975 erstes Byte des grossen Werts stimmt" \
        || nok "#2975 grosser Wert b0=$(hole gross-b0), erwartet 65"
      [ "$(hole gross-b34500)" = "$(( 65 + 34500 % 26 ))" ] && ok "#2975 Byte 34500 des grossen Werts stimmt" \
        || nok "#2975 grosser Wert b34500=$(hole gross-b34500), erwartet $(( 65 + 34500 % 26 ))"
      [ "$(hole gross-b68999)" = "$(( 65 + 68999 % 26 ))" ] && ok "#2975 letztes Byte des grossen Werts stimmt" \
        || nok "#2975 grosser Wert b68999=$(hole gross-b68999), erwartet $(( 65 + 68999 % 26 ))"
      [ "$(hole lrange-kind)" = "5" ] && ok "#2976 LRange nach dem grossen Wert ist ARRAY (5)" \
        || nok "#2976 LRange: kind=$(hole lrange-kind), erwartet 5 (ARRAY); 3 war die versetzte INTEGER-Antwort des vorigen RPUSH"
      [ "$(hole lrange-anzahl)" = "2" ] && ok "#2976 LRange meldet 2 Elemente" \
        || nok "#2976 LRange: elem_count=$(hole lrange-anzahl), erwartet 2"
      [ "$(hole lrange-0)" = "a" ] && ok "#2975 RedisArrayGet(0) ist \"a\"" \
        || nok "#2975 RedisArrayGet(0)=\"$(hole lrange-0)\", erwartet \"a\""
      [ "$(hole lrange-1)" = "b" ] && ok "#2975 RedisArrayGet(1) ist \"b\"" \
        || nok "#2975 RedisArrayGet(1)=\"$(hole lrange-1)\", erwartet \"b\""
      [ "$(hole llen)" = "2" ] && ok "#2976 LLen ist 2" \
        || nok "#2976 LLen=$(hole llen), erwartet 2 (alt: -1, weil die Antwort zum vorigen Befehl gehoerte)"
      [ "$(hole exists-k)" = "1" ] && ok "#2976 Exists(vorhanden) ist 1" \
        || nok "#2976 Exists(vorhanden)=$(hole exists-k), erwartet 1 (alt: 2 -- Antwort des vorigen Befehls)"
      [ "$(hole exists-fehlt)" = "0" ] && ok "#2976 Exists(fehlend) ist 0 -- die Gegenseite" \
        || nok "#2976 Exists(fehlend)=$(hole exists-fehlt), erwartet 0 (alt: 1)"
    fi
  else
    nok "#2975/#2976 Redis-Testprogramm uebersetzt nicht"
  fi
else
  echo "SKIP #2975/#2976: kein Redis auf $RHOST:$RPORT -- gegen eine Attrappe sagt der Test nichts"
fi

# ============================================================================
# #2977 + #2978 (MySQL-Teil): std.db.mysql
# ============================================================================
MHOST="${LYX_MYSQL_HOST:-127.0.0.1}"
MPORT="${LYX_MYSQL_PORT:-3306}"
MUSER="${LYX_MYSQL_USER:-lyx}"
MPASS="${LYX_MYSQL_PASS:-test12345}"
MDB="${LYX_MYSQL_DB:-lyx}"
MTAB="lyx_t2977"
if command -v mysql >/dev/null 2>&1 \
   && mysql -h "$MHOST" -P "$MPORT" -u "$MUSER" -p"$MPASS" "$MDB" -e "SELECT 1" >/dev/null 2>&1; then
  mysql -h "$MHOST" -P "$MPORT" -u "$MUSER" -p"$MPASS" "$MDB" \
    -e "DROP TABLE IF EXISTS $MTAB; CREATE TABLE $MTAB(id INT, name VARCHAR(32)); INSERT INTO $MTAB VALUES (1,'eins');" >/dev/null 2>&1
  sed -e "s/@HOST@/$MHOST/; s/@PORT@/$MPORT/; s/@USER@/$MUSER/; s/@PASS@/$MPASS/; s/@DB@/$MDB/; s/@TAB@/$MTAB/" > "$TMP/m.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.db.mysql;

fn zeilen(conn: MySQLConn): int64 {
    var r: MySQLResult := MySQLQuery(conn, "SELECT name FROM @TAB@ WHERE id = 1"c);
    var n: int64 := MySQLNumRows(r);
    MySQLFreeResult(r);
    return n;
}

fn main(): int64 {
    var conn: MySQLConn := MySQLConnect("@HOST@"c, @PORT@, "@USER@"c, "@PASS@"c, "@DB@"c);
    if (conn.fd < 0) { PrintLn("KEINE-VERBINDUNG"); return 1; }

    var stmt: MySQLStmt := MySQLStmtPrepare(conn, "SELECT name FROM @TAB@ WHERE id = ?"c);
    MySQLStmtBindStr(stmt, 0, "1"c);
    var res: MySQLResult := MySQLStmtExecute(conn, stmt);
    MySQLFreeResult(res);

    // #2977: die WIRKUNG auf die Verbindung messen -- dieselbe Abfrage vor
    // und nach MySQLStmtClose. Ein Test, der nur MySQLStmtClose aufruft und
    // dann endet, waere vor dem Fix schon gruen gewesen.
    Print("vor="); PrintLn(IntToStr(zeilen(conn)));
    MySQLStmtClose(stmt);
    Print("nach="); PrintLn(IntToStr(zeilen(conn)));
    Print("fehler=["); Print(MySQLError(conn)); PrintLn("]");
    MySQLClose(conn);

    // #2978: Hostname. Hier zaehlt, dass der Aufruf ZURUECKKOMMT.
    var h: MySQLConn := MySQLConnect("localhost"c, @PORT@, "@USER@"c, "@PASS@"c, "@DB@"c);
    Print("localhost-fd-negativ="); 
    if (h.fd < 0) { PrintLn("ja"); } else { PrintLn("nein"); MySQLClose(h); }
    // Gegenseite: ein Name, den es nicht gibt, muss LAUT scheitern.
    var b: MySQLConn := MySQLConnect("kein.host.invalid"c, @PORT@, "@USER@"c, "@PASS@"c, "@DB@"c);
    Print("ungueltig-fd="); PrintLn(IntToStr(b.fd));
    Print("ungueltig-fehlernr="); PrintLn(IntToStr(b.error_num));
    return 0;
}
EOF
  if uebersetze "$TMP/m.lyx" "$TMP/m"; then
    # Zeitgrenze ist Teil der Messung: vor dem Fix lief der Hostname-Fall in
    # den eigenen Timeout und sah wie ein Infrastrukturproblem aus.
    ( ulimit -v 4000000; timeout 30 "$TMP/m" ) > "$TMP/m.out" 2>&1
    MRC=$?
    holem() { awk -F= -v k="$1" '$1==k {print $2}' "$TMP/m.out" | tr -d '\r'; }
    if [ $MRC -eq 124 ]; then
      nok "#2978 MySQLConnect kommt nicht zurueck (timeout 30 s) -- genau der gemeldete Haenger"
    elif [ $MRC -ne 0 ]; then
      nok "#2977/#2978 MySQL-Programm endet mit rc=$MRC: $(tail -2 "$TMP/m.out" | tr '\n' ' ')"
    else
      ok "#2978 MySQLConnect kommt bei einem Hostnamen innerhalb von 30 s zurueck"
      [ "$(holem vor)" = "1" ] && ok "#2977 Abfrage VOR MySQLStmtClose liefert 1 Zeile" \
        || nok "#2977 vor MySQLStmtClose: $(holem vor) Zeilen, erwartet 1"
      [ "$(holem nach)" = "1" ] && ok "#2977 Abfrage NACH MySQLStmtClose liefert weiter 1 Zeile" \
        || nok "#2977 nach MySQLStmtClose: $(holem nach) Zeilen, erwartet 1 (alt: 0 -- Verbindung unbrauchbar)"
      [ "$(holem 'fehler')" = "[]" ] && ok "#2977 MySQLError ist nach MySQLStmtClose leer" \
        || nok "#2977 MySQLError=$(holem 'fehler'), erwartet [] (alt: [#42000Incorrect database name ''])"
      [ "$(holem localhost-fd-negativ)" = "nein" ] && ok "#2978 \"localhost\" verbindet (ueber GetHostByName, wie std.db.redis)" \
        || nok "#2978 \"localhost\" verbindet nicht -- fd negativ"
      [ "$(holem ungueltig-fd)" = "-1" ] && ok "#2978 unaufloesbarer Name scheitert LAUT (fd=-1) -- die Gegenseite" \
        || nok "#2978 unaufloesbarer Name: fd=$(holem ungueltig-fd), erwartet -1"
      [ "$(holem ungueltig-fehlernr)" = "2005" ] && ok "#2978 unaufloesbarer Name nennt den Grund (error_num 2005)" \
        || nok "#2978 unaufloesbarer Name: error_num=$(holem ungueltig-fehlernr), erwartet 2005"
    fi
    mysql -h "$MHOST" -P "$MPORT" -u "$MUSER" -p"$MPASS" "$MDB" -e "DROP TABLE IF EXISTS $MTAB" >/dev/null 2>&1
  else
    nok "#2977/#2978 MySQL-Testprogramm uebersetzt nicht"
  fi
else
  echo "SKIP #2977 und der MySQL-Teil von #2978: kein MySQL/MariaDB auf $MHOST:$MPORT als $MUSER"
fi

# ============================================================================
# #2978 (PostgreSQL-Teil): eigener Wegwerf-Cluster
# ============================================================================
if [ -n "$PGBIN" ] && command -v python3 >/dev/null 2>&1; then
  PGPORT_T=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  PGPW="p$RANDOM$RANDOM"
  echo "$PGPW" > "$TMP/pw"
  if "$PGBIN/initdb" -D "$TMP/data" -U lyxtest --auth=scram-sha-256 --pwfile="$TMP/pw" -E UTF8 >"$TMP/initdb.log" 2>&1 \
     && "$PGBIN/pg_ctl" -D "$TMP/data" -o "-p $PGPORT_T -c unix_socket_directories='' -c listen_addresses=127.0.0.1" \
          -l "$TMP/pg.log" -w start >/dev/null 2>&1; then
    sed -e "s/@PORT@/$PGPORT_T/; s/@PASS@/$PGPW/" > "$TMP/p.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.db.postgres;

fn main(): int64 {
    // #2978: Hostname. Entscheidend ist, dass der Aufruf ZURUECKKOMMT --
    // vorher wartete connect auf 0.0.0.0 unbegrenzt.
    var h: int64 := PGConnect("localhost"c, @PORT@, "lyxtest"c, "@PASS@"c, "postgres"c);
    Print("localhost-conn="); PrintLn(IntToStr(h));
    if (h != 0) { PGClose(h); }

    // Gegenseite: dieselbe Stelle mit literaler Adresse verbindet und
    // liefert Daten. Ein Test, der nur den Fehlschlag prueft, waere auch von
    // "scheitere immer" erfuellt.
    var g: int64 := PGConnect("127.0.0.1"c, @PORT@, "lyxtest"c, "@PASS@"c, "postgres"c);
    Print("ip-conn-nullzeiger=");
    if (g == 0) { PrintLn("ja"); return 0; }
    PrintLn("nein");
    var res: int64 := PGQuery(g, "SELECT 42"c);
    if (PGFetchRow(res) == 1) {
        Print("ip-wert="); PrintLn(PGGetStr(res, 0));
    } else {
        PrintLn("ip-wert=keine-zeile");
    }
    PGFreeResult(res);
    PGClose(g);
    return 0;
}
EOF
    if uebersetze "$TMP/p.lyx" "$TMP/p"; then
      ( ulimit -v 4000000; timeout 30 "$TMP/p" ) > "$TMP/p.out" 2>&1
      PRC=$?
      holep() { awk -F= -v k="$1" '$1==k {print $2}' "$TMP/p.out" | tr -d '\r'; }
      if [ $PRC -eq 124 ]; then
        nok "#2978 PGConnect kommt nicht zurueck (timeout 30 s) -- genau der gemeldete Haenger"
      elif [ $PRC -ne 0 ]; then
        nok "#2978 PostgreSQL-Programm endet mit rc=$PRC: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
      else
        ok "#2978 PGConnect kommt bei einem Hostnamen innerhalb von 30 s zurueck"
        [ "$(holep localhost-conn)" = "0" ] && ok "#2978 PGConnect(\"localhost\") meldet den Fehlschlag (0)" \
          || nok "#2978 PGConnect(\"localhost\")=$(holep localhost-conn), erwartet 0"
        [ "$(holep ip-conn-nullzeiger)" = "nein" ] && ok "#2978 PGConnect(\"127.0.0.1\") verbindet weiter -- die Gegenseite" \
          || nok "#2978 PGConnect(\"127.0.0.1\") gibt 0, die literale Adresse muss weiter gehen"
        [ "$(holep ip-wert)" = "42" ] && ok "#2978 Abfrage ueber die literale Adresse liefert 42" \
          || nok "#2978 SELECT 42 ergibt \"$(holep ip-wert)\""
      fi
    else
      nok "#2978 PostgreSQL-Testprogramm uebersetzt nicht"
    fi
  else
    echo "SKIP PostgreSQL-Teil von #2978: Cluster startet nicht ($(tail -1 "$TMP/pg.log" 2>/dev/null))"
  fi
else
  echo "SKIP PostgreSQL-Teil von #2978: initdb oder python3 fehlt"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
