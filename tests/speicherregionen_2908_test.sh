#!/usr/bin/env bash
# tests/speicherregionen_2908_test.sh -- Speicherregionen und `move x to g;` (#2908, LF-01, LF-03).
# Geprueft wird die WIRKUNG am Erzeugnis, beide Seiten:
#   (ro-Region: nur mit konstantem Anfangswert, siehe speicherregionen_ro_4021_test.sh)
#   - Ablage: Adresse & 0xFFF der Variablen = von Hand gerechneter Offset in der Region
#     (g: 0, t: 8 -- die TMR-Variable belegt danach 8200 Byte --, h in der Region KLEIN: 0);
#     eine Variable ohne `region` liegt AUSSERHALB der Region (Abstand zur Regionsbasis);
#   - Wert nach dem move; bei @redundant stehen alle drei Zellen (Zellen per peek64 gelesen)
#     und eine verfaelschte Kopie wird ueberstimmt;
#   - Kopierpruefung: ohne Testhook 0 Abweichungen, mit --move-fault genau die erwarteten
#     (2: eine Zelle ohne TMR, Kopie B mit TMR); mit `fault hard` Exit 132, ohne Hook Exit 0;
#   - Quelle nach move ungueltig; jede unzulaessige Form wird laut abgewiesen -- und die
#     zulaessige Gegenform uebersetzt (beide Seiten);
#   - Altcode: `move` als Funktions- und Variablenname bleibt gueltig;
#   - #3879: dieselbe Ablage und Kopierpruefung auf arm64/riscv64 (qemu) und wasm32 (node),
#     lyxos ueber den lokalen LBF-Lader (nur Ganzzahl, ohne Ausgabe); `handler=NAME`;
#     move in Zweig/Schleife, Quelle global, f64/f32 -- je mit Gegenfall, der abgewiesen wird.
# NICHT abgedeckt (Rest, siehe docs/speicherregionen-2908.md): feste Hardware-Adressen
# (base=), lokale Variablen/Aggregate in Regionen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

printf 'region SRAM size=32768\nregion ROM size=4096 ro\nregion KLEIN size=64\n' > "$TMP/p.txt"
printf 'region SRAM size=32768\nregion ROM size=4096 ro\nregion KLEIN size=64\nfault hard\n' > "$TMP/ph.txt"

# bau NAME PROFIL SCHALTER QUELLE -> $TMP/NAME (Erzeugnis) oder Misserfolg
bau() {
  printf '%s\n' "$4" > "$TMP/$1.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=(--speicherprofil="$TMP/$2")
  [ -n "$3" ] && args+=($3)
  "$LYXC" "${args[@]}" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.err" 2>&1
}
# lauf NAME PROFIL SCHALTER QUELLE ERWARTET
lauf() {
  if ! bau "$1" "$2" "$3" "$4"; then no "$1" "uebersetzt nicht: $(grep -h error "$TMP/$1.err" | head -1)"; return; fi
  got="$("$TMP/$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$5 " ]; then ok "$1"; else no "$1" "got='$got' want='$5'"; fi
}
# nein NAME PROFIL QUELLE MELDUNG: muss abbrechen, mit der Meldung, ohne Erzeugnis
nein() {
  rm -f "$TMP/$1"
  if bau "$1" "$2" "" "$3"; then no "$1" "ohne Fehler"; return; fi
  if [ -e "$TMP/$1" ]; then no "$1" "Erzeugnis trotz Fehler"; return; fi
  grep -q -- "$4" "$TMP/$1.err" && ok "$1" || no "$1" "keine Meldung '$4': $(grep -h error "$TMP/$1.err" | head -1)"
}

