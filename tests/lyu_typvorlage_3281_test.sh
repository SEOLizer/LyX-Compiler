#!/usr/bin/env bash
# tests/lyu_typvorlage_3281_test.sh — #3281: Typvorlagen im .lyu.
#
# Option, Result, Liste und Paar werden zu .lyu vorkompiliert (nicht mehr nur
# Quelle), und ein Programm, das sie aus einem Baum OHNE ihre Quelle importiert,
# uebersetzt UND LAEUFT -- gemessen am Wert, auf x86_64, arm64 und riscv64
# (qemu), gleich dem festen Sollwert und gleich dem Lauf gegen die Quelle.
# Vorher: die .lyu trug die Vorlage nicht; `Paar<int64,int64>` scheiterte mit
# "Feld nicht aufloesbar", `Option<int64>` mit "undefined function".
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/p.lyx" <<'LYX'
import std.liste;
import std.paar;
import std.option;
import std.ergebnis;
type Knoten = class { w: int64; };
fn main(): int64 {
  var l: Liste<int64> := new Liste<int64>();
  l.Init();
  var i: int64 := 0;
  while (i < 10) { l.Add(i * 3); i += 1; }
  l.Setze(2, 77);
  PrintLn(StrFromInt(l.Len()));
  PrintLn(StrFromInt(l.Get(2)));
  var pa: Paar<int64, int64> := new Paar<int64, int64>();
  pa.a := 4; pa.b := 9;
  PrintLn(StrFromInt(pa.a + pa.b));
  var o: Option<int64>;
  o.Some(21);
  PrintLn(StrFromInt(o.Unwrap() * 2));
  var r: Result<int64, int64>;
  r.Err(5);
  PrintLn(StrFromInt(r.UnwrapOr(8) + r.UnwrapFehler()));
  var lk: Liste<Knoten> := new Liste<Knoten>();
  lk.Init();
  var k: Knoten := new Knoten(); k.w := 33; lk.Add(k);
  var g: Knoten := lk.Get(0);
  PrintLn(StrFromInt(g.w));
  return 0;
}
LYX
SOLL="10|77|13|42|13|33|"

for t in linux arm64 riscv; do
  case $t in linux) tg=""; run=();; arm64) tg="--target=arm64"; run=("$QEMU_ARM64");; riscv) tg="--target=riscv64"; run=("$QEMU_RISCV64");; esac
  T="$TMP/$t"; mkdir -p "$T/std"
  for e in "$ROOT"/std/*; do
    case "$(basename "$e")" in option.lyx|ergebnis.lyx|liste.lyx|paar.lyx) ;; *) ln -sfn "$e" "$T/std/$(basename "$e")";; esac
  done
  ln -sfn "$ROOT/src" "$T/src"
  bau=1
  for u in option ergebnis liste paar; do
    "$LYXC" --std-path="$ROOT" $tg --with-objcode --compile-unit "$ROOT/std/$u.lyx" -o "$T/std/$u.lyu" >"$T/b_$u.log" 2>&1 || bau=0
  done
  [ "$bau" = 1 ] && ok "[$t] vier generische Units zu .lyu uebersetzt" || { nok "[$t] .lyu-Bau scheitert: $(grep -h -m1 -i error "$T"/b_*.log)"; continue; }
  # Aus dem Baum-Verzeichnis: der Import-Resolver sucht zuerst im CWD, und im
  # Repo-Wurzelverzeichnis laege std/*.lyx -- dann wuerde die Quelle gemessen.
  if ! ( cd "$T" && "$LYXC" --std-path="$T" $tg "$TMP/p.lyx" -o "$T/lyu.bin" ) >"$T/lyu.log" 2>&1; then
    nok "[$t] Programm gegen .lyu-Baum uebersetzt nicht: $(grep -m1 -iE 'error' "$T/lyu.log")"; continue
  fi
  ( cd "$T" && "$LYXC" --std-path="$ROOT" $tg "$TMP/p.lyx" -o "$T/src.bin" ) >"$T/src.log" 2>&1
  aus="$("${run[@]}" "$T/lyu.bin" 2>/dev/null | tr '\n' '|')"
  ref="$("${run[@]}" "$T/src.bin" 2>/dev/null | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ] && [ "$ref" = "$SOLL" ]; then ok "[$t] aus .lyu: [$aus] (= Quelle)"
  else nok "[$t] aus .lyu [$aus], aus Quelle [$ref], Soll [$SOLL]"; fi
done

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
