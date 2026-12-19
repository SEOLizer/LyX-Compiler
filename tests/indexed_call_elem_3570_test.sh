#!/bin/bash
# #3570: `tabelle[i](args)` ist seit #1505 ein Aufruf ueber den berechneten
# Zeiger. Ist der Elementtyp des Arrays bestimmbar und KEIN Funktionstyp
# (Ganzzahl, Gleitkomma, bool, pchar, Array, Struct), wurde der Aufruf trotzdem
# uebersetzt und rechnete mit dem Wert als Adresse. Jetzt weist sema ihn mit
# Meldung und Zeile ab.
#
# Gemessen wird die WIRKUNG: rc 1, die Meldung in der richtigen Zeile, kein
# Erzeugnis. Gegenproben: Arrays mit Funktionstyp (Alias und Inline-Form) laufen
# weiter und liefern ihren Wert.

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# abweisen NAME ZEILE: Quelle von stdin; rc 1, Meldung mit Zeile ZEILE, kein Erzeugnis.
abweisen() {
  local name="$1" zeile="$2"
  cat > "$TMP/$name.lyx"
  rm -f "$TMP/$name"
  $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1
  local rc=$?
  if [ "$rc" = 1 ] && grep -q "kein Funktionszeiger" "$TMP/$name.log" \
     && grep -q "line $zeile)" "$TMP/$name.log" && [ ! -e "$TMP/$name" ]; then
    ok "$name: abgewiesen in Zeile $zeile"
  else
    no "$name: rc=$rc, Meldung/Zeile $zeile fehlt: $(grep -m1 -i error "$TMP/$name.log")"
  fi
}

# lauf NAME ERWARTET: Quelle von stdin, uebersetzen, Rueckgabewert pruefen.
lauf() {
  local name="$1" erwartet="$2"
  cat > "$TMP/$name.lyx"
  if ! $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1; then
    no "$name: uebersetzt nicht: $(grep -m1 -i error "$TMP/$name.log")"
    return
  fi
  "$TMP/$name"; local rc=$?
  if [ "$rc" = "$erwartet" ]; then ok "$name: Rueckgabewert $rc"
  else no "$name: Rueckgabewert $rc statt $erwartet"; fi
}

abweisen ganzzahl 4 <<'LYXEOF'
fn g(a: int64): int64 { return a + 1; }
fn main(): int64 {
  var h: int64[1]; h[0] := g as int64;
  return h[0](1);
}
LYXEOF

abweisen gleitkomma 3 <<'LYXEOF'
fn main(): int64 {
  var f: [2]f64;
  return f[0](1);
}
LYXEOF

abweisen bool_element 3 <<'LYXEOF'
fn main(): int64 {
  var b: [2]bool;
  var x: int64 := b[1](2);
  return x;
}
LYXEOF

abweisen struct_element 4 <<'LYXEOF'
type S = struct { v: int64; }
fn main(): int64 {
  var s: [2]S;
  return s[0](1);
}
LYXEOF

lauf gegen_alias_fn 42 <<'LYXEOF'
type H = fn(int64): int64;
fn g(a: int64): int64 { return a + 1; }
fn main(): int64 {
  var arr: [2]H; arr[0] := g; return arr[0](41);
}
LYXEOF

lauf gegen_inline_fn 42 <<'LYXEOF'
fn g(a: int64): int64 { return a + 1; }
fn main(): int64 {
  var arr: [2]fn(int64): int64; arr[0] := g; return arr[0](41);
}
LYXEOF

echo "indizierter_aufruf_3570: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