Q_BASIS='import src.std.io;
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
var h: int64 region KLEIN := 3;
var normal: int64 := 4;
fn setze(w: int64): int64 {
  move w to g;
  return 0;
}
fn main(): int64 {
  var x: int64 := 42;
  move x to g;
  var y: int64 := 77;
  move y to t;
  PrintLn(g);
  PrintLn(t);
  PrintLn(h);
  PrintLn(@g & 4095);
  PrintLn(@t & 4095);
  PrintLn(@h & 4095);
  PrintLn(@t - @g);
  PrintLn((@normal - @g) < 0 || (@normal - @g) >= 32768);
  PrintLn(peek64(@t) == 77 && peek64(@t + 4096) == 77 && peek64(@t + 8192) == 77);
  PrintLn(MoveFehler());
  setze(5);
  PrintLn(g);
  return 0;
}'
# 42 77 3 | Offsets 0 8 0 | Abstand 8 | normal ausserhalb 1 | drei Zellen 1 | 0 Abweichungen | Parameter 5
lauf region.wert-und-ablage p.txt "" "$Q_BASIS" "42 77 3 0 8 0 8 true true 0 5"

# TMR in der Region: eine verfaelschte Kopie wird beim Lesen ueberstimmt (Stimme 2 aus 3).
lauf region.tmr-stimmt p.txt "" 'import src.std.io;
@redundant var t: int64 region SRAM := 2;
fn main(): int64 {
  var y: int64 := 77;
  move y to t;
  poke64(@t + 4096, 5);
  PrintLn(t);
  PrintLn(is_tmr(t));
  return 0;
}' "77 1"

# Kopierpruefung, beide Seiten: ohne Hook 0, mit Hook genau 2 (g: die einzige Zelle, t: Kopie B).
Q_HOOK='import src.std.io;
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
fn main(): int64 {
  var x: int64 := 42;
  move x to g;
  var y: int64 := 77;
  move y to t;
  PrintLn(MoveFehler());
  PrintLn(g);
  PrintLn(t);
  return 0;
}'
lauf pruefung.ohne-hook-null p.txt "" "$Q_HOOK" "0 42 77"
lauf pruefung.hook-zaehlt p.txt "--move-fault" "$Q_HOOK" "2 43 77"

# fault hard: mit Hook Trap (SIGILL = 132), ohne Hook normales Ende.
if bau hart.ja ph.txt "--move-fault" "$Q_HOOK"; then
  ( ulimit -c 0; "$TMP/hart.ja" >/dev/null 2>&1 ) 2>/dev/null; rc=$?
  [ "$rc" = 132 ] && ok "pruefung.hart-trap" || no "pruefung.hart-trap" "rc=$rc want 132"
else no "pruefung.hart-trap" "uebersetzt nicht"; fi
if bau hart.nein ph.txt "" "$Q_HOOK"; then
  "$TMP/hart.nein" >/dev/null 2>&1; rc=$?
  [ "$rc" = 0 ] && ok "pruefung.hart-ohne-hook-ruhig" || no "pruefung.hart-ohne-hook-ruhig" "rc=$rc want 0"
else no "pruefung.hart-ohne-hook-ruhig" "uebersetzt nicht"; fi

# Altcode: `move` bleibt als Name gueltig (weiches Wort).
lauf altcode.move-als-name "" "" 'import src.std.io;
fn move(a: int64): int64 { return a + 1; }
fn main(): int64 {
  var to2: int64 := move(3);
  PrintLn(to2);
  return 0;
}' "4"

