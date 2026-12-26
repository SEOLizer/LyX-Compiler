#!/usr/bin/env bash
# tests/win64_wirt_3220_3221_test.sh — lyxc.exe als WIRT (laeuft unter Windows/wine).
#
#   #3220  Wildcard-Import: wildcard_import.lyx las Verzeichnisse mit
#          open(O_DIRECTORY) und getdents64 -- unter Windows scheiterte jeder
#          `import x.*;` mit "Verzeichnis nicht gefunden". Jetzt Win32-Suche.
#   #3221  FFI-Herkunftspruefung: HerkunftKanonisch las /proc/self/fd/N; ohne
#          procfs galt jede Datei als fremd (fail-closed), auch aus --std-path.
#          Jetzt GetFinalPathNameByHandleA.
#
# Beide Seiten: es muss ZUGEHEN, was zugehen soll, und AB bleiben, was ab muss
# (ein fehlendes Verzeichnis; ein fremdes std/ ausserhalb des massgeblichen
# Baums, #2202). Gemessen wird das Erzeugnis, das lyxc.exe schreibt, unter wine.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

if ! command -v wine >/dev/null 2>&1; then
  echo "SKIP wine nicht vorhanden"; echo "0 PASS, 0 FAIL"; exit 0
fi

# lyxc.exe bauen (die rohen Linux-Syscalls, die lyxc selbst noch traegt, sind
# #2606 -- dieser Test fragt nicht nach ihnen).
# Selbstbau: ueber die 60 s des Guards (#1294) -- auf belasteter Maschine 70..100 s Wandzeit.
if ! ( cd "$ROOT" && LYXC_TIMEOUT=900 timeout 900 "$LYXC" --std-path="$ROOT" --target=win64 --format=pe --win64-syscalls=warnen \
         src/lyxc.lyx -o "$TMP/lyxc.exe" ) >"$TMP/bau.log" 2>&1; then
  no "lyxc.exe uebersetzen" "$(grep -m1 -i error "$TMP/bau.log")"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

W() { # Arbeitsverzeichnis, dann lyxc.exe-Argumente; stdout+stderr nach $TMP/w.log
  local d="$1"; shift
  ( cd "$d" && WINEDEBUG=-all timeout 300 wine "$TMP/lyxc.exe" "$@" ) >"$TMP/w.log" 2>&1
}

# ------------------------------------------------------------------ #3220
B="$TMP/wild"; mkdir -p "$B/p/std/gruppe/sub" "$B/p/std/gruppe/.versteckt"
printf 'unit std.gruppe.a;\npub fn GA(): int64 { return 9; }\n' > "$B/p/std/gruppe/a.lyx"
printf 'unit std.gruppe.sub.b;\npub fn GB(): int64 { return 5; }\n' > "$B/p/std/gruppe/sub/b.lyx"
# Was NICHT importiert werden darf: fuehrender Punkt, fremde Endung. Kaeme eine
# davon mit, bricht der Bau an der kaputten Datei.
printf 'das ist kein Lyx\n' > "$B/p/std/gruppe/.hid.lyx"
printf 'das ist kein Lyx\n' > "$B/p/std/gruppe/notiz.txt"
printf 'das ist kein Lyx\n' > "$B/p/std/gruppe/.versteckt/c.lyx"
printf 'import std.gruppe.*;\nfn main(): int64 { PrintLn(IntToStr(GA() + GB())); return 0; }\n' > "$B/wild.lyx"
if W "$B" wild.lyx --target=win64 --std-path=p -o wild.exe && [ -s "$B/wild.exe" ]; then
  aus="$(cd "$B" && WINEDEBUG=-all timeout 60 wine wild.exe 2>/dev/null | tr -d '\r\n')"
  if [ "$aus" = "14" ]; then ok "Wildcard-Import unter Windows-Wirt: GA()+GB()=14 (auch Unterverzeichnis)"
  else no "Wildcard-Import: Erzeugnis gab '$aus' statt 14"; fi
else no "Wildcard-Import uebersetzt nicht" "$(grep -m1 -iE 'error|nicht gefunden' "$TMP/w.log")"; fi

