#!/usr/bin/env bash
# #3724/#3725: Speicherbroker (std/flow/broker.lyx) -- Policy, Region, Zweck,
# Labelbindung, Frist, Loeschlauf, Sperre, Wiederherstellung, Uhr.
# Nur synthetische Daten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

if [ ! -e /lib/x86_64-linux-gnu/libsqlite3.so.0 ] && [ ! -e /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 ]; then
  echo "HINWEIS libsqlite3.so.0 fehlt: Broker auf dieser Plattform nicht nachgewiesen"; exit 0
fi

cat > "$TMP/p.lyx" <<'EOF'
import std.alloc;
import std.string;
import std.db.sqlite;
import std.flow.broker;

fn zeig(name: pchar, code: int64) { PrintStr(name); PrintStr(" "c); PrintInt(code); PrintStr("\n"c); }

fn lade(h: int64, ctx: pchar, id: pchar, name: pchar) {
  var d: pchar := BrokerLoad(h, ctx, id);
  zeig(name, BrokerCode(h));
  if (d as int64 != 0) { PrintStr("daten "c); PrintStr(d); PrintStr("\n"c); }
}

// Argumente: phase policy datenbank kontenbuch jetzt
pub fn main(argc: int64, argv: pchar): int64 {
  var a: int64 := argv as int64;
  var phase: pchar := peek64(a + 8) as pchar;
  var key: pchar := "synthetischer-schluessel-0123456789"c;
  var ck: pchar := "synthetischer-kontext-schluessel-012"c;
  var h: int64 := BrokerOpen(peek64(a + 16) as pchar, peek64(a + 24) as pchar, peek64(a + 32) as pchar,
                             key as int64, StrLen(key), ck as int64, StrLen(ck));
  if (h == 0) { PrintStr("open 1\n"c); return 1; }
  var t: int64 := StrToIntLokal(peek64(a + 40) as pchar);
  BrokerUhr(h, t);
  var ctx: pchar := BrokerKontext(ck as int64, StrLen(ck), "support"c, t + 1000);
  var falsch: pchar := BrokerKontext(ck as int64, StrLen(ck), "werbung"c, t + 1000);
  var alt: pchar := BrokerKontext(ck as int64, StrLen(ck), "support"c, t - 1);
  var fremd: pchar := BrokerKontext(key as int64, StrLen(key), "support"c, t + 1000);
  var db: int64 := 0;

  if (StrEquals(phase, "anlegen"c)) {
    zeig("vor_loeschlauf"c, BrokerStore(h, ctx, "r1"c, "kunde"c, "synth-1"c));
    zeig("sweep_leer"c, BrokerSweep(h));
    zeig("speichern"c, BrokerStore(h, ctx, "r1"c, "kunde"c, "synth-1"c));
    zeig("speichern2"c, BrokerStore(h, ctx, "r2"c, "kunde"c, "synth-2"c));
    lade(h, ctx, "r1"c, "laden"c);
    zeig("zweck"c, BrokerStore(h, falsch, "r3"c, "kunde"c, "x"c));
    zeig("kontext_alt"c, BrokerStore(h, alt, "r3"c, "kunde"c, "x"c));
    zeig("kontext_fremd"c, BrokerStore(h, fremd, "r3"c, "kunde"c, "x"c));
    zeig("policy_unbekannt"c, BrokerStore(h, ctx, "r3"c, "keine"c, "x"c));
    zeig("region_falsch"c, BrokerStore(h, ctx, "r3"c, "kunde_us"c, "x"c));
    zeig("sperre_ohne_grund"c, BrokerSperre(h, "r2"c, true, "team-a"c, ""c));
    zeig("sperre"c, BrokerSperre(h, "r2"c, true, "team-a"c, "rechtsstreit-7"c));
    zeig("gesperrt_schreiben"c, BrokerStore(h, ctx, "r2"c, "kunde"c, "ueberschrieben"c));
  }
  // Nach 9 Tagen: erneutes Speichern setzt den Anker nicht zurueck.
  if (StrEquals(phase, "erneut"c)) {
    zeig("sweep_vorher"c, BrokerSweep(h));
    zeig("erneut"c, BrokerStore(h, ctx, "r1"c, "kunde"c, "synth-1b"c));
    zeig("policy_wechsel"c, BrokerStore(h, ctx, "r1"c, "kunde_lang"c, "synth-1c"c));
  }
  if (StrEquals(phase, "abgelaufen"c)) {
    lade(h, ctx, "r1"c, "frist"c);
    zeig("alarm"c, BrokerStatus(h));
    zeig("speichern_ueberfaellig"c, BrokerStore(h, ctx, "r9"c, "kunde"c, "x"c));
    zeig("geloescht"c, BrokerSweep(h));
    zeig("alarm_weg"c, BrokerStatus(h));
    lade(h, ctx, "r1"c, "nach_loeschen"c);
    lade(h, ctx, "r2"c, "gesperrt_abgelaufen"c);
    zeig("neu_nach_loeschen"c, BrokerStore(h, ctx, "r1"c, "kunde"c, "synth-neu"c));
  }
  if (StrEquals(phase, "wiederhergestellt"c)) {
    lade(h, ctx, "r1"c, "restore_laden"c);
    zeig("restore_sweep"c, BrokerSweep(h));
    zeig("sperre_aus"c, BrokerSperre(h, "r2"c, false, "team-a"c, "verfahren-beendet"c));
    zeig("sweep_nach_sperre"c, BrokerSweep(h));
  }
  if (StrEquals(phase, "uhr"c)) { lade(h, ctx, "r1"c, "uhr_zurueck"c); }
  if (StrEquals(phase, "lesen"c)) { lade(h, ctx, "r1"c, "lesen"c); }
  if (StrEquals(phase, "leere_policy"c)) {
    zeig("sweep_x"c, BrokerSweep(h));
    zeig("leer"c, BrokerStore(h, ctx, "l1"c, ""c, "x"c));
    zeig("mit_leerzeichen"c, BrokerStore(h, ctx, "l1"c, "kunde region=eu"c, "x"c));
  }
  if (StrEquals(phase, "manip_tage"c) || StrEquals(phase, "manip_null"c) || StrEquals(phase, "manip_buch"c)) {
    db := SQLiteOpen(peek64(a + 24) as pchar);
    if (StrEquals(phase, "manip_tage"c)) { SQLiteExec(db, "UPDATE rec SET days='99999', anchor='9999999999'"c); }
    if (StrEquals(phase, "manip_null"c)) { SQLiteExec(db, "UPDATE rec SET days=NULL, anchor=NULL; INSERT INTO rec (id) VALUES (NULL)"c); }
    if (StrEquals(phase, "manip_buch"c)) { SQLiteExec(db, "INSERT INTO rec (id) VALUES ('fremd')"c); }
    SQLiteClose(db);
    zeig(phase, BrokerSweep(h));
    zeig("status"c, BrokerStatus(h));
  }
  if (StrEquals(phase, "manip_daten"c) || StrEquals(phase, "manip_region"c) || StrEquals(phase, "manip_anker"c)) {
    db := SQLiteOpen(peek64(a + 24) as pchar);
    if (StrEquals(phase, "manip_daten"c)) { SQLiteExec(db, "UPDATE rec SET data='gefaelscht' WHERE id='r1'"c); }
    if (StrEquals(phase, "manip_region"c)) { SQLiteExec(db, "UPDATE rec SET region='us', data='synth-1' WHERE id='r1'"c); }
    if (StrEquals(phase, "manip_anker"c)) { SQLiteExec(db, "UPDATE rec SET region='eu', anchor='9999999999' WHERE id='r1'"c); }
    SQLiteClose(db);
    lade(h, ctx, "r1"c, phase);
  }
  BrokerClose(h);
  return 0;
}