# Ablehnungen (Gegenform steht oben bzw. unten: dieselbe Quelle ohne den Fehler uebersetzt).
nein abw.ro-region p.txt 'var r: int64 region ROM;
fn main(): int64 { return 0; }' "konstanten Anfangswert"
nein abw.region-voll p.txt 'var r: int64 region KLEIN := 1; @redundant var s: int64 region KLEIN := 2;
fn main(): int64 { return 0; }' "kein Platz"
lauf abw.region-passt p.txt "" 'import src.std.io;
var a1: int64 region KLEIN := 1; var a2: int64 region KLEIN := 2;
fn main(): int64 { PrintLn(a1 + a2); return 0; }' "3"
nein abw.unbekannte-region p.txt 'var r: int64 region NIRGENDS := 1;
fn main(): int64 { return 0; }' "unbekannte Region"
nein abw.ohne-profil "" 'var r: int64 region SRAM := 1;
fn main(): int64 { return 0; }' "ohne Zielprofil"
nein abw.array p.txt 'var r: array<int64> region SRAM;
fn main(): int64 { return 0; }' "nur ganzzahlige Typen"
nein abw.lokale-region p.txt 'fn f(k: int64): int64 { var x: int64 region SRAM := 1; if (k > 0) { return f(k - 1); } return x; }
fn main(): int64 { return f(1); }' "zweites Mal"
nein abw.quelle-nach-move p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return x; }' "nach dem move ungueltig"
nein abw.quelle-zuweisung-nach-move p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; x := 2; return 0; }' "nach dem move ungueltig"
lauf abw.quelle-vorher-benutzt p.txt "" 'import src.std.io;
var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 5; PrintLn(x + 1); move x to g; PrintLn(g); return 0; }' "6 5"
nein abw.ziel-ohne-region p.txt 'var g: int64 := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return 0; }' 'mit .region NAME.'
nein abw.typ-verschieden p.txt 'var g: int32 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return 0; }' "denselben ausdruecklich"
nein abw.adresse-der-quelle p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; var p: int64 := @x; move x to g; return 0; }' "mit @ angesprochen"
nein abw.ziel-verdeckt p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var g: int64 := 0; var x: int64 := 1; move x to g; return 0; }' "verdeckt"

# Profil: jede Fehlform laut.
profil_nein() {
  printf '%s\n' "$2" > "$TMP/bad.txt"
  printf 'fn main(): int64 { return 0; }\n' > "$TMP/pn.lyx"
  if "$LYXC" --std-path="$ROOT" --target=linux --speicherprofil="$TMP/bad.txt" "$TMP/pn.lyx" -o "$TMP/pn" >"$TMP/pn.err" 2>&1; then no "$1" "ohne Fehler"; return; fi
  grep -q -- "$3" "$TMP/pn.err" && ok "$1" || no "$1" "keine Meldung '$3': $(grep -h error "$TMP/pn.err" | head -1)"
}
profil_nein profil.unbekannte-anweisung 'region A size=8
bank B size=8' "unbekannte Anweisung"
profil_nein profil.name-doppelt 'region A size=8
region A size=16' "Name doppelt"
profil_nein profil.size-fehlt 'region A' "region: erwartet"
profil_nein profil.size-null 'region A size=0' "size muss"
profil_nein profil.fault-unbekannt 'fault weich' 'nur .flag. oder .hard.'
profil_nein profil.handler-und-hart 'handler=f
fault hard' "schliessen sich aus"
profil_nein profil.handler-name 'handler=9x' "handler: ungueltiger Name"
profil_nein profil.handler-doppelt 'handler=a
handler=b' "handler: doppelt"
profil_nein profil.base-nur-32bit 'region A size=8 base=4096' "nur auf arm-cm und xtensa"
# Profil nicht vorhanden: laut.
printf 'fn main(): int64 { return 0; }\n' > "$TMP/pn2.lyx"
if "$LYXC" --std-path="$ROOT" --target=linux --speicherprofil="$TMP/gibt-es-nicht.txt" "$TMP/pn2.lyx" -o "$TMP/pn2" >"$TMP/pn2.err" 2>&1; then no profil.nicht-lesbar "ohne Fehler"
else grep -q "nicht lesbar" "$TMP/pn2.err" && ok profil.nicht-lesbar || no profil.nicht-lesbar "keine Meldung"; fi

