#!/usr/bin/env bash
# tests/as_kennung_3609_test.sh -- #3609: `x as K` prueft bei einer Klasse OHNE
# Kennung nicht (weder Kette noch virtuelle Methode noch `implements`), und ein
# Objekt ohne Kennung als Quelle blieb ungeprueft. Gemessen wird die WIRKUNG:
# Fehltyp bricht mit "invalid cast" (rc 1) ab, `as?` liefert null, der richtige
# Typ laeuft. Dazu #3608: `x as? T` mit eingebautem Ziel traegt den Typ T
# (vorher fiel der Wert als Ganzzahl aus: 2.5 as? f64 * 2.0 gab 9.2e18).
# Ueber eine .lyu: der Verbraucher prueft gegen eine Klasse der Unit.
# Ziele: x86-64 (nativ), arm64 und riscv64 unter qemu, wo vorhanden.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null

KOPF='type Basis = class { x: int64; };
type Gross = class extends Basis { a: int64; b: int64; };
type Fremd = class { y: int64; };
type Mit = class { m: int64; fn M(): int64 { return 5; } };
'
# Fall: Name | Quelltext des Hauptprogramms | Sollausgabe | Sollrc
F=()
F+=("fremd_falsch|var b: Basis := new Basis(); var f: Fremd := b as Fremd; PrintLn(f.y);||1")
F+=("fremd_null|var b: Basis := new Basis(); var f: Fremd? := b as? Fremd; PrintLn((f as int64 == 0) as int64);|1|0")
F+=("fremd_gleich|var f: Fremd := new Fremd(); f.y := 4; var g: Fremd := f as Fremd; PrintLn(g.y);|4|0")
F+=("mit_falsch|var b: Basis := new Basis(); var m: Mit := b as Mit; PrintLn(m.m);||1")
F+=("mit_null|var b: Basis := new Basis(); var m: Mit? := b as? Mit; PrintLn((m as int64 == 0) as int64);|1|0")
F+=("kette_richtig|var g: Gross := new Gross(); g.a := 3; var bb: Basis := g; var k: Gross := bb as Gross; PrintLn(k.a);|3|0")
F+=("kette_falsch|var b: Basis := new Basis(); var k: Gross := b as Gross; PrintLn(k.a);||1")
F+=("f64_as_typ|var q := 2.5 as? f64; PrintLn(q * 2.0);|5.000000|0")
F+=("pchar_as_typ|var s: pchar := \"abc\"; var t: pchar := s as? pchar; PrintLn(t);|abc|0")
F+=("builtin_n_as_f64|var n: int64 := 3; PrintLn(n as? f64);|3.000000|0")
F+=("builtin_f_as_int64|var f: f64 := 2.5; PrintLn(f as? int64);|2|0")
F+=("builtin_bool|var b: bool := 2 as? bool; PrintLn(b);|true|0")
F+=("klasse_as_typ|var g: Gross := new Gross(); g.b := 7; var bb: Basis := g; PrintLn((bb as? Gross).b);|7|0")

# Prueft ein Programm: $1 Binary, $2 Emulator, $3 Sollausgabe, $4 Sollrc.
# Mit Sollrc 1 muss die Meldung "invalid cast" auf stderr stehen.
pruefe() {
  local bin=$1 em=$2 soll=$3 src=$4 aus err rc
  err="$T/err.$$"
  aus="$($em "$bin" 2>"$err")"; rc=$?
  if [ "$aus" = "$soll" ] && [ "$rc" = "$src" ]; then
    if [ "$src" = 1 ] && ! grep -q "invalid cast" "$err"; then return 1; fi
    return 0
  fi
  echo "rc=$rc '$(echo "$aus" | tr '\n' ' ')' err='$(head -c 80 "$err" | tr '\n' ' ')'"
  return 1
}

ZIELE=()
[ "$(uname -m)" = x86_64 ] && ZIELE+=(x86_64:)
[ -n "${QEMU_ARM64:-}" ] && ZIELE+=(arm64:"$QEMU_ARM64")
[ -n "${QEMU_RISCV64:-}" ] && ZIELE+=(riscv64:"$QEMU_RISCV64")
[ "${#ZIELE[@]}" -gt 0 ] || { echo "HINWEIS: kein Ziel verfuegbar"; exit 0; }

for ziel in "${ZIELE[@]}"; do
  tz="${ziel%%:*}"; em="${ziel#*:}"
  opt=(); [ "$tz" = x86_64 ] || opt=(--target="$tz")
  for fall in "${F[@]}"; do
    IFS='|' read -r name body soll srcrc <<< "$fall"
    printf '%s\n' "$KOPF" "fn main(): int64 {" "    $body" "    return 0;" "}" > "$T/$name.lyx"
    if ! "$LYXC" --std-path="$PWD" "$T/$name.lyx" "${opt[@]}" -o "$T/$name.$tz" > "$T/bau.log" 2>&1; then
      nok "$name [$tz]" "Bau: $(grep -m2 -i error "$T/bau.log")"; continue
    fi
    if [ "$tz" = x86_64 ]; then em=; fi
    r=$(pruefe "$T/$name.$tz" "$em" "$soll" "$srcrc" 2>&1) && ok "$name [$tz]" || nok "$name [$tz]" "$r"
  done
  # .lyu: Basis in der Unit, der Verbraucher hat eine eigene unverwandte Klasse.
  mkdir -p "$T/l.$tz/x"
  printf '%s\n' 'unit x.basis;' 'pub type Basis = class { a: int64; virtual fn W(): int64 { return 1; } };' \
    > "$T/basis.lyx"
  if ! "$LYXC" --std-path="$PWD" --compile-unit "${opt[@]}" "$T/basis.lyx" -o "$T/l.$tz/x/basis.lyu" > "$T/bau.log" 2>&1; then
    nok "lyu-Unit [$tz]" "Bau: $(grep -m2 -i error "$T/bau.log")"; continue
  fi
  printf '%s\n' 'import x.basis;' 'type Fremd = class { y: int64; };' 'fn main(): int64 {' \
    '    var p: Basis := new Basis(); p.a := 4;' '    var f: Fremd := p as Fremd; PrintLn(f.y);' \
    '    return 0;' '}' > "$T/lyu_falsch.lyx"
  printf '%s\n' 'import x.basis;' 'type Fremd = class { y: int64; };' 'fn main(): int64 {' \
    '    var p: Basis := new Basis(); var f: Fremd? := p as? Fremd; PrintLn((f as int64 == 0) as int64);' \
    '    return 0;' '}' > "$T/lyu_null.lyx"
  for n in lyu_falsch lyu_null; do
    case $n in lyu_falsch) soll=""; srcrc=1 ;; lyu_null) soll=1; srcrc=0 ;; esac
    if ! "$LYXC" --std-path="$PWD" -I "$T/l.$tz" "$T/$n.lyx" "${opt[@]}" -o "$T/$n.$tz" > "$T/bau.log" 2>&1; then
      nok "$n [$tz]" "Bau: $(grep -m2 -i error "$T/bau.log")"; continue
    fi
    if [ "$tz" = x86_64 ]; then em=; fi
    r=$(pruefe "$T/$n.$tz" "$em" "$soll" "$srcrc" 2>&1) && ok "$n [$tz]" || nok "$n [$tz]" "$r"
  done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