printf 'import std.nichtda.*;\nfn main(): int64 { return 0; }\n' > "$B/fehlt.lyx"
if W "$B" fehlt.lyx --target=win64 --std-path=p -o fehlt.exe; then
  no "fehlendes Verzeichnis wurde angenommen"
elif grep -q "Verzeichnis nicht gefunden: std.nichtda" "$TMP/w.log" && [ ! -e "$B/fehlt.exe" ]; then
  ok "fehlendes Verzeichnis wird weiter gemeldet"
else no "fehlendes Verzeichnis: falsche Meldung" "$(head -2 "$TMP/w.log" | tr '\n' ' ')"; fi

# Eine DATEI ist kein Verzeichnis: `std.gruppe.a` ist a.lyx.
printf 'import std.gruppe.a.*;\nfn main(): int64 { return 0; }\n' > "$B/datei.lyx"
if W "$B" datei.lyx --target=win64 --std-path=p -o datei.exe; then
  no "eine Datei wurde als Verzeichnis angenommen"
elif grep -q "Verzeichnis nicht gefunden: std.gruppe.a" "$TMP/w.log"; then
  ok "eine Datei gilt nicht als Verzeichnis"
else no "Datei-als-Verzeichnis: falsche Meldung" "$(head -2 "$TMP/w.log" | tr '\n' ' ')"; fi

# ------------------------------------------------------------------ #3221
H="$TMP/herk"; mkdir -p "$H/p/std" "$H/fremd/std"
printf 'unit std.probe;\nextern fn meineFn(a: int64): int64 link "probe.dll";\npub fn Wert(): int64 { return 7; }\n' > "$H/p/std/probe.lyx"
cp "$H/p/std/probe.lyx" "$H/fremd/std/probe.lyx"
printf 'import std.probe;\nfn main(): int64 { PrintLn(IntToStr(Wert())); return 0; }\n' > "$H/use.lyx"
cp "$H/use.lyx" "$H/fremd/use.lyx"

if W "$H" use.lyx --target=win64 --std-path=p -o use.exe && [ -s "$H/use.exe" ]; then
  aus="$(cd "$H" && WINEDEBUG=-all timeout 60 wine use.exe 2>/dev/null | tr -d '\r\n')"
  if [ "$aus" = "7" ]; then ok "Unit mit unbekanntem extern aus --std-path wird angenommen (7)"
  else no "extern-Unit: Erzeugnis gab '$aus' statt 7"; fi
else no "extern-Unit aus --std-path abgewiesen" "$(grep -m1 -i error "$TMP/w.log")"; fi

# Dieselbe Frage mit Windows-Pfad (C:\... bzw. Z:\...): Gross-/Kleinschreibung und
# Backslash duerfen nichts aendern.
WP="$(winepath -w "$H/p" 2>/dev/null)"
if [ -n "$WP" ]; then
  if W "$H" use.lyx --target=win64 --std-path="$WP" -o use2.exe && [ -s "$H/use2.exe" ]; then ok "Windows-Pfad ($WP) wird angenommen"
  else no "Windows-Pfad abgewiesen" "$(grep -m1 -i error "$TMP/w.log")"; fi
  WPU="$(printf '%s' "$WP" | tr 'a-z' 'A-Z')"
  if W "$H" use.lyx --target=win64 --std-path="$WPU" -o use3.exe && [ -s "$H/use3.exe" ]; then ok "Grossschreibung des Pfads aendert nichts"
  else no "Grossgeschriebener Pfad abgewiesen" "$(grep -m1 -i error "$TMP/w.log")"; fi
fi

# Gegenseite (#2202): ein std/ NEBEN der Quelle, ausserhalb des --std-path, bleibt fremd.
if W "$H/fremd" use.lyx --target=win64 --std-path=../p -o u.exe; then
  no "fremdes std/ wurde als vertrauenswuerdig angenommen"
elif grep -q "FFI-Sandbox" "$TMP/w.log" && [ ! -e "$H/fremd/u.exe" ]; then
  ok "fremdes std/ ausserhalb des --std-path wird weiter abgewiesen (#2202)"
else no "fremdes std/: falsche Ablehnung" "$(head -2 "$TMP/w.log" | tr '\n' ' ')"; fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