# #3879: move in Zweig und Schleife, Quelle tiefer deklariert -- erlaubt, solange die
# Quelle danach auf keinem Weg mehr genannt wird; daneben jeweils der Gegenfall.
H='import src.std.io;
var g: int64 region SRAM := 1;'
lauf fluss.zweig p.txt "" "$H
fn main(): int64 { var x: int64 := 1; if (x == 1) { move x to g; } PrintLn(g); return 0; }" "1"
lauf fluss.anderer-zweig p.txt "" "$H
fn main(): int64 { var x: int64 := 3; if (x == 1) { move x to g; } else { PrintLn(x + 1); move x to g; } PrintLn(g); return 0; }" "4 3"
nein fluss.zweig-danach p.txt "$H
fn main(): int64 { var x: int64 := 1; if (x == 1) { if (x == 1) { move x to g; } } return x; }" "nach dem move ungueltig"
lauf fluss.schleife p.txt "" "$H
fn main(): int64 { var i: int64 := 0; while (i < 3) { var x: int64 := i + 5; if (i == 1) { move x to g; } i := i + 1; } PrintLn(g); return 0; }" "6"
lauf fluss.for p.txt "" "$H
fn main(): int64 { for i := 0 to 2 do { var x: int64 := i + 5; move x to g; } PrintLn(g); return 0; }" "7"
nein fluss.schleife-quelle-aussen p.txt "$H
fn main(): int64 { var x: int64 := 1; var i: int64 := 0; while (i < 2) { move x to g; i := i + 1; } return 0; }" "in einer Schleife"
nein fluss.schleife-parameter p.txt "$H
fn f(x: int64) { var i: int64 := 0; while (i < 2) { move x to g; i := i + 1; } }
fn main(): int64 { f(1); return 0; }" "in einer Schleife"
nein fluss.schleife-ohne-init p.txt "$H
fn main(): int64 { var i: int64 := 0; while (i < 3) { var x: int64; x := x + 1; move x to g; i := i + 1; } return 0; }" "braucht dort einen Anfangswert"
nein fluss.defer p.txt "$H
fn main(): int64 { var x: int64 := 1; defer PrintLn(x); move x to g; return 0; }" "nach dem move ungueltig"
nein fluss.abschluss p.txt "$H
fn main(): int64 { var x: int64 := 1; var f := fn(): int64 { return x; }; move x to g; return f(); }" "nach dem move ungueltig"
nein fluss.try p.txt "$H
fn main(): int64 { var x: int64 := 1; try { move x to g; } catch (e: int64) { PrintLn(x); } return 0; }" "nur als Anweisung in einem Block"

# Quelle global: nur main, nicht pub, sonst nirgends genannt.
lauf global.ok p.txt "" "$H
var q: int64 := 7;
fn main(): int64 { move q to g; PrintLn(g); return 0; }" "7"
G="eine Modulvariable nur"
nein global.danach p.txt "$H
var q: int64 := 7;
fn main(): int64 { move q to g; return q; }" "nach dem move ungueltig"
nein global.andere-fn p.txt "$H
var q: int64 := 7;
fn l(): int64 { return q; }
fn main(): int64 { move q to g; return l(); }" "$G"
nein global.nicht-main p.txt "$H
var q: int64 := 7;
fn f() { move q to g; }
fn main(): int64 { f(); return 0; }" "$G"
nein global.pub p.txt "$H
pub var q: int64 := 7;
fn main(): int64 { move q to g; return 0; }" "$G"
nein global.rekursion p.txt "$H
var q: int64 := 7;
var n: int64 := 0;
fn main(): int64 { move q to g; n := n + 1; if (n < 2) { main(); } return 0; }" "$G"
nein global.initverweis p.txt "$H
var q: int64 := 7;
var r: int64 := q;
fn main(): int64 { move q to g; return 0; }" "$G"

