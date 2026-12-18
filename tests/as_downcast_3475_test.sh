#!/usr/bin/env bash
# tests/as_downcast_3475_test.sh -- #3475: `as` in einer Vererbungskette prueft zur
# Laufzeit. Vorher schrieb der Aufrufer still in das Nachbarobjekt (m.a 111 -> 3).
# Gemessen: Ausgabe der richtigen Casts (auch ueber Unit-Grenze und bei Basen ohne
# Methoden) UND Abbruch mit Meldung/rc 1 beim falschen, auf drei Zielen.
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
mkdir -p "$T/cu"
cat > "$T/cu/basis.lyx" <<'EOL'
pub type Tier = class { beine: int64; };
pub fn neuesTier(): Tier { var t: Tier := new Tier(); t.beine := 4; return t; }
pub fn beineVon(t: Tier): int64 { return t.beine; }
EOL
cat > "$T/pos.lyx" <<'EOL'
import cu.basis;
type Hund = class extends Tier { name: int64; };
type Welpe = class extends Hund { alter: int64; };
type Katze = class extends Tier { m: int64; };
type Leer = class { a: int64; };
type Kind = class extends Leer { b: int64; };
type Z = interface { fn Zahl(): int64; };
type Impl = class implements Z { fn Zahl(): int64 { return 1; } };
type Sub = class extends Impl { s: int64; };
type H = class { t: Tier; };
fn P(v: int64) { PrintLn(v); }
fn alsHund(t: Tier): int64 { var h: Hund := t as Hund; return h.name; }
fn main(): int64 {
    var w: Welpe := new Welpe(); w.beine := 3; w.name := 7; w.alter := 1;
    var t: Tier := w as Tier;
    P(beineVon(t));
    P(alsHund(t));
    var h: H := new H(); h.t := w;
    var w2: Welpe := h.t as Welpe; P(w2.alter);
    var n: Tier := null as Tier;
    var nh: Hund := n as Hund; P(nh as int64);
    P(beineVon(neuesTier()));
    var l: Leer := new Kind(); var k: Kind := l as Kind; k.b := 5; P(k.b);
    var s: Sub := new Sub(); s.s := 9;
    var z: Z := s; var s2: Sub := z as Sub; P(s2.s);
    var arr: [2]Welpe; arr[0] := w; var e: Tier := arr[0]; P((e as Hund).name);
    P((e is Katze) as int64);
    P((e is Hund) as int64);
    var kz: Katze := e as Katze;
    P(99);
    return 0;
}
EOL
# Falsche Downcasts ueber Feld, Parameter, Aufruf, Variable.
KOPF='type Basis = class { x: int64; };
type Gross = class extends Basis { a: int64; b: int64; };
type Nachbar = class { v: int64; };
type H = class { b: Basis; };
fn setze(p: Basis) { var g: Gross := p as Gross; g.b := 3; }
fn gib(p: Basis): Basis { return p; }
fn main(): int64 {
    var b: Basis := new Basis();
    var m: Nachbar := new Nachbar(); m.v := 111;
    var h: H := new H(); h.b := b;'
ende='    PrintLn(m.v);
    return 0;
}'
printf '%s\n    var g: Gross := h.b as Gross; g.b := 3;\n%s\n' "$KOPF" "$ende" > "$T/feld.lyx"
printf '%s\n    setze(b);\n%s\n' "$KOPF" "$ende" > "$T/param.lyx"
printf '%s\n    var g: Gross := gib(b) as Gross; g.b := 3;\n%s\n' "$KOPF" "$ende" > "$T/aufruf.lyx"
printf '%s\n    var g: Gross := b as Gross; g.b := 3;\n%s\n' "$KOPF" "$ende" > "$T/var.lyx"
# Interface-Downcast zwischen Klassen ausserhalb jeder Kette, unverwandte Klassen.
IK='type Z = interface { fn Zahl(): int64; };
type A = class implements Z { a: int64; fn Zahl(): int64 { return 1; } };
type B = class implements Z { b: int64; fn Zahl(): int64 { return 2; } };
fn P(v: int64) { PrintLn(v); }'
printf '%s\nfn main(): int64 { var z: Z := new A(); var y: Z := z as Z; P(y.Zahl()); var a: A := z as A; a.a := 4; P(a.a); var b: B := z as B; b.b := 3; P(b.b); return 0; }\n' "$IK" > "$T/iface.lyx"
printf '%s\nfn main(): int64 { var a: A := new A(); P(a.Zahl()); P(4); var b: B := a as B; P(b.Zahl()); return 0; }\n' "$IK" > "$T/fremd.lyx"
SOLL="3
7
1
0
4
5
9
7
0
1
invalid cast"
for z in x86_64:- arm64:"${QEMU_ARM64:-}" riscv64:"${QEMU_RISCV64:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=; fi
  if [ "$tz" != x86_64 ] && [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz"; continue; fi
  for n in pos feld param aufruf var iface fremd; do
    soll="invalid cast"; [ "$n" = pos ] && soll="$SOLL"
    case $n in iface|fremd) soll=$'1\n4\ninvalid cast' ;; esac
    if ! "$LYXC" --std-path="$PWD" -I "$T" "$T/$n.lyx" --target="$tz" -o "$T/$n.$tz" > "$T/bau.log" 2>&1; then
      nok "$n [$tz]" "Bau: $(tail -3 "$T/bau.log")"; continue
    fi
    aus="$($em "$T/$n.$tz" 2>&1)"; rc=$?
    if [ "$aus" = "$soll" ] && [ "$rc" = 1 ]; then ok "$n [$tz]"; else nok "$n [$tz]" "rc=$rc '$aus'"; fi
  done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
