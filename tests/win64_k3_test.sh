#!/usr/bin/env bash
# tests/win64_k3_test.sh — Tanz K3: win64 uebersetzt still, laeuft aber falsch.
#
#   #3192  StrSub: `pop rdx` statt `pop rcx` -- rep movsb mit Zufallslaenge
#   #3204  new T[n]: mmap-Nummer in der Form `48 C7 C0 09 00 00 00` blieb als
#          rohes `syscall` im PE stehen
#   #3193  Map, PrintLn(f64), FloatToStr, StrSplit: Laufzeithelfer waren nur ein
#          `ret` -- falsche Werte (0, 16) oder Absturz
#   #3194  Stack-Canary: Init und Abbruch waren `ret`; der Bericht meldete ihn
#          trotzdem als aktiv
#
# Gemessen wird der WERT und die WIRKUNG (CLAUDE.md "Tests"): nicht, dass etwas
# uebersetzt oder dass der Bereich stimmt. Der Canary-Fall vergleicht win64
# gegen den Linux-Lauf desselben Programms (gleicher IR-Weg, gleiche Rahmen).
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

baue_win() {   # Name -> $TMP/<name>.exe
  ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" --target=win64 --format=pe -o "$TMP/$1.exe" ) >"$TMP/$1.log" 2>&1
}
lauf_win() {   # Name -> stdout in $TMP/<name>.out, stderr in .err, rc in $WRC
  ( cd "$TMP" && WINEDEBUG=-all timeout 120 wine "$1.exe" >"$1.out" 2>"$1.err" ); WRC=$?
}

# ---- #3192: StrSub (stuerzt unter wine). #3204 selbst sieht wine NICHT -- der rohe
# mmap-Syscall laeuft auf dem Linux-Kern durch; ihn zeigen nur die Bytes
# (tests/win64_syscalls_test.sh, Fall "neu"). Hier steht der Wert dazu.
# ---- #3204 + #3192: new T[n] und StrSub
cat > "$TMP/a.lyx" <<'LYX'
fn main(): int64 {
    var a: int64[] := new int64[4];
    a[1] := 5;
    PrintLn(a[1]);
    var n: int64 := 6;
    var b: int64[] := new int64[n];
    b[5] := 77;
    PrintLn(b[5]);
    var s: pchar := StrSub("abcdef", 1, 3);
    PrintLn(s);
    PrintLn(StrSub("abcdef", 4, 2));
    return 0;
}
LYX
if baue_win a; then
  lauf_win a
  aus="$(tr '\n' '|' < "$TMP/a.out")"
  if [ "$aus" = "5|77|bcd|ef|" ]; then ok "new T[n] und StrSub (#3204, #3192)"; else no "new T[n] und StrSub" "erhalten '$aus' rc=$WRC"; fi
else no "a uebersetzt" "$(grep -m1 -i error "$TMP/a.log")"; fi

# ---- #3193: Map, f64, FloatToStr, StrSplit
cat > "$TMP/m.lyx" <<'LYX'
fn main(): int64 {
    var m: Map<int64, int64> := {1: 10, 2: 20};
    PrintLn(m[1]);
    PrintLn(m[2]);
    var m2: Map<int64, int64>;
    m2[5] := 30;
    PrintLn(m2[5]);
    var m3: Map<pchar, int64> := {"Alice": 30, "Bob": 41};
    PrintLn(m3["Alice"]);
    PrintLn(m3["Bob"]);
    var x: f64 := 2.5;
    PrintLn(x);
    PrintLn(FloatToStr(0.125));
    var p: array<pchar> := StrSplit("ab,c,def", ",");
    PrintLn(len(p));
    PrintLn(StrLen(p[0]));
    PrintLn(StrCharAt(p[1], 0));
    PrintLn(StrLen(p[2]));
    return 0;
}
LYX
if baue_win m; then
  lauf_win m
  aus="$(tr '\n' '|' < "$TMP/m.out")"
  soll="10|20|30|30|41|2.500000|0.125000|3|2|99|3|"
  if [ "$aus" = "$soll" ]; then ok "Map, PrintLn(f64), FloatToStr, StrSplit (#3193)"; else no "Map/f64/StrSplit" "erhalten '$aus' statt '$soll' rc=$WRC"; fi
else no "m uebersetzt" "$(grep -m1 -i error "$TMP/m.log")"; fi