# Gleitkomma: Wert, Bitmuster in allen drei TMR-Zellen, 0 Abweichungen auch bei NaN.
lauf gleit.f64-f32 p.txt "" 'import src.std.io;
var g: f64 region SRAM := 1.5;
var k: f32 region SRAM := 1.5;
var n: f64 region SRAM := 1.5;
@redundant var t: f64 region SRAM := 1.5;
fn main(): int64 {
  var x: f64 := 0.0 - 2.25; move x to g;
  var y: f32 := 2.25; move y to k;
  var zz: f64 := 0.0; var q: f64 := zz / zz; move q to n;
  var w: f64 := 2.5; move w to t;
  PrintLn((g * 4.0) as int64);
  PrintLn((k * 4.0) as int64);
  PrintLn(peek64(@t) == peek64(@t + 8192));
  PrintLn(MoveFehler());
  return 0;
}' "-9 9 true 0"

# #3879 LF-05: handler=NAME -- der Aufruf faellt genau bei Abweichung, der Zaehler laeuft mit.
printf 'region SRAM size=32768\nhandler=fehler\n' > "$TMP/hd.txt"
Q_HAND='import src.std.io;
var g: int64 region SRAM := 1;
var rufe: int64 := 0;
fn fehler() { rufe := rufe + 1; }
fn main(): int64 {
  var lebt: int64 := 1000;
  var i: int64 := 0;
  while (i < 3) { var t: int64 := i + 10; move t to g; i := i + 1; }
  PrintLn(rufe);
  PrintLn(MoveFehler());
  PrintLn(g);
  PrintLn(lebt + i);
  return 0;
}'
lauf handler.ohne-abweichung hd.txt "" "$Q_HAND" "0 0 12 1003"
lauf handler.gerufen hd.txt "--move-fault" "$Q_HAND" "3 3 13 1003"
Q_M='var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return 0; }'
nein handler.fehlt hd.txt "$Q_M" "undefined function"
nein handler.mit-parameter hd.txt "fn fehler(a: int64) {}
$Q_M" "Argument-Anzahl"

# #3879: IR-Ziele. Erwartung = x86-Lauf derselben Quelle (dort von Hand gemessen).
Q_IR='import src.std.io;
var g: int64 region SRAM := 1;
var dazwischen: int64 := 9;
var g2: int64 region SRAM := 2;
var h: int64 region KLEIN := 3;
var normal: int64 := 4;
fn setze(w: int64): int64 { move w to g; return 0; }
fn zahl(v: int64) { PrintInt(v); PrintStr(" "c); }
fn main(): int64 {
  var x: int64 := 42; move x to g;
  var y: int64 := 77; move y to g2;
  zahl(g); zahl(g2); zahl(h);
  zahl(@g & 4095); zahl(@g2 - @g); zahl(@h & 4095);
  if ((@normal - @g) < 0 || (@normal - @g) >= 32768) { zahl(1); }
  zahl(MoveFehler());
  setze(5);
  zahl(g); zahl(dazwischen + normal);
  return 0;
}'
W_OHNE="42 77 3 0 8 0 1 0 5 13 "
W_HOOK="43 76 3 0 8 0 1 2 4 13 "
printf '%s\n' "$Q_IR" > "$TMP/irq.lyx"
sed -n '/^cat > "\$TMP\/wirt.mjs"/,/^EOF/p' "$ROOT/tests/wasm32_2121_test.sh" | sed '1d;$d' > "$TMP/wirt.mjs"
NODE="$(command -v node || command -v nodejs)"
# ir NAME ZIEL LAEUFER...
ir() {
  local name="$1" ziel="$2"; shift 2
  if ! command -v "${1:-fehlt}" >/dev/null 2>&1; then echo "SKIP $name: kein Laeufer"; return; fi
  for m in "" --move-fault; do
    local soll="$W_OHNE"; [ -n "$m" ] && soll="$W_HOOK"
    if ! "$LYXC" --std-path="$ROOT" --target="$ziel" --speicherprofil="$TMP/p.txt" $m "$TMP/irq.lyx" -o "$TMP/irq" >"$TMP/irq.err" 2>&1; then
      no "$name$m" "uebersetzt nicht: $(grep -h error "$TMP/irq.err" | head -1)"; continue
    fi
    got="$("$@" "$TMP/irq" ${LAUF_ARG:-} 2>/dev/null)"
    [ "$got" = "$soll" ] && ok "$name$m" || no "$name$m" "got='$got' want='$soll'"
  done
}
ir ir.x86 linux env
ir ir.arm64 linux-arm64 "${QEMU_ARM64:-qemu-fehlt}"
ir ir.riscv64 linux-riscv64 "${QEMU_RISCV64:-qemu-fehlt}"
if [ -n "$NODE" ]; then
  wasm_lauf() { "$NODE" "$TMP/wirt.mjs" "$1" main; }
  ir ir.wasm32 wasm32 wasm_lauf
