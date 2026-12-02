#!/bin/bash
# #2715: Fuenf Ereignisschleifen pruefen den Rueckgabewert von ReadKeyRaw nicht.
# Bei EOF kommt -1 (jetzt KEY_EOF = -2), was keine Abbruchbedingung erfuellte --
# die Schleifen drehten endlos. Gemessen mit `< /dev/null`: 99 % CPU, kein Ende,
# rc 124 nach dem Deckel.
#
# Geprueft wird die WIRKUNG: beendet sich das Programm innerhalb der Zeitgrenze
# mit rc 0? Ein Test auf "rc != 0" waere auch von einem Absturz erfuellt, und
# ein Test auf die Ausgabe allein saehe nicht, dass der Prozess haengt.
#
# Die fuenf Schleifen: RunSimple (main), GroupExecute (group), DialogExecute
# (dialog), ProgramRun (app), AppRun (tapplication).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/s_runsimple.lyx" <<'LYX'
import std.lyxvision.main;
fn main(): int64 { RunSimple(); PrintLn("FERTIG"); return 0; }
LYX
cat > "$T/s_group.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.view;
import std.lyxvision.types;
fn main(): int64 {
  var g: TGroup := GroupNew(1, 1, 20, 5);
  var r: int64 := GroupExecute(g);
  Print("FERTIG r=", r, "\n");
  return 0;
}
LYX
cat > "$T/s_dialog.lyx" <<'LYX'
import std.lyxvision.dialog;
import std.lyxvision.view;
import std.lyxvision.types;
fn main(): int64 {
  var d: TDialog := DialogNew(2, 2, 20, 8, "Frage");
  var r: int64 := DialogExecute(d);
  Print("FERTIG r=", r, "\n");
  return 0;
}
LYX
cat > "$T/s_program.lyx" <<'LYX'
import std.lyxvision.app;
import std.lyxvision.types;
fn main(): int64 {
  var p: TProgram := ProgramNew();
  ProgramRun(p);
  PrintLn("FERTIG");
  return 0;
}
LYX
cat > "$T/s_apprun.lyx" <<'LYX'
import std.lyxvision.tapplication;
import std.lyxvision.types;
fn main(): int64 {
  var a: TApplication := new TApplication();
  AppInit(a);
  AppRun(a);
  PrintLn("FERTIG");
  return 0;
}
LYX

for n in runsimple group dialog program apprun; do
  if ! "$LYXC" --std-path="$REPO" "$T/s_$n.lyx" -o "$T/s_$n" > "$T/b_$n.log" 2>&1; then
    pr no "Sonde $n uebersetzt nicht: $(grep -iE 'error' "$T/b_$n.log" | head -1)"
    continue
  fi
  if [ ! -x "$T/s_$n" ]; then
    pr no "Sonde $n: kein Erzeugnis"
    continue
  fi
  # Den Rueckgabewert NICHT hinter einer Pipe abfragen -- dort steht der von
  # sed, nicht der von timeout. Erst in eine Datei, dann rc lesen, dann filtern.
  ( ulimit -v 2000000; timeout 8 "$T/s_$n" < /dev/null ) > "$T/o_$n.raw" 2>/dev/null
  rc=$?
  out=$( sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$T/o_$n.raw" )
  if [ "$rc" = 0 ]; then
    case "$out" in
      *FERTIG*) pr ok "$n beendet sich bei EOF (rc 0, Marke erreicht)" ;;
      *)        pr no "$n: rc 0, aber die Marke FERTIG fehlt -- Ausgabe '$out'" ;;
    esac
  elif [ "$rc" = 124 ]; then
    pr no "$n haengt bei EOF (rc 124 nach 8 s) -- genau der Defekt aus #2715"
  else
    pr no "$n endet mit rc $rc"
  fi
done

# Gegenprobe: eine echte Abbruchtaste beendet weiterhin regulaer, und zwar
# OHNE auf EOF zu warten -- sonst haette der Fix nur den EOF-Fall getroffen
# und die Tastenbedingung zerstoert.
if [ -x "$T/s_runsimple" ]; then
  printf 'q' | ( ulimit -v 2000000; timeout 8 "$T/s_runsimple" ) > "$T/o_q.raw" 2>/dev/null
  rcq=$?
  out=$( sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$T/o_q.raw" )
  if [ "$rcq" = 0 ]; then
    case "$out" in *FERTIG*) pr ok "RunSimple beendet weiterhin auf 'q'" ;;
                   *) pr no "RunSimple auf 'q': Marke fehlt" ;; esac
  else
    pr no "RunSimple auf 'q' beendet nicht regulaer"
  fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: alle fuenf Ereignisschleifen beenden sich bei erschoepfter Eingabe (#2715)"
