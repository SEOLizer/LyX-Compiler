#!/usr/bin/env bash
# tests/null_sicherheit_rest_3525_test.sh -- #3525: importierte Klassen, Array-
# Elemente, `a?.m()`, Methode auf null ohne self-Zugriff, Meldung auf wasm32.
# Beide Seiten: was gemeldet werden muss und was laufen muss.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/nl.lyx" <<'E'
unit nl;
pub type B = class { next: B?; fn get(): int64 { return 1; } };
pub type Q = class extends B {
  s: pchar; liste: B[];
  fn such(): Q? { return null; }
  fn nimm(o: Q) { }
  fn frei(o: Q?) { }
};
E
KOPF='import nl;
type P = class { v: int64; };
fn mk(): P? { return null; }'

# $1 Name, $2 Rumpf, $3 erwartete Fehlerzahl
zahl() {
  printf '%s\nfn main(): int64 {\n%s\n  return 0;\n}\n' "$KOPF" "$2" > "$TMP/a.lyx"
  local n
  n=$("$LYXC" "$TMP/a.lyx" -I "$TMP" --std-path="$ROOT" -o "$TMP/a" 2>&1 | grep -c 'sema error.*#\(2830\|3525\)')
  [ "$n" = "$3" ] && ok || nok "$1: $n Meldungen, erwartet $3"
}
Q='  var a: Q := new Q();'
zahl "importiertes Feld T?"       "$Q var b: B := a.next;" 1
zahl "geerbte Methode, Kette"     "$Q a.such().get(); PrintLn(a.next.get());" 2
zahl "importiertes T?-Ergebnis"   "$Q var c: Q := a.such();" 1
zahl "null an importierte Methode" "$Q a.nimm(null); a.nimm(a.such());" 2
zahl "erlaubt bei importiert"     "$Q a.frei(null); var b: B? := a.next; var s: pchar := a.s; a.nimm(a); if (a.next != null) { a.next.get(); }" 0
zahl "Array-Elemente"             '  var a: P[] := [new P()]; a[0] := null; push(a, null); a.push(mk()); var b: P[] := [null, mk()];' 5
zahl "Element T? erlaubt"         '  var a: P?[] := [null, mk()]; a[0] := null; push(a, null); a.push(mk());' 0
zahl "?.-Referenzergebnis ist T?" "$Q var b: Q? := a; var c: Q := b?.such();" 1

# Laufzeit: Datei, Zusatzschalter, erwartete Ausgabe, rc
lauf() {
  local t c o got rc
  for t in x86 arm64 riscv; do
    c=""; o=""
    if [ $t != x86 ]; then
      o=--target=$t; c=${QEMU_ARM64:-fehlt}; [ $t = riscv ] && c=${QEMU_RISCV64:-fehlt}
      command -v $c >/dev/null 2>&1 || { echo "SKIP $t: $c fehlt"; continue; }
    fi
    rm -f "$TMP/c"
    if ! "$LYXC" "$1" --std-path="$ROOT" $o $2 -o "$TMP/c" >"$TMP/c.log" 2>&1; then
      nok "$1 [$t $2]: $(grep -m1 -i error "$TMP/c.log")"; continue
    fi
    got="$(timeout 20 $c "$TMP/c" 2>&1)"; rc=$?
    got="$(printf '%s' "$got" | tr '\n' ' ')"
    [ "$got" = "$3" ] && [ $rc = $4 ] && ok || nok "$1 [$t $2]: '$got' rc=$rc, erwartet '$3' rc=$4"
  done
}

cat > "$TMP/q.lyx" <<'E'
import std.io;
type P = class { v: int64; s: pchar; next: P?;
  fn get(): int64 { return self.v; }
  virtual fn virt(): int64 { return self.v + 1; }
  fn zeig(x: int64) { PrintLn(x); }
  fn txt(): pchar { return self.s; } };
fn arg(): int64 { PrintLn("arg"); return 3; }
fn main(): int64 {
  var p: P? := null;
  var g: int64 := p?.get() ?? 7; PrintLn(g); p?.zeig(arg()); PrintLn(p?.virt());
  var t: pchar := p?.txt() ?? "leer"; PrintLn(t);
  var q: P := new P(); q.v := 5; var r: P? := q;
  PrintLn(r?.get()); r?.zeig(arg()); PrintLn(r?.virt());
  PrintLn(q.next?.get()); q.next := q; PrintLn(q.next?.get());
  return 0;
}
E
lauf "$TMP/q.lyx" -O0 "7 0 leer 5 arg 3 6 0 5" 0
lauf "$TMP/q.lyx" -O2 "7 0 leer 5 arg 3 6 0 5" 0

cat > "$TMP/m.lyx" <<'E'
import std.io;
type P = class { v: int64; static fn neu(): P { return new P(); } fn hallo() { PrintLn("drin"); } };
type S = struct { a: int64; fn hallo() { PrintLn("struct"); } };
fn main(): int64 {
  var s: S; s.hallo(); var q: P := P.neu(); q.hallo();
  var p: P := null as P; PrintLn("vor"); p.hallo(); PrintLn("nach"); return 0;
}
E
lauf "$TMP/m.lyx" --runtime-checks "struct drin vor null pointer" 1

# wasm32: die Meldung kommt vor dem `unreachable` beim Wirt an.
printf 'type P = class { v: int64; };\nfn main(): int64 { var p: P? := null; return p!.v; }\n' > "$TMP/w.lyx"
cat > "$TMP/w.mjs" <<'E'
import fs from 'fs';
let mem;
const env = { write: (fd, p, n) => process.stdout.write(new TextDecoder().decode(new Uint8Array(mem.buffer, p, n))),
  random: () => 0, exit: (c) => process.exit(c) };
const i = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), { env });
mem = i.exports.memory;
try { i.exports.main(); } catch (e) { console.log("trap"); }
E
if command -v node >/dev/null 2>&1; then
  "$LYXC" "$TMP/w.lyx" --std-path="$ROOT" --target=wasm32 -o "$TMP/w.wasm" >"$TMP/w.log" 2>&1
  got="$(node "$TMP/w.mjs" "$TMP/w.wasm" 2>&1 | tr '\n' ' ')"
  [ "$got" = "null assertion failed trap " ] && ok || nok "wasm32: '$got'"
else echo "SKIP wasm32: node fehlt"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
