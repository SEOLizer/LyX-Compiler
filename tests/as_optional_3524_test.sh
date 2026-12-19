#!/usr/bin/env bash
# tests/as_optional_3524_test.sh -- #3524: `x as? K` prueft zur Laufzeit und
# liefert beim Fehltyp null (vorher das Objekt selbst). Beide Seiten: richtiger
# Typ liefert das Objekt (Schreiben wirkt auf das Original), falscher null;
# null und Upcast bleiben. Kein `as` im Programm -- `as?` allein muss die
# Typkennung einschalten. Drei Ziele, dazu ILP32.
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
cat > "$T/p.lyx" <<'EOL'
type Basis = class { x: int64; };
type Gross = class extends Basis { a: int64; b: int64; };
type Anders = class extends Basis { c: int64; };
type Nachbar = class { v: int64; };
type H = class { b: Basis; };
type Z = interface { fn Zahl(): int64; };
type A = class implements Z { a: int64; fn Zahl(): int64 { return 1; } };
type B = class implements Z { b: int64; fn Zahl(): int64 { return 2; } };
fn P(v: int64) { PrintLn(v); }
fn nullp(p: Basis) { var g: Gross := p as? Gross; P((g as int64 == 0) as int64); }
fn gib(p: Basis): Basis { return p; }
fn main(): int64 {
    var b: Basis := new Basis();
    var m: Nachbar := new Nachbar(); m.v := 111;
    var h: H := new H(); h.b := b;
    var f: Gross := h.b as? Gross; P((f as int64 == 0) as int64);
    nullp(b);
    var r: Gross := gib(b) as? Gross; P((r as int64 == 0) as int64);
    var an: Basis := new Anders();
    var v: Gross := an as? Gross; P((v as int64 == 0) as int64);
    v := an as? Gross; P((v as int64 == 0) as int64);
    var gr: Gross := new Gross(); gr.b := 7;
    var o: Basis := gr;
    var t: Gross := o as? Gross; P(t.b); t.b := 8; P(gr.b);
    P((o as? Gross).b);
    var n: Basis? := null;
    var nn: Gross? := n as? Gross; P((nn as int64 == 0) as int64);
    var u: Basis := t as? Basis; P((u as int64 != 0) as int64);
    var z: Z := new A();
    var zb: B := z as? B; P((zb as int64 == 0) as int64);
    var za: A := z as? A; P(za.Zahl());
    var ne: Gross := new Basis() as? Gross; P((ne as int64 == 0) as int64);
    var q: int64 := 5; P(q as? int64);
    P(m.v);
    return 0;
}
EOL
SOLL=$'1\n1\n1\n1\n1\n7\n8\n8\n1\n1\n1\n1\n1\n5\n111'
for z in x86_64:- arm64:"${QEMU_ARM64:-}" riscv64:"${QEMU_RISCV64:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=; fi
  if [ "$tz" != x86_64 ] && [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz"; continue; fi
  if ! "$LYXC" --std-path="$PWD" "$T/p.lyx" --target="$tz" -o "$T/p.$tz" > "$T/bau.log" 2>&1; then
    nok "$tz" "Bau: $(grep -m3 -i error "$T/bau.log")"; continue
  fi
  aus="$($em "$T/p.$tz" 2>&1)"; rc=$?
  if [ "$aus" = "$SOLL" ] && [ "$rc" = 0 ]; then ok "$tz"; else nok "$tz" "rc=$rc '$(echo "$aus" | tr '\n' ' ')'"; fi
done
# ILP32: der Typwort-Slot ist 4 Byte breit -- virtueller Aufruf, `is`, `as`, `as?`.
cat > "$T/v.lyx" <<'EOL'
type B = class { a: int64; virtual fn W(): int64 { return 1; } };
type D = class extends B { override fn W(): int64 { return 2; } };
fn main(): int64 {
    var b: B := new D(); PrintLn(b.W());
    var d: D := b as D; PrintLn(d.W());
    var n: D := new B() as? D; PrintLn((n as int64 == 0) as int64);
    PrintLn((b is D) as int64);
    return 0;
}
EOL
for z in linux-i386:"${QEMU_I386:-}" linux-arm32:"${QEMU_ARM32:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz"; continue; fi
  if ! "$LYXC" --std-path="$PWD" "$T/v.lyx" --target="$tz" -o "$T/v.$tz" > "$T/bau.log" 2>&1; then
    nok "$tz" "Bau: $(grep -m3 -i error "$T/bau.log")"; continue
  fi
  aus="$($em "$T/v.$tz" 2>&1 | tr '\n' ' ')"
  if [ "$aus" = "2 2 1 1 " ]; then ok "$tz"; else nok "$tz" "'$aus'"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
