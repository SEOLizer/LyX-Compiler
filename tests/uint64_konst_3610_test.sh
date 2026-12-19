#!/usr/bin/env bash
# tests/uint64_konst_3610_test.sh -- #3610: uint64-Art geht nicht verloren.
#
# Vorher: `var x := BIG` (BIG uint64) war ein int64-Local, `x >> 1` also
# arithmetisch (-1). Ueber .lyu war die Konstante ganz int64: `BIG >> 1` = -1,
# `HALB >> 1` = -4611686018427387904 -- auf allen Zielen.
#
# Gemessen wird der WERT des Shifts am Erzeugnis. Der Gegenfall liegt dabei:
# eine int64-Konstante mit Vorzeichen (SIG) muss weiter arithmetisch schieben.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

# Lokal: Startwert ohne Typangabe -- Konstante, Cast, Kopie, Arithmetik, Aufruf,
# Feld; plus Gegenprobe int64 (arithmetisch).
cat > "$TMP/lokal.lyx" <<'LYX'
con HALB: uint64 := 9223372036854775808;
con SIG: int64 := -8;
type P = struct { u: uint64; };
fn fu(): uint64 { return HALB; }
fn main(): int64 {
  var a := HALB;
  var b := HALB as uint64;
  var c := HALB;
  var d := c;
  var s := SIG;
  var e := HALB + 0;
  var g := fu();
  var q: P;
  q.u := HALB;
  var w := q.u;
  var t := SIG + 0;
  PrintLn(StrFromInt(a >> 1)); PrintLn(StrFromInt(b >> 1)); PrintLn(StrFromInt(d >> 1));
  PrintLn(StrFromInt(s >> 1)); PrintLn(StrFromInt(e >> 1)); PrintLn(StrFromInt(g >> 1));
  PrintLn(StrFromInt(w >> 1)); PrintLn(StrFromInt(t >> 1));
  return 0;
}
LYX
ERW_LOKAL="4611686018427387904 4611686018427387904 4611686018427387904 -4 4611686018427387904 4611686018427387904 4611686018427387904 -4"

# Importiert: BIG/HALB2 aus der Quelle und aus der .lyu (je Ziel uebersetzt).
cat > "$TMP/big.lyx" <<'LYX'
pub con BIG: uint64 := 18446744073709551615;
pub con HALB2: uint64 := 9223372036854775808;
LYX
cat > "$TMP/imp.lyx" <<'LYX'
import big;
fn main(): int64 {
  var x := BIG;
  PrintLn(StrFromInt(BIG >> 1));
  PrintLn(StrFromInt(x >> 1));
  PrintLn(StrFromInt(HALB2 >> 1));
  var h: uint64 := HALB2;
  PrintLn(StrFromInt(h >> 1));
  return 0;
}
LYX
ERW_IMP="9223372036854775807 9223372036854775807 4611686018427387904 4611686018427387904"

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  D="$TMP/$z"; mkdir -p "$D"

  # 1) lokal
  cp "$TMP/lokal.lyx" "$D/p.lyx"
  if (cd "$D" && timeout 200 "$LYXC" --std-path="$ROOT" $opt p.lyx -o lokal >log.l 2>&1); then
    got=$( cd "$D" && timeout 60 $q ./lokal 2>&1 | tr '\n' ' '); got="${got% }"
    [ "$got" = "$ERW_LOKAL" ] && ok "$z lokal: $got" || no "$z lokal" "'$got' erwartet '$ERW_LOKAL'"
  else
    no "$z lokal" "uebersetzt nicht: $(grep -m1 -i 'error' "$D/log.l")"
  fi

  # 2) importiert aus der Quelle
  cp "$TMP/big.lyx" "$TMP/imp.lyx" "$D/"
  if (cd "$D" && timeout 200 "$LYXC" --std-path="$ROOT" $opt imp.lyx -o imp_src >log.s 2>&1); then
    got=$( cd "$D" && timeout 60 $q ./imp_src 2>&1 | tr '\n' ' '); got="${got% }"
    [ "$got" = "$ERW_IMP" ] && ok "$z Quelle: $got" || no "$z Quelle" "'$got' erwartet '$ERW_IMP'"
  else
    no "$z Quelle" "uebersetzt nicht: $(grep -m1 -i 'error' "$D/log.s")"
  fi

  # 3) importiert aus der .lyu (Quelle entfernt; nur Konstanten, ohne Objektcode)
  mkdir -p "$D/lyu"; cp "$TMP/big.lyx" "$D/lyu/big.lyx"
  if (cd "$D/lyu" && timeout 200 "$LYXC" --compile-unit $opt big.lyx -o big.lyu --std-path="$ROOT" >cu.log 2>&1) \
     && rm -f "$D/lyu/big.lyx" && cp "$TMP/imp.lyx" "$D/lyu/" \
     && (cd "$D/lyu" && timeout 200 "$LYXC" --std-path="$ROOT" $opt imp.lyx -o imp_lyu >log.y 2>&1); then
    got=$( cd "$D/lyu" && timeout 60 $q ./imp_lyu 2>&1 | tr '\n' ' '); got="${got% }"
    [ "$got" = "$ERW_IMP" ] && ok "$z .lyu: $got" || no "$z .lyu" "'$got' erwartet '$ERW_IMP'"
  else
    no "$z .lyu" "uebersetzt nicht: $(grep -m1 -i 'error' "$D/lyu/log.y" "$D/lyu/cu.log" 2>/dev/null | head -1)"
  fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