# ---- #3194: Canary. Rahmen aus Linux messen, win64 muss dasselbe tun.
canary_quelle() {   # k
  cat <<LYX
fn g(k: int64): int64 {
    var x: int64 := 5;
    var a: int64 := @x;
    poke64(a + k * 8, 16705);
    return 7;
}
fn main(): int64 {
    PrintLn(g($1));
    PrintLn("weitergelaufen");
    return 0;
}
LYX
}
abbrueche_linux=0
# k=4 faellt weg: dort liegt auf Linux schon das gesicherte rbp/die Ruecksprung-
# adresse, und die Rahmen beider Ziele unterscheiden sich ab hier.
for k in 0 1 2 3; do
  canary_quelle $k > "$TMP/c$k.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/c$k.lyx" -o "$TMP/c$k.elf" >"$TMP/c$k.llog" 2>&1
  ( ulimit -v 2000000; "$TMP/c$k.elf" >"$TMP/c$k.lout" 2>"$TMP/c$k.lerr" ); lrc=$?
  if baue_win c$k; then lauf_win c$k; else no "c$k uebersetzt"; continue; fi
  l_abbruch=0; w_abbruch=0
  [ "$lrc" = 134 ] && l_abbruch=1
  [ "$WRC" = 134 ] && w_abbruch=1
  if [ "$l_abbruch" = 0 ] && { [ "$lrc" != 0 ] || [ "$WRC" != 0 ]; } && [ "$lrc" != "$WRC" ]; then
    no "Canary k=$k: Linux rc=$lrc, win64 rc=$WRC (weder beide 0 noch beide 134)"; continue
  fi
  [ "$l_abbruch" = 1 ] && abbrueche_linux=$((abbrueche_linux+1))
  if [ "$l_abbruch" != "$w_abbruch" ]; then
    no "Canary k=$k: Linux rc=$lrc, win64 rc=$WRC"
  elif [ "$w_abbruch" = 1 ]; then
    if grep -q "stack smashing detected" "$TMP/c$k.err" && ! grep -q weitergelaufen "$TMP/c$k.out"; then
      ok "Canary k=$k: win64 bricht mit 134 und Meldung ab"
    else no "Canary k=$k: rc 134, aber Meldung/Ausgabe falsch" "$(cat "$TMP/c$k.err" | head -2) / $(cat "$TMP/c$k.out" | head -2)"; fi
  else
    ok "Canary k=$k: kein Abbruch bei Linux und win64 (Rahmen nicht getroffen)"
  fi
done
# Blindheit ausschliessen: mindestens ein k muss den Canary treffen, sonst
# prueft die Schleife oben nur "nichts passiert".
if [ "$abbrueche_linux" -ge 1 ]; then ok "mindestens ein k trifft den Canary ($abbrueche_linux)"; else no "kein k trifft den Canary -- Test blind"; fi

# Ein Canary aus lauter Nullen (alter no-op __lyx_canary_init) wuerde den
# Schreibwert 16705 bemerken, aber NICHT den Wert 0: der Zielwert muss der
# echte, zufaellige Canary sein, nicht eine Null. Genau dieser Schreibwert
# trennt "Init laeuft" von "Init ist ein ret". Der RDTSC-Rueckfall (CPU ohne
# RDRAND) ist auf dieser Maschine nicht erreichbar und bleibt ungemessen.
# Derselbe Rahmen wie oben (g(k), k=3 trifft den Slot), nur mit Wert 0.
canary_quelle 3 | sed 's/16705/0/' > "$TMP/z.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/z.lyx" -o "$TMP/z.elf" >/dev/null 2>&1
( ulimit -v 2000000; "$TMP/z.elf" >/dev/null 2>&1 ); zl=$?
if baue_win z; then
  lauf_win z
  if [ "$zl" = 134 ] && [ "$WRC" = 134 ]; then ok "Canary: auch ein Nullwert im Slot wird erkannt (Init ist nicht ret)"
  else no "Canary-Nullwert: Linux rc=$zl, win64 rc=$WRC (erwartet beide 134)"; fi
else no "z uebersetzt"; fi

# Gegenseite: ein sauberes Programm darf nicht abbrechen (Canary nicht 0, nicht zufaellig falsch).
cat > "$TMP/s.lyx" <<'LYX'
fn g(): int64 {
    var x: int64 := 5;
    var a: int64 := @x;
    poke64(a, 9);
    return peek64(a);
}
fn main(): int64 {
    var i: int64 := 0;
    var sum: int64 := 0;
    while (i < 1000) { sum := sum + g(); i := i + 1; }
    PrintLn(sum);
    return 0;
}
LYX
if baue_win s; then
  lauf_win s
  if [ "$WRC" = 0 ] && [ "$(tr -d '\n' < "$TMP/s.out")" = "9000" ]; then ok "sauberes Programm bricht nicht ab"; else no "sauberes Programm" "rc=$WRC '$(cat "$TMP/s.out")' $(head -1 "$TMP/s.err")"; fi
else no "s uebersetzt"; fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
