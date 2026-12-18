#!/usr/bin/env bash
# tests/rueckgabepfad_3415_test.sh — #3415 (sema), #3413 + #3407 (Linter W010).
#
# Vorher: sema lehnte nur eine Funktion ab, die GAR kein `return` trug
# (_hasReturnIn); `return` in einem Zweig genuegte, der Codegen setzte am Ende
# `xor rax,rax`, der Aufrufer bekam still 0. Der Linter (W010) prueft nur die
# LETZTE Anweisung auf return / if-else mit return: Fehlalarm bei else-if-Kette,
# match, try, Block, @if/@else, throw, exit, while(true) (#3413) und bei totem
# Code hinter return (#3407).
# Jetzt gibt es EINE Flussanalyse (src/frontend/rueckgabefluss.lyx), die beide
# benutzen.
#
# BEIDE SEITEN: jede Form, die vollstaendig endet, muss uebersetzen UND den
# richtigen Wert liefern (Wirkung, nicht nur "kein Fehler"); jede Form mit
# fehlendem Pfad muss abgewiesen werden. Ein Test, der nur das eine zeigt,
# waere von "melde alles" bzw. "melde nichts" erfuellt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
MSG="ohne return"

# --- Seite 1: vollstaendige Pfade uebersetzen und liefern den richtigen Wert --
cat > "$TMP/ok.lyx" <<'LYX'
fn FElseIf(a: int64): int64 {
  if (a > 0) { return 11; } else if (a < 0) { return 12; } else { return 13; }
}
fn FMatch(a: int64): int64 {
  match a { case 1 => { return 21; } case _ => { return 22; } }
}
fn FTry(a: int64): int64 {
  try { return 31; } catch (e: int64) { return 32; }
}
fn FBlock(a: int64): int64 {
  if (a > 5) { return 41; }
  { return 42; }
}
fn FAtIf(a: int64): int64 {
  @if (TARGET_WINDOWS == 1) { return a + 51; } @else { return a + 52; }
}
fn FThrow(a: int64): int64 {
  if (a > 0) { return 61; }
  throw a;
}
fn FExit(a: int64): int64 {
  if (a > 0) { return 71; }
  exit(3);
}
fn FWhile(a: int64): int64 {
  while (true) { if (a > 3) { return 81; } a := a + 1; }
}
fn FTief(a: int64): int64 {
  if (a > 0) { if (a > 5) { return 91; } else { return 92; } } else { return 93; }
}
fn FTot(a: int64): int64 {
  return a + 5;
  a := 0;
}
fn FSwitch(a: int64): int64 {
  switch (a) { case 1: { return 101; } default: { return 102; } }
}
fn FFinally(a: int64): int64 {
  try { a := a + 1; } finally { return 111; }
}
fn FRepeat(a: int64): int64 {
  repeat { return 121; } until (a > 0);
}
type K = class {
  v: int64;
  fn M(a: int64): int64 {
    if (a > 0) { return 131; } else if (a < 0) { return 132; } else { return 133; }
  }
};
fn main(): int64 {
  var k: K := new K();
  var s: int64 := 0;
  // jede Form mit einem Wert, der sie eindeutig macht; Summe vergleichen waere
  // blind fuer Vertauschungen, darum je Form eine eigene Pruefung.
  if (FElseIf(1) != 11 || FElseIf(0 - 1) != 12 || FElseIf(0) != 13) { return 1; }
  if (FMatch(1) != 21 || FMatch(7) != 22) { return 2; }
  if (FTry(0) != 31) { return 3; }
  if (FBlock(9) != 41 || FBlock(0) != 42) { return 4; }
  if (FAtIf(0) != 52) { return 5; }
  if (FThrow(1) != 61) { return 6; }
  if (FExit(1) != 71) { return 7; }
  if (FWhile(0) != 81) { return 8; }
  if (FTief(9) != 91 || FTief(2) != 92 || FTief(0) != 93) { return 9; }
  if (FTot(1) != 6) { return 10; }
  if (FSwitch(1) != 101 || FSwitch(2) != 102) { return 11; }
  if (FFinally(0) != 111) { return 12; }
  if (FRepeat(0) != 121) { return 13; }
  if (k.M(1) != 131 || k.M(0 - 1) != 132 || k.M(0) != 133) { return 14; }
  return 42;
}
LYX
"$LYXC" --std-path="$ROOT" "$TMP/ok.lyx" -o "$TMP/ok" >"$TMP/ok.log" 2>&1; rc=$?
if [ $rc -ne 0 ] || [ ! -x "$TMP/ok" ]; then
  no "vollstaendige Pfade uebersetzen" "rc=$rc: $(grep -m3 -a 'error' "$TMP/ok.log")"