fn StrToIntLokal(s: pchar): int64 {
  var v: int64 := 0;
  var i: int64 := 0;
  while (StrCharAt(s, i) != 0) { v := v * 10 + StrCharAt(s, i) - 48; i := i + 1; }
  return v;
}
EOF
if ! timeout 120 "$LYXC" "$TMP/p.lyx" -o "$TMP/p" --std-path="$ROOT/std" > "$TMP/c.log" 2>&1; then
  echo "FAIL uebersetzen"; grep -i error "$TMP/c.log"; exit 1
fi

cat > "$TMP/policy" <<'EOF'
# synthetisch
policy kunde region=eu purpose=support days=10
policy kunde_lang region=eu purpose=support days=1000
policy kunde_us region=us purpose=support days=10
backend daten.db primary=eu replicas=none backups=eu
backend ohne_backup.db primary=eu replicas=none
backend replik_us.db primary=eu replicas=eu,us backups=eu
sweep interval=86400
EOF
T0=1800000000
TAG=86400
lauf() { # phase zeit [db] [buch] [policy]
  (ulimit -v 2000000; timeout 30 "$TMP/p" "$1" "${5:-$TMP/policy}" "$TMP/${3:-daten.db}" "$TMP/${4:-buch.db}" "$2") > "$TMP/out" 2> "$TMP/err"
  echo "rc=$?" >> "$TMP/out"
}
hat() { # fall zeile...
  local fall="$1" z; shift
  for z in "$@"; do
    grep -qxF "$z" "$TMP/out" || { echo "FAIL $fall: fehlt '$z'"; cat "$TMP/out" "$TMP/err"; FAIL=1; return; }
  done
  echo "PASS $fall"
}

