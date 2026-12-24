#!/usr/bin/env bash
# tests/x86_datenfluss_4029_test.sh -- #4029: x86 faltet Bedingungen auch ueber
# NEU ZUGEWIESENE int64/bool-Locals (Datenfluss). Gemessen: (1) Wert -O2 = -O0 in
# allen Faellen; (2) am Erzeugnis beide Seiten: fest_* ohne Vergleich (der tote
# Faktor 1000 fehlt), offen_* behaelt ihn.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$T/m.lyx" <<'LYX'
con KON: int64 := 2;
fn fest_neu(x: int64): int64 {
  var m: int64 := 1;
  m := m + 1;
  var r: int64 := 0;
  if (m == 2) { r := x + 1; } else { r := x * 1000; }
  return r;
}
fn fest_beide(x: int64): int64 {
  var m: int64 := 0;
  if (x > 3) { m := 4; } else { m := 2 * 2; }
  var r: int64 := 0;
  if (m == 4) { r := x + 2; } else { r := x * 1000; }
  return r;
}
fn fest_ausstieg(x: int64): int64 {
  var m: int64 := 5;
  if (x > 3) { m := 7; return m * x; }
  var r: int64 := 0;
  if (m == 5) { r := x + 3; } else { r := x * 1000; }
  return r;
}
fn fest_toter_zweig(x: int64): int64 {
  var an: bool := false;
  var m: int64 := 1;
  if (an) { m := 9; }
  var r: int64 := 0;
  if (m == 1) { r := x + 4; } else { r := x * 1000; }
  return r;
}
fn fest_im_rumpf(x: int64): int64 {
  var s: int64 := 0; var i: int64 := 0; var m: int64 := 0;
  while (i < x) {
    m := 3;
    if (m == 3) { s := s + 1; } else { s := s + i * 1000; }
    i := i + 1;
  }
  return s;
}
fn fest_verbund(x: int64): int64 {
  var m: int64 := 10; m += 5; m++; m--;
  var r: int64 := 0;
  if (m == 15) { r := x + 6; } else { r := x * 1000; }
  return r;
}
fn offen_zweig(x: int64): int64 {
  var m: int64 := 1;
  if (x > 3) { m := 2; }
  if (m == 2) { return x + 1; }
  return x * 1000;
}
fn offen_schleife(x: int64): int64 {
  var m: int64 := 0; var i: int64 := 0; var s: int64 := 0;
  while (i < x) {
    if (m == 2) { s := s + 1; } else { s := s + i * 1000; }
    m := 2;
    i := i + 1;
  }
  return s;
}
fn offen_nach_schleife(x: int64): int64 {
  var m: int64 := 1; var i: int64 := 0;
  while (i < x) { m := 2; if (i == 1) { break; } m := 1; i := i + 1; }
  if (m == 1) { return x + 1; }
  return x * 1000;
}
fn offen_for(x: int64): int64 {
  var m: int64 := 1;
  for i := 0 to x do { m := m + 1; }
  if (m == 1) { return x + 1; }
  return x * 1000;
}
fn offen_match(x: int64): int64 {
  var m: int64 := 1;
  switch (x) { case 0: { m := 2; break; } case 5: { m := 3; break; } default: { break; } }
  if (m == 1) { return x + 1; }
  return x * 1000;
}
fn offen_defer_hilf(p: int64): int64 {
  var m: int64 := 1;
  {
    defer { m := 2; }
  }
  if (m == 1) { return 1000 * p; }
  return p + 1;
}
fn offen_adr(x: int64): int64 {
  var m: int64 := 1;
  m := 2;
  var p: int64 := @m;
  poke64(p, x);
  if (m == 2) { return x + 1; }
  return x * 1000;
}
fn offen_name(x: int64): int64 {
  var KON: int64 := x;
  if (KON == 2) { return x + 1; }
  return x * 1000;
}
fn offen_schatten(x: int64): int64 {
  var m: int64 := 1;
  if (x > 3) { var m: int64 := 2; x := x + m; }
  if (m == 1) { return x + 1; }
  return x * 1000;
}
fn offen_param(x: int64, m: int64): int64 {
  var q: int64 := 1;
  if (x > 3) { q := m; }
  if (q == 1) { return x + 1; }
  return x * 1000;
}
fn offen_matcharm(x: int64): int64 {
  var m: int64 := 1;
  var q: int64 := match x { case 1 => { m := 2; 5 } case _ => 7 };
  var r: int64 := 0;
  if (m == 1) { r := x + q; } else { r := x * 1000; }
  return r;
}
// Direktive: ihre Kanten sind keine Knoten (Segfault im Vorlauf).
fn direktive(x: int64): int64 {
  @bounds_check(false);
  var arr: int64[4];
  arr[0] := 10;
  if (arr[0] == 10) { return x + arr[0]; }
  return 1;
}
fn main(): int64 {
  var h: int64 := 0; var x: int64 := 0;
  while (x < 9) {
    h := h * 31 + fest_neu(x) + fest_beide(x) * 3 + fest_ausstieg(x) * 5 + fest_toter_zweig(x) * 7 + fest_im_rumpf(x) * 11 + fest_verbund(x) * 13;
    h := h * 31 + offen_zweig(x) + offen_schleife(x) * 3 + offen_nach_schleife(x) * 5 + offen_for(x) * 7 + offen_match(x) * 11;
    h := h * 31 + offen_defer_hilf(x) + offen_adr(x) * 3 + offen_name(x) * 5 + offen_schatten(x) * 7 + offen_param(x, x - 4) * 11;
    h := h * 31 + offen_matcharm(x);
    h := h * 31 + direktive(x);
    x := x + 1;
  }
  PrintInt(h); PrintLn();
  return 0;
}
LYX

for o in -O0 -O2; do
  (ulimit -v 8000000; "$LYXC" --std-path="$ROOT" $o "$T/m.lyx" -o "$T/x$o" > "$T/log" 2>&1) || no "uebersetzt $o" "$(grep -v '^ ' "$T/log" | tail -3)"
done
soll="$("$T/x-O0")"; ist="$("$T/x-O2")"
[ -n "$soll" ] && [ "$soll" = "$ist" ] && ok "Wert -O2 = -O0 ($ist)" || no "Wert" "-O0 '$soll' -O2 '$ist'"

"$LYXC" --std-path="$ROOT" -O2 --emit=obj "$T/m.lyx" -o "$T/m.o" > "$T/log" 2>&1 || no "obj" "$(tail -3 "$T/log")"
rumpf() { objdump -d --no-show-raw-insn "$T/m.o" | awk -v f="<$1>:" 'index($0,f){p=1;next} /^$/{p=0} p'; }
# Der tote bzw. offene Zweig traegt `* 1000` (imul oder mov $0x3e8).
tausend() { rumpf "$1" | grep -cE '0x3e8'; }
for f in fest_neu fest_beide fest_ausstieg fest_toter_zweig fest_im_rumpf fest_verbund; do
  [ "$(rumpf $f | wc -l)" -gt 0 ] && [ "$(tausend $f)" = 0 ] && ok "$f: toter Zweig weg" || no "$f" "Zweig noch da ($(tausend $f))"
done
for f in offen_zweig offen_schleife offen_nach_schleife offen_for offen_match offen_defer_hilf offen_adr offen_name offen_schatten offen_param offen_matcharm; do
  [ "$(tausend $f)" -gt 0 ] && ok "$f: beide Zweige bleiben" || no "$f" "Zweig weg"
done
echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
