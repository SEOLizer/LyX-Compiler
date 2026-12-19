#!/usr/bin/env bash
# tests/lyu_klassenkennung_3534_test.sh -- #3534: eine .lyu friert ihr Layout ein,
# bevor der Verbraucher erbt oder `as` schreibt. Vorher brach er mit "Layout von
# 'Basis' weicht ab" ab (und umgekehrt, wenn nur die Unit selbst `as` benutzte).
# Nur die .lyu im Suchpfad; gemessen wird die Wirkung (Felder auf beiden Seiten
# der Grenze, richtiger und falscher Downcast) auf drei Zielen.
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
mkdir -p "$T/q/x"
cat > "$T/q/x/basis.lyx" <<'EOL'
unit x.basis;
pub type Basis = class { a: int64; };
pub fn lies(b: Basis): int64 { return b.a; }
EOL
cat > "$T/q/x/kette.lyx" <<'EOL'
unit x.kette;
pub type P = class { a: int64; };
type Q = class extends P { q: int64; };
pub fn neu(): P { return new P(); }
pub fn neuQ(): P { var q: Q := new Q(); q.q := 6; return q; }
pub fn probe(p: P): int64 { var x: Q := p as Q; return x.q; }
pub fn liesP(p: P): int64 { return p.a; }
EOL
cat > "$T/erbt.lyx" <<'EOL'
import x.basis;
type Kind = class extends Basis { b: int64; };
fn main(): int64 {
    var k: Kind := new Kind(); k.a := 5; k.b := 7;
    var o: Basis := k;
    var z: Kind := o as Kind;
    PrintLn(z.b); PrintLn(lies(o));
    var n: Kind := new Basis() as? Kind; PrintLn((n as int64 == 0) as int64);
    return 0;
}
EOL
cat > "$T/ohne.lyx" <<'EOL'
import x.basis;
fn main(): int64 { var k: Basis := new Basis(); k.a := 9; PrintLn(lies(k)); return 0; }
EOL
cat > "$T/unitas.lyx" <<'EOL'
import x.kette;
fn main(): int64 {
    var p: P := neu(); p.a := 3; PrintLn(liesP(p));
    PrintLn(probe(neuQ()));
    return 0;
}
EOL
cat > "$T/falsch.lyx" <<'EOL'
import x.kette;
type K = class extends P { k: int64; };
fn main(): int64 { var k: K := neu() as K; PrintLn(k.k); return 0; }
EOL
for z in x86_64:- arm64:"${QEMU_ARM64:-}" riscv64:"${QEMU_RISCV64:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=; opt=--with-objcode
  else opt="--target=$tz"; [ -n "$em" ] || { echo "HINWEIS: kein qemu fuer $tz"; continue; }
  fi
  mkdir -p "$T/l.$tz/x"
  for u in basis kette; do
    "$LYXC" --std-path="$PWD" --compile-unit $opt "$T/q/x/$u.lyx" -o "$T/l.$tz/x/$u.lyu" > "$T/bau.log" 2>&1 \
      || nok "$u.lyu [$tz]" "$(grep -m3 -i error "$T/bau.log")"
  done
  for n in erbt ohne unitas falsch; do
    case $n in
      erbt)   soll=$'7\n5\n1'; src=0 ;;
      ohne)   soll=9; src=0 ;;
      unitas) soll=$'3\n6'; src=0 ;;
      falsch) soll="invalid cast"; src=1 ;;
    esac
    if ! "$LYXC" --std-path="$PWD" -I "$T/l.$tz" "$T/$n.lyx" --target="$tz" -o "$T/$n.$tz" > "$T/bau.log" 2>&1; then
      nok "$n [$tz]" "Bau: $(grep -m3 -i error "$T/bau.log")"; continue
    fi
    aus="$($em "$T/$n.$tz" 2>&1)"; rc=$?
    if [ "$aus" = "$soll" ] && [ "$rc" = "$src" ]; then ok "$n [$tz]"; else nok "$n [$tz]" "rc=$rc '$(echo "$aus" | tr '\n' ' ')'"; fi
  done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