else
  "$TMP/ok"; r=$?
  [ $r -eq 42 ] && ok "vollstaendige Pfade: jede Form liefert ihren Wert (rc 42)" \
                || no "vollstaendige Pfade" "Pruefung $r schlug fehl (rc 42 erwartet)"
fi
# arm64: gleicher Frontend-Weg, nur uebersetzen
"$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/ok.lyx" -o "$TMP/ok_a64" >/dev/null 2>&1 \
  && ok "vollstaendige Pfade: --target=arm64 uebersetzt" || no "arm64" "uebersetzt nicht"

# --- Seite 2: fehlende Pfade werden abgewiesen ---------------------------------
fehlt() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/f.lyx"; rm -f "$TMP/f"
  m="$("$LYXC" --std-path="$ROOT" "$TMP/f.lyx" -o "$TMP/f" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] || [ -f "$TMP/f" ]; then no "$1" "uebersetzt, statt zu melden (rc=$rc)"; return; fi
  case "$m" in *"$MSG"*) ok "$1" ;; *) no "$1" "Meldung ohne '$MSG': $(printf '%s' "$m" | grep -a error | head -2)" ;; esac
}
M='fn main(): int64 { return 0; }'
fehlt "Repro #3415: return nur im if" "fn G(a: int64): int64 {
  var t: int64 := a * 1000 + 77;
  if (a > 0) { return 1; }
}
$M"
fehlt "else-if-Kette ohne Schluss-else" "fn G(a: int64): int64 { if (a > 0) { return 1; } else if (a < 0) { return 2; } }
$M"
fehlt "match: ein Fall laeuft durch" "fn G(a: int64): int64 { match a { case 1 => { return 1; } case _ => { a := 2; } } }
$M"
fehlt "try: catch laeuft durch" "fn G(a: int64): int64 { try { return 1; } catch (e: int64) { a := 2; } }
$M"
fehlt "while(true) mit break" "fn G(a: int64): int64 { if (a > 100) { return 1; } while (true) { if (a > 3) { break; } a := a + 1; } }
$M"
fehlt "switch ohne default" "fn G(a: int64): int64 { switch (a) { case 1: { return 1; } case 2: { return 2; } } }
$M"
fehlt "switch: Fall mit break" "fn G(a: int64): int64 { switch (a) { case 1: { break; } default: { return 2; } } }
$M"
fehlt "verschachtelte Funktion: return nur im if" "fn main(): int64 {
  fn inner(a: int64): int64 { if (a > 0) { return 1; } }
  return inner(0);
}"
fehlt "Methode: return nur im if" "type K = class { v: int64; fn G(a: int64): int64 { if (a > 0) { return 1; } } };
$M"
fehlt "geschachtelt: inneres if ohne else" "fn G(a: int64): int64 { if (a > 0) { if (a > 5) { return 1; } } else { return 2; } }
$M"
fehlt "if/else: ein Zweig ohne return" "fn G(a: int64): int64 { if (a > 0) { a := 1; } else { return 2; } }
$M"

# #3484: auch generisches T (Funktion, Methode, generische Klasse) und Lambdas
fehlt "generisches T ohne return" "fn G<T>(x: T): T { var y: int64 := 1; }
fn main(): int64 { return G(3); }"
fehlt "generisches T: return nur im if" "fn G<T>(x: T, a: int64): T { if (a > 0) { return x; } }
$M"
fehlt "generische Methode" "type K = class { v: int64; fn G<T>(x: T): T { var y: int64 := 1; } };
$M"
fehlt "generische Klasse, instanziiert" "type Box<T> = class { v: T; fn G(a: int64): T { if (a > 0) { return self.v; } } };
fn main(): int64 { var b: Box<int64> := new Box<int64>(); return b.G(0); }"
fehlt "Lambda: return nur im if" "fn main(): int64 { var f: fn(int64): int64 := fn(a: int64): int64 { if (a > 0) { return 1; } }; return f(0); }"

# Ein unklares Konstrukt, das NICHT auf dem Weg zum Ende liegt, deckt nichts zu.
fehlt "exit nur in einem Zweig des Gerufenen" "fn Check(c: int64) { if (c == 0) { exit(1); } }
fn G(a: int64): int64 { Check(a); if (a > 0) { return 1; } }
$M"
fehlt "unklare Schleife in einem abgeschlossenen Zweig" "fn G(a: int64): int64 { if (a > 100) { while (a > 0) { return 1; } return 2; } a := a + 1; }
$M"