lauf anlegen $T0
hat loeschdienst_vorab "vor_loeschlauf 108" "sweep_leer 0" "speichern 0" "speichern2 0" "laden 0" "daten synth-1"
hat zweck_und_kontext "zweck 101" "kontext_alt 101" "kontext_fremd 101"
hat policy_und_region "policy_unbekannt 102" "region_falsch 103"
hat sperre "sperre_ohne_grund 104" "sperre 0" "gesperrt_schreiben 109"
# Verletzungen: Code ohne Nutzdaten und ohne Kennung im Protokoll.
if grep -q 'LYX-FLOW-101 op=store' "$TMP/err" && ! grep -q 'synth\|r3\|werbung' "$TMP/err"; then echo "PASS protokoll"; else echo "FAIL protokoll"; cat "$TMP/err"; FAIL=1; fi
cp "$TMP/daten.db" "$TMP/sicherung.db"

lauf erneut $((T0 + 9 * TAG))
hat anker_bleibt "erneut 0" "policy_wechsel 104"

# Speicherort ohne Nachweis (§15.1), fehlende Backups, Replikat ausserhalb.
for db in unbekannt.db ohne_backup.db replik_us.db; do
  lauf anlegen $((T0 + 9 * TAG)) "$db" "buch_$db"
  hat "ort_$db" "speichern 103"
done

# Policy-Dienst fehlt.
lauf anlegen $((T0 + 9 * TAG)) daten.db buch.db "$TMP/fehlt"
hat dienst_aus "speichern 102" "laden 102"

# Manipulierte Metadaten.
cp "$TMP/daten.db" "$TMP/vor_manip.db"
for m in manip_daten manip_region manip_anker; do
  cp "$TMP/vor_manip.db" "$TMP/daten.db"
  lauf "$m" $((T0 + 9 * TAG))
  hat "$m" "$m 104"
done
cp "$TMP/vor_manip.db" "$TMP/daten.db"

# Leere oder zusammengesetzte Policy-ID trifft keine Policy.
lauf leere_policy $T0 p.db pb.db
hat policy_id "leer 102" "mit_leerzeichen 102"

# Verlaengerte Frist im Datensatz aendert nichts: das Kontenbuch zaehlt.
cp "$TMP/vor_manip.db" "$TMP/daten.db"; cp "$TMP/buch.db" "$TMP/buch.vor"
lauf manip_tage $((T0 + 11 * TAG))
hat manip_tage "manip_tage 1" "status 0"
if grep -aq 'synth-1' "$TMP/daten.db"; then echo "FAIL nutzdaten_weg"; FAIL=1; else echo "PASS nutzdaten_weg"; fi

# NULL-Spalten bringen den Lauf nicht zum Absturz; eine Zeile ohne
# Kontenbuch bleibt stehen und loest Alarm aus.
cp "$TMP/buch.vor" "$TMP/buch.db"; cp "$TMP/vor_manip.db" "$TMP/daten.db"
lauf manip_null $((T0 + 11 * TAG))
hat manip_null "manip_null -104" "status 108" "rc=0"
cp "$TMP/buch.vor" "$TMP/buch.db"; cp "$TMP/vor_manip.db" "$TMP/daten.db"
lauf manip_buch $((T0 + 11 * TAG))
hat manip_buch "manip_buch -104" "status 108"
cp "$TMP/buch.vor" "$TMP/buch.db"; cp "$TMP/vor_manip.db" "$TMP/daten.db"

# Frist zaehlt ab der ERSTEN Erfassung: Tag 11 ist abgelaufen, obwohl am
# Tag 9 neu gespeichert wurde.
lauf abgelaufen $((T0 + 11 * TAG))
hat frist_und_alarm "frist 105" "alarm 108" "speichern_ueberfaellig 108"
hat loeschlauf "geloescht 1" "alarm_weg 0" "nach_loeschen 105" "gesperrt_abgelaufen 105" "neu_nach_loeschen 105"

# §15.1: Wiederherstellung eines abgelaufenen Datensatzes.
cp "$TMP/sicherung.db" "$TMP/daten.db"
lauf wiederhergestellt $((T0 + 11 * TAG + 60))
hat restore "restore_laden 105" "restore_sweep 1" "sperre_aus 0" "sweep_nach_sperre 1"

# Zeitabweichung: eine Stunde zurueck wird abgelehnt, die Toleranz nicht.
lauf uhr $((T0 + 11 * TAG - 3600))
hat uhr_zurueck "uhr_zurueck 107"
lauf lesen $((T0 + 11 * TAG))
hat uhr_toleranz "lesen 105"

exit $FAIL
