#!/usr/bin/env bash
# tests/rechte_3816_test.sh -- #3816: Rechte pruefen, was sie zusagen.
#   A. open-Flags nach Capability: Schreibzugriff (O_WRONLY/O_RDWR/O_TRUNC) gehoert
#      zu fs.write, Anlegen (O_CREAT) zu fs.create. Vorher gab jede der beiden
#      Capabilities ALLE Flags frei, fs.read liess O_CREAT durch. Gemessen wird die
#      Wirkung am Lauf (SIGSYS = rc 159, Datei entstanden / veraendert oder nicht)
#      UND die erlaubte Gegenseite.
#   B. `restrict [..]` prueft die Deklaration des Moduls wie `grant`: deklariert
#      das Modul mehr, als restrict nennt, ist es ein Fehler; sonst uebersetzt es.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
# open(path, flags): Ergebnis ist der Rueckgabewert (>= 0 heisst: der Kern hat erlaubt)
mk() { # name, caps, flags, pfad
  cat > "$TMP/$1.lyx" <<LYX
@capabilities([$2, system.exit])
fn main(): int64 {
  var fd: int64 := sys_open("$4"c, $3, 420);
  if fd >= 0 { PrintStr("OFFEN\n"c); return 0; }
  PrintStr("ABGELEHNT\n"c);
  return 3;
}
LYX
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || nok "$1 uebersetzt nicht"
}
probe() { # name, erwartung (OFFEN | SIGSYS), Beschreibung
  "$TMP/$1" >"$TMP/o" 2>&1; local rc=$?
  if [ "$2" = SIGSYS ]; then [ $rc = 159 ] && ok "$3" || nok "$3 (rc=$rc $(cat "$TMP/o"))"
  else [ $rc = 0 ] && grep -q OFFEN "$TMP/o" && ok "$3" || nok "$3 (rc=$rc $(cat "$TMP/o"))"; fi
}
W=1; RW=2; CREAT=64; TRUNC=512
echo old > "$TMP/alt"
# fs.create allein: Anlegen ja, Schreiben nein
mk c_write 'fs.create' $((W|TRUNC)) "$TMP/alt"
probe c_write SIGSYS "fs.create allein: O_WRONLY|O_TRUNC auf Bestand verboten"
[ "$(cat "$TMP/alt")" = old ] && ok "fs.create allein: Bestand unveraendert" || nok "Bestand veraendert"
mk c_rdwr 'fs.create' $((RW|CREAT)) "$TMP/neu1"
probe c_rdwr SIGSYS "fs.create allein: O_RDWR|O_CREAT verboten"
mk c_creat 'fs.create' $((CREAT)) "$TMP/neu2"
# Landlock verweigert das anschliessende Lesen der neuen Datei (EACCES), das
# Anlegen selbst gelingt: gemessen wird die Datei, nicht der Rueckgabewert.
"$TMP/c_creat" >/dev/null 2>&1; rc=$?
[ $rc != 159 ] && [ -e "$TMP/neu2" ] && ok "fs.create allein: O_CREAT nicht verboten, Datei ist entstanden" || nok "fs.create O_CREAT (rc=$rc)"
# fs.write allein: Schreiben ja, Anlegen nein
mk w_creat 'fs.write' $((W|CREAT)) "$TMP/neu3"
probe w_creat SIGSYS "fs.write allein: O_CREAT verboten"
[ ! -e "$TMP/neu3" ] && ok "fs.write allein: keine Datei entstanden" || nok "Datei entstanden"
mk w_trunc 'fs.write' $((W|TRUNC)) "$TMP/alt"
probe w_trunc OFFEN "fs.write allein: O_WRONLY|O_TRUNC auf Bestand erlaubt"
# fs.write + fs.create: beides
mk wc 'fs.write, fs.create' $((W|CREAT|TRUNC)) "$TMP/neu4"
probe wc OFFEN "fs.write+fs.create: O_WRONLY|O_CREAT|O_TRUNC erlaubt"
# fs.read: weder Schreiben noch Anlegen
mk r_creat 'fs.read' $((CREAT)) "$TMP/neu5"
probe r_creat SIGSYS "fs.read: O_CREAT verboten"
mk r_trunc 'fs.read' $((TRUNC)) "$TMP/alt"
probe r_trunc SIGSYS "fs.read: O_TRUNC verboten"
mk r_ok 'fs.read' 0 "/etc/hostname"
probe r_ok OFFEN "fs.read: O_RDONLY erlaubt"
# --- B: restrict ---
mkdir -p "$TMP/p/paket"
cat > "$TMP/p/paket/zwei.lyx" <<'LYX'
@capabilities([fs.read, fs.write])
unit paket.zwei;
pub fn Zwei(): int64 { return 7; }
LYX
chk() { # name, import-Klausel, erwartet: FEHLER | OK, Text
  cat > "$TMP/p/$1.lyx" <<LYX
@capabilities([fs.read, fs.write])
import paket.zwei $2;
fn main(): int64 { return Zwei(); }
LYX
  AUS=$(cd "$TMP/p" && "$LYXC" -I . "$1.lyx" -o "$TMP/p/$1.out" 2>&1); local rc=$?
  if [ "$3" = FEHLER ]; then
    [ $rc != 0 ] && echo "$AUS" | grep -q "restrict schliesst nicht aus, was das Modul deklariert: fs.write" && ok "$4" || nok "$4 (rc=$rc $(echo "$AUS" | grep -m1 -i error))"
  else
    [ $rc = 0 ] && ! echo "$AUS" | grep -q "restrict schliesst" && ok "$4" || nok "$4 (rc=$rc $(echo "$AUS" | grep -m1 -i error))"
  fi
}
chk r_zu 'restrict [fs.read]' FEHLER "restrict [fs.read] auf Modul mit fs.read+fs.write: Fehler nennt fs.write"
chk r_voll 'restrict [fs.read, fs.write]' OK "restrict deckt die Deklaration: uebersetzt"
chk r_ohne '' OK "ohne restrict: unveraendert"
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