# --- #3484: nichts wird schwaecher als vor #3484 (alt Fehler -> neu Fehler) ----
fehlt "while mit Bedingung" "fn G(a: int64): int64 { while (a < 3) { return 1; } }
$M"
fehlt "while mit Variable" "fn main(): int64 { var t: bool := true; while (t) { return 0; } }"
fehlt "Methode: while mit Bedingung" "type K = class { v: int64; fn G(a: int64): int64 { while (a < 3) { return 1; } } };
$M"
fehlt "for-Schleife mit festen Grenzen" "fn G(a: int64): int64 { for i := 0 to 3 { return i; } }
$M"
fehlt "exit-Huelle" "fn Fatal() { exit(1); }
fn G(a: int64): int64 { if (a > 0) { return 1; } Fatal(); }
$M"
fehlt "nur asm-Block" "fn G(): int64 { asm { \"nop\" } }
$M"
fehlt "while(true) ohne return" "fn G(): int64 { while (true) { } }
$M"

# --- #3484: neu geprueft (T, Lambda) und unklar -> Warnung auch OHNE --lint ----
unklar() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/u.lyx"; rm -f "$TMP/u"
  m="$("$LYXC" --std-path="$ROOT" "$TMP/u.lyx" -o "$TMP/u" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] || [ ! -f "$TMP/u" ]; then no "$1" "rc=$rc: $(printf '%s' "$m" | grep -a error | head -2)"; return; fi
  case "$m" in *"nicht ausgeschlossen"*W010*) ok "$1" ;; *) no "$1" "keine Warnung: $m" ;; esac
}
unklar "T: while mit Bedingung" "fn G<T>(a: T): T { while (a < 3) { return a; } }
fn main(): int64 { return G(3); }"
unklar "T: match ohne case _" "fn G<T>(a: T): T { match a { case 1 => { return a; } } }
fn main(): int64 { return G(1); }"
unklar "T: asm-Block" "fn G<T>(a: T): T { asm { \"nop\" } }
fn main(): int64 { G(1); return 0; }"
unklar "T: exit-Huelle" "fn Fatal() { exit(1); }
fn G<T>(a: T): T { if (a > 0) { return a; } Fatal(); }
fn main(): int64 { return G(1); }"
unklar "Lambda: while mit Bedingung" "fn main(): int64 { var f: fn(int64): int64 := fn(a: int64): int64 { while (a < 3) { return 1; } }; return f(0) - 1; }"
# Sicher ohne Ende: weder Fehler noch Warnung
printf 'fn G<T>(a: T): T { while (true) { } }\n%s\n' "$M" > "$TMP/w.lyx"
m="$("$LYXC" --std-path="$ROOT" "$TMP/w.lyx" -o "$TMP/w" 2>&1)"; rc=$?
case "$rc:$m" in 0:*W010*) no "T: while(true)" "Warnung: $m" ;; 0:*) ok "T: while(true): kein Fehler, keine Warnung" ;; *) no "T: while(true)" "rc=$rc $m" ;; esac

# --- Seite 3: Linter W010 (#3413/#3407) an den Sonden -------------------------
P="$ROOT/.claude/skills/lyx-linter-test"
if [ -x "$P/scripts/lintprobe.sh" ] || [ -f "$P/scripts/lintprobe.sh" ]; then
  out="$(LYXC="$LYXC" bash "$P/scripts/lintprobe.sh" "$P"/examples/w010_neg_formen.lyx "$P"/examples/w010_pos_formen.lyx \
         "$P"/examples/w010_neg.lyx "$P"/examples/w010_pos.lyx "$P"/examples/ctx_methode_w010_w006_w008_w002.lyx 2>&1)"; rc=$?
  [ $rc -eq 0 ] && ok "W010-Sonden (Formen, beide Seiten): alle PASS" || no "W010-Sonden" "$(printf '%s' "$out" | grep -v '^PASS')"
else
  no "W010-Sonden" "lintprobe.sh fehlt"
fi
# #3407: ein einziger Fehler (toter Code hinter return) erzeugt nur W006, nicht auch W010
printf 'fn Foo(a: int64): int64 {\n  return a;\n  a := 0;\n}\nfn main(): int64 { return Foo(1); }\n' > "$TMP/d.lyx"
m="$("$LYXC" --std-path="$ROOT" --lint-only "$TMP/d.lyx" 2>&1)"
case "$m" in *W010*) no "#3407 W010 trotz return" "$m" ;; *W006*) ok "#3407 toter Code: W006, kein W010" ;; *) no "#3407 W006" "keine W006: $m" ;; esac

echo "== $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