else echo "SKIP ir.wasm32: kein node"; fi

# lyxos: lokaler LBF-Lader, nur Ganzzahl und Rueckgabewert. Der Datenblock beginnt dort
# nicht auf einer Seite, darum Abstaende statt `& 4095`.
printf 'var g: int64 region SRAM := 1;\nvar g2: int64 region SRAM := 2;\nfn main(): int64 { var x: int64 := 40; move x to g; return g + g2 + MoveFehler() * 100 + (@g2 - @g) - 8; }\n' > "$TMP/lx.lyx"
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/lx.lbf"c); return 111; }\n' "$TMP" > "$TMP/lr.lyx"
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/lr.lyx" -o "$TMP/lr" >"$TMP/lr.err" 2>&1 )
for m in "" --move-fault; do
  soll=42; [ -n "$m" ] && soll=143
  "$LYXC" --std-path="$ROOT" --target=lyxos --speicherprofil="$TMP/p.txt" $m "$TMP/lx.lyx" -o "$TMP/lx.lbf" >"$TMP/lx.err" 2>&1
  ( ulimit -c 0; timeout 20 "$TMP/lr" >/dev/null 2>&1 ) 2>/dev/null; rc=$?
  [ "$rc" = "$soll" ] && ok "ir.lyxos$m" || no "ir.lyxos$m" "rc=$rc want $soll"
done

# `fault hard` auf dem IR-Weg: Abbruch (Exit 1), ohne Hook ruhig.
if [ -n "$QEMU_ARM64" ]; then
  for m in "" --move-fault; do
    soll=0; [ -n "$m" ] && soll=1
    "$LYXC" --std-path="$ROOT" --target=linux-arm64 --speicherprofil="$TMP/ph.txt" $m "$TMP/irq.lyx" -o "$TMP/irh" >"$TMP/irh.err" 2>&1
    "$QEMU_ARM64" "$TMP/irh" >/dev/null 2>&1; rc=$?
    [ "$rc" = "$soll" ] && ok "ir.hart$m" || no "ir.hart$m" "rc=$rc want $soll"
  done
fi

# Ruecklesen am Erzeugnis, OHNE Testhook (der Hook allein beweist keinen echten Lesezugriff):
# mit `fault hard` (kein Zaehler) ist das Ruecklesen der EINZIGE Zugriff der Art
# `ldr x0,[x9]` (arm64) bzw. `ld t0,0(t2)` (riscv64); ohne `move` gibt es keinen.
printf 'var g: int64 region SRAM := 1;\nfn main(): int64 { var x: int64 := 42; move x to g; return 0; }\n' > "$TMP/rb.lyx"
printf 'var g: int64 region SRAM := 1;\nfn main(): int64 { var x: int64 := 42; g := x; return 0; }\n' > "$TMP/rbn.lyx"
for z in "linux-arm64 200140f9" "linux-riscv64 83b20300"; do
  set -- $z
  for o in -O0 -O2 -O3; do
    n=""
    for f in rb rbn; do
      "$LYXC" --std-path="$ROOT" --target="$1" --speicherprofil="$TMP/ph.txt" $o "$TMP/$f.lyx" -o "$TMP/$f.bin" >"$TMP/rb.err" 2>&1
      n="$n$(python3 -c 'import sys; d=open(sys.argv[1],"rb").read(); w=bytes.fromhex(sys.argv[2]); print(sum(1 for i in range(len(d)-3) if d[i:i+4]==w))' "$TMP/$f.bin" "$2") "
    done
    [ "$n" = "1 0 " ] && ok "ir.ruecklesen.$1$o" || no "ir.ruecklesen.$1$o" "Zahl mit/ohne move='$n' want='1 0'"
  done
