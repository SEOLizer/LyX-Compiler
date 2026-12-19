#!/usr/bin/env bash
# tests/alias_import_3584_test.sh -- #3584: Array-Alias (`pub type T = int64[3]`) aus einer
# IMPORTIERTEN Unit verhaelt sich wie ein lokaler Alias. Vorher: x86-64 len() still 0 bzw.
# "Zuweisung an ein Element eines Ausdrucks ohne Elementtyp", arm64 "unbekannter Name im
# Aufruf: len". Geprueft wird der WERT auf x86-64, arm64 und riscv64 (unter qemu), und zwar
# einmal aus dem Quelltext und einmal aus einer .lyu (--compile-unit --with-objcode je Ziel).
# Dazu: eine eigene Deklaration gleichen Namens gewinnt, ein nicht-pub Alias bleibt unsichtbar,
# und ein Alias auf den Alias einer zweiten Unit.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
mkdir -p "$TMP/src" "$TMP/leer"

cat > "$TMP/src/al.lyx" <<'LYX'
unit al;
pub type T = int64[3];
pub type F2 = [3]int64;
pub type D = array<int64>;
type Hidden = int64[2];
pub fn Len(): int64 { var t: T; return len(t); }
pub fn Sum(p: T): int64 { return p[0] + p[2]; }
pub fn Hid(): int64 { var h: Hidden; h[1] := 8; return len(h) * 10 + h[1]; }
LYX
cat > "$TMP/src/al4.lyx" <<'LYX'
unit al4;
import al;
pub type H = T;
pub type H2 = F2;
LYX
cat > "$TMP/base.lyx" <<'LYX'
import al;
type S = struct { a: T; };
fn first(p: T): int64 { return p[1]; }
fn main(): int64 {
  var t: T; t[0] := 5; t[2] := 6;
  PrintLn(StrFromInt(len(t))); PrintLn(StrFromInt(Sum(t))); PrintLn(StrFromInt(Len()));
  var s: S; s.a[1] := 4; PrintLn(StrFromInt(s.a[1] + len(s.a)));
  var f: F2; f[2] := 9; PrintLn(StrFromInt(len(f) + f[2]));
  var d: D; push(d, 7); push(d, 8); PrintLn(StrFromInt(len(d) * 100 + d[1]));
  PrintLn(StrFromInt(first(t)));
  PrintLn(StrFromInt(Hid()));
  return 0;
}
LYX
cat > "$TMP/kette.lyx" <<'LYX'
import al4;
fn main(): int64 {
  var h: H; h[0] := 2; h[2] := 3;
  PrintLn(StrFromInt(len(h) * 10 + h[0] + h[2]));
  var g: H2; g[1] := 4; PrintLn(StrFromInt(len(g) * 10 + g[1]));
  return 0;
}
LYX
cat > "$TMP/schatten.lyx" <<'LYX'
import al;
type T = struct { x: int64; };
fn main(): int64 {
  var t: T; t.x := 42;
  PrintLn(StrFromInt(t.x));
  PrintLn(StrFromInt(Len()));
  return 0;
}
LYX
cat > "$TMP/privat.lyx" <<'LYX'
import al;
fn main(): int64 {
  var h: Hidden; h[0] := 1;
  PrintLn(StrFromInt(len(h)));
  return 0;
}
LYX

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Erwartete Ausgaben (Werte von Hand gerechnet)
ERW_BASE="3 11 3 7 12 208 0 28"
ERW_KETTE="35 34"
ERW_SCHATTEN="42 3"

for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  D="$TMP/$z"; mkdir -p "$D/lyu"
  # .lyu je Ziel: al zuerst, dann al4 (importiert al).
  ( cd "$D/lyu" && "$LYXC" --std-path="$TMP/src" $opt --compile-unit --with-objcode "$TMP/src/al.lyx" -o "$D/lyu/al.lyu" ) >"$D/lyu_al.log" 2>&1
  ( cd "$D/lyu" && "$LYXC" --std-path="$TMP/src" $opt --compile-unit --with-objcode "$TMP/src/al4.lyx" -o "$D/lyu/al4.lyu" ) >"$D/lyu_al4.log" 2>&1
  for quelle in src lyu; do
    for m in base kette schatten; do
      case "$m" in base) erw="$ERW_BASE";; kette) erw="$ERW_KETTE";; schatten) erw="$ERW_SCHATTEN";; esac
      if [ "$quelle" = src ]; then imp=(--std-path="$TMP/src"); else imp=(-I "$D/lyu" --std-path="$TMP/leer"); fi
      if (cd "$D" && timeout 200 "$LYXC" "${imp[@]}" $opt "$TMP/$m.lyx" -o "$D/$m.$quelle" >"$D/$m.$quelle.log" 2>&1); then
        got=$( cd "$D" && timeout 60 $q "$D/$m.$quelle" 2>&1 | tr '\n' ' ' ); got="${got% }"
        [ "$got" = "$erw" ] && ok "$z $quelle $m: $got" || no "$z $quelle $m" "'$got' erwartet '$erw'"
      else
        no "$z $quelle $m" "uebersetzt nicht: $(grep -m1 -iE 'error' "$D/$m.$quelle.log")"
      fi
    done
  done
done

# Sichtbarkeit: ein nicht-pub Alias der Unit ist nicht zu nennen. Gemessen wird die Ablehnung
# am Erzeugnis (kein Binaerprogramm) und ihr Wortlaut; x86-64 genuegt, die Pruefung ist sema.
if (cd "$TMP" && timeout 200 "$LYXC" --std-path="$TMP/src" "$TMP/privat.lyx" -o "$TMP/privat.bin" >"$TMP/privat.log" 2>&1); then
  no "nicht-pub Alias" "uebersetzt, obwohl Hidden nicht pub ist"
elif grep -q "nicht pub" "$TMP/privat.log"; then
  ok "nicht-pub Alias abgewiesen"
else
  no "nicht-pub Alias" "abgewiesen, aber ohne Meldung 'nicht pub': $(grep -m1 -i error "$TMP/privat.log")"
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