done

# @redundant in einer Region: drei Zellen im Abstand 4096, Ueberstimmen, Heilen, Hook.
Q_TMR='import src.std.io;
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
fn zahl(v: int64) { PrintInt(v); PrintStr(" "c); }
fn main(): int64 {
  zahl(t);
  var y: int64 := 77; move y to t;
  zahl(@t - @g);
  zahl(peek64(@t)); zahl(peek64(@t + 4096)); zahl(peek64(@t + 8192));
  zahl(MoveFehler());
  poke64(@t + 4096, 5);
  zahl(t); zahl(peek64(@t + 4096));
  t := 9; zahl(peek64(@t + 8192));
  zahl(is_tmr(t)); zahl(is_tmr(g));
  return 0;
}'
printf '%s\n' "$Q_TMR" > "$TMP/tmr.lyx"
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  command -v "$2" >/dev/null 2>&1 || { echo "SKIP ir.tmr.$1"; continue; }
  for m in "" --move-fault; do
    f=0; b=77; [ -n "$m" ] && { f=1; b=76; }   # Hook verfaelscht Kopie B
    "$LYXC" --std-path="$ROOT" --target="$1" --speicherprofil="$TMP/p.txt" $m "$TMP/tmr.lyx" -o "$TMP/tmr" >"$TMP/tmr.err" 2>&1
    got="$("$2" "$TMP/tmr" 2>/dev/null)"; soll="2 8 77 $b 77 $f 77 77 9 1 0 "
    [ "$got" = "$soll" ] && ok "ir.tmr.$1$m" || no "ir.tmr.$1$m" "got='$got' want='$soll' $(grep -h error "$TMP/tmr.err" | head -1)"
  done
done
# #4021: dasselbe auf wasm32 (node) und lyxos (LBF-Lader, Rueckgabewert 72+10+8=90; mit Hook 140).
if [ -n "$NODE" ]; then
  for m in "" --move-fault; do
    f=0; b=77; [ -n "$m" ] && { f=1; b=76; }
    "$LYXC" --std-path="$ROOT" --target=wasm32 --speicherprofil="$TMP/p.txt" $m "$TMP/tmr.lyx" -o "$TMP/tmr" >"$TMP/tmr.err" 2>&1
    got="$("$NODE" "$TMP/wirt.mjs" "$TMP/tmr" main 2>/dev/null)"; soll="2 8 77 $b 77 $f 77 77 9 1 0 "
    [ "$got" = "$soll" ] && ok "ir.tmr.wasm32$m" || no "ir.tmr.wasm32$m" "got='$got' want='$soll'"
  done
fi
printf 'var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
fn lok(): int64 { @redundant var k: int64 := 10; poke64(@k, 99); return k; }
fn main(): int64 {
  var s: int64 := t;
  var y: int64 := 70; move y to t;
  s := s + MoveFehler() * 50;
  poke64(@t + 4096, 5);
  s := s + t;
  if (peek64(@t + 4096) != 70) { return 1; }
  return s + lok() + (@t - @g);
}\n' > "$TMP/lx.lyx"
for m in "" --move-fault; do
  soll=90; [ -n "$m" ] && soll=140
  "$LYXC" --std-path="$ROOT" --target=lyxos --speicherprofil="$TMP/p.txt" $m "$TMP/lx.lyx" -o "$TMP/lx.lbf" >"$TMP/lx.err" 2>&1
  ( ulimit -c 0; timeout 20 "$TMP/lr" >/dev/null 2>&1 ) 2>/dev/null; rc=$?
  [ "$rc" = "$soll" ] && ok "ir.tmr.lyxos$m" || no "ir.tmr.lyxos$m" "rc=$rc want $soll"
done

# EIN Block je Region auch ueber Units: Abstand unter 4096, und die Belegung zaehlt gemeinsam.
printf 'unit ra2908;\nvar u: int64 region KLEIN := 5;\npub fn wo(): int64 { return @u; }\n' > "$TMP/ra2908.lyx"
printf 'import ra2908;\nimport src.std.io;\nvar w: int64 region KLEIN := 1;\nfn main(): int64 { var d: int64 := @w - wo(); PrintLn(d == 8 || d == 0 - 8); return 0; }\n' > "$TMP/mo.lyx"
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}"; do
  set -- $z
  "$LYXC" --std-path="$ROOT" -I "$TMP" --target="$1" --speicherprofil="$TMP/p.txt" "$TMP/mo.lyx" -o "$TMP/mo" >"$TMP/mo.err" 2>&1
  got="$("$2" "$TMP/mo" 2>/dev/null)"
  [ "$got" = "true" ] && ok "ir.ein-block-ueber-units.$1" || no "ir.ein-block-ueber-units.$1" "got='$got'"
done

# Die sema-Regeln gelten auch in importierten Units.
# unit_nein NAME DEKLARATION RUMPF MELDUNG
unit_nein() {
  printf 'unit ru4;\n%s\npub fn hole(): int64 { %s }\n' "$2" "$3" > "$TMP/ru4.lyx"
  printf 'import ru4;\nfn main(): int64 { return hole(); }\n' > "$TMP/m4.lyx"
  if "$LYXC" --std-path="$ROOT" -I "$TMP" --target=linux --speicherprofil="$TMP/p.txt" "$TMP/m4.lyx" -o "$TMP/m4" >"$TMP/m4.err" 2>&1; then no "$1" "ohne Fehler"
  else grep -q -- "$4" "$TMP/m4.err" && ok "$1" || no "$1" "keine Meldung '$4': $(grep -h error "$TMP/m4.err" | head -1)"; fi
}
unit_nein unit.quelle-nach-move 'var g: int64 region SRAM := 1;' 'var x: int64 := 2; move x to g; return x;' "nach dem move ungueltig"
unit_nein unit.ro 'var g: int64 region ROM := 3;' 'g := 1; return g;' "schreibgeschuetzt (ro)"
unit_nein unit.array 'var g: array<int64> region SRAM;' 'return 0;' "nur ganzzahlige Typen"
unit_nein unit.typ 'var g: int32 region SRAM := 1;' 'var x: int64 := 2; move x to g; return g;' "denselben ausdruecklich"

# Nicht umgesetzte Ziele: laut abgewiesen.
# abg NAME ZIEL QUELLE MELDUNG
abg() {
  printf '%s\n' "$3" > "$TMP/ir.lyx"
  if "$LYXC" --std-path="$ROOT" -I "$TMP" --target="$2" --speicherprofil="$TMP/p.txt" "$TMP/ir.lyx" -o "$TMP/ir" >"$TMP/ir.err" 2>&1; then no "$1" "ohne Fehler"
  else grep -q -- "$4" "$TMP/ir.err" && ok "$1" || no "$1" "keine Meldung '$4': $(grep -h error "$TMP/ir.err" | head -1)"; fi
}
abg ir.ziel-abgewiesen macos-arm64 'var g: int64 region SRAM := 1;
fn main(): int64 { return g; }' "auf diesem Ziel nicht umgesetzt"
printf 'unit ru2908;\nvar u: int64 region SRAM := 5;\npub fn hole(): int64 { return u; }\n' > "$TMP/ru2908.lyx"
abg ir.ziel-import-abgewiesen macos-arm64 'import ru2908;
fn main(): int64 { return hole(); }' "auf diesem Ziel nicht umgesetzt"

echo "speicherregionen_2908: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
