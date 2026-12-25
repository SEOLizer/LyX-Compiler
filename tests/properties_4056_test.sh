#!/usr/bin/env bash
# tests/properties_4056_test.sh -- #4056: `property N: T read r write w;`.
# Geprueft wird die Wirkung: Getter/Setter zaehlen ihre Aufrufe, der Empfaenger
# einer Verbundzuweisung laeuft einmal, und jede Ablehnung nennt ihren Grund --
# auf x86-64 und (mit qemu) arm64/riscv64, aus Quelle und reiner .lyu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$TMP/src/u" "$TMP/lyu/u"

cat > "$TMP/src/u/tier.lyx" <<'L'
unit u.tier;
import src.std.io;
pub type TTier = class {
  private FName: pchar;
  private FGewicht: f64;
  private FKind: TTier;
  private virtual fn GetLaut(): pchar { return "..."; }
  private fn SetName(v: pchar) { self.FName := v; }
  private fn GetKind(): TTier { return self.FKind; }
  private fn SetKind(k: TTier) { self.FKind := k; }
  pub property Laut: pchar read GetLaut;
  pub property Name: pchar read FName write SetName;
  pub property Gewicht: f64 read FGewicht write FGewicht;
  pub property Kind: TTier read GetKind write SetKind;
  fn Intern() { self.Name := "innen"; self.Gewicht := 2.5; PrintStr(self.Name); PrintStr(" "c); PrintStrLn(self.Laut); }
};
pub fn UnitFrei(t: TTier) { t.Name := "frei"; PrintStrLn(t.Name); }
L
cat > "$TMP/unit.lyx" <<'L'
import src.std.io;
import u.tier;
type THund = class extends TTier {
  private override fn GetLaut(): pchar { return "Wuff"; }
};
fn zeig(s: pchar) { PrintStrLn(s); }
fn main(): int64 {
  var h: THund := new THund();
  h.Intern();
  UnitFrei(h);
  var t: TTier := h;
  zeig(t.Laut);
  t.Gewicht := 1.5;
  t.Gewicht += 1.25;
  if (t.Gewicht == 2.75) { zeig("f64"c); }
  t.Kind := new TTier();
  t.Kind.Name := "Kind";
  zeig(t.Kind.Name);
  var arr: array<THund> := [h, h];
  arr[1].Name := "arr";
  zeig(arr[0].Name);
  return 0;
}
L
WANT_UNIT="innen Wuff frei Wuff f64 Kind arr "

cat > "$TMP/lokal.lyx" <<'L'
import src.std.io;
var gCount: int64 := 0;
type THund = class {
  private FFarbe: int64;
  private FAlter: int64;
  gets: int64;
  sets: int64;
  private fn SetFarbe(v: int64) { self.sets += 1; self.FFarbe := v; }
  private fn GetAlter(): int64 { self.gets += 1; return self.FAlter; }
  private fn SetAlter(v: int64) { self.sets += 1; self.FAlter := v; }
  pub property Farbe: int64 read FFarbe write SetFarbe;
  pub property Alter: int64 read GetAlter write SetAlter;
  pub property Raw: int64 read FAlter write FAlter;
  fn SelfUse(): int64 { self.Alter := 10; self.Alter += 5; return self.Alter; }
};
type TDackel = class extends THund {
  fn Fuss(): int64 { self.Farbe := 4; return self.Farbe; }
};
type Box<T> = class { private v: T; pub property Val: T read v write v; };
var gH: THund;
fn holen(): THund { gCount += 1; return gH; }
fn zahl(a: int64) { PrintLn(a); }
fn main(): int64 {
  var h: THund := new THund();
  gH := h;
  h.Farbe := 3;
  h.Farbe += 2;
  h.Farbe++;
  zahl(h.Farbe);
  h.Alter := 7;
  h.Alter += h.Alter + 1;
  zahl(h.Alter);
  zahl(h.sets);
  zahl(h.gets);
  holen().Alter += 100;
  zahl(gCount);
  zahl(h.Alter);
  zahl(h.SelfUse());
  var d: TDackel := new TDackel();
  zahl(d.Fuss());
  h.Raw := 5;
  zahl(h.Raw + h.Alter);
  var x := new THund();
  x.Farbe := 9;
  zahl((x as THund).Farbe);
  var i: int64 := 0;
  for i := 1 to 3 do { x.Farbe += i; }
  zahl(x.Farbe);
  var b: Box<int64> := new Box<int64>();
  b.Val := 4;
  zahl(b.Val);
  return 0;
}
L
WANT_LOKAL="6 15 5 3 1 115 15 4 10 9 15 4 "

lauf() { # name ziel std-wurzel quelle soll
  local q=""
  case "$2" in arm64) q="$QEMU_ARM64" ;; riscv64) q="$QEMU_RISCV64" ;; esac
  if [ "$2" != x86 ] && [ -z "$q" ]; then echo "SKIP $1: qemu fuer $2 fehlt"; return; fi
  if ! (cd "$(dirname "$4")" && "$LYXC" --std-path="$3" ${q:+--target=$2} "$4" -o "$TMP/bin") >"$TMP/log" 2>&1; then
    nok "$1: uebersetzen"; grep -m3 -i error "$TMP/log"; return
  fi
  local got; got="$(timeout 30 $q "$TMP/bin" | tr '\n' ' ')"
  if [ "$got" = "$5" ]; then ok; else nok "$1: '$got' statt '$5'"; fi
}

cp "$TMP/unit.lyx" "$TMP/src/unit.lyx"
for z in x86 arm64 riscv64; do
  lauf "lokal $z" "$z" "$ROOT" "$TMP/lokal.lyx" "$WANT_LOKAL"
  lauf "unit aus Quelle $z" "$z" "$ROOT" "$TMP/src/unit.lyx" "$WANT_UNIT"
done

# Nur die .lyu: die Deklarationen muessen die properties tragen.
if (cd "$TMP/src" && "$LYXC" --std-path="$ROOT" --compile-unit --with-objcode u/tier.lyx -o "$TMP/lyu/u/tier.lyu") >"$TMP/log" 2>&1; then
  cp "$TMP/unit.lyx" "$TMP/lyu/unit.lyx"
  lauf "unit aus .lyu" x86 "$ROOT" "$TMP/lyu/unit.lyx" "$WANT_UNIT"
else nok ".lyu bauen"; fi

KOPF='type S = struct { x: int64; };
type T = class {
  private v: int64; private w: S;
  private fn G(): int64 { return self.v; }
  private fn Sv(a: int64) { self.v := a; }
  private fn GS(): S { return self.w; }
  pub property Ro: int64 read G;
  pub property Wo: int64 write Sv;
  pub property Rw: int64 read v write Sv;
  pub property Pos: S read GS;
  private property Geheim: int64 read v;
};'
ab() { # name quelltext meldung
  printf '%s\n' "$2" > "$TMP/n.lyx"
  if "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n" >"$TMP/log" 2>&1; then nok "$1: angenommen"
  elif grep -qF "$3" "$TMP/log"; then ok
  else nok "$1: andere Meldung"; grep -m3 -i error "$TMP/log"; fi
}
use() { ab "$1" "$KOPF
fn main(): int64 { var h: T := new T(); $2 return 0; }" "$3"; }
use ro-schreiben   'h.Ro := 1;'     'nur lesbar'
use ro-verbund     'h.Ro += 1;'     'nur lesbar'
use wo-lesen       'var a: int64 := h.Wo;' 'nur schreibbar'
use wo-verbund     'h.Wo += 1;'     'nur schreibbar'
use adresse        'var p: int64 := (@h.Rw) as int64;' 'keine Adresse'
use aufruf         'h.Rw();'        'nicht aufrufbar'
use typname        'var a: int64 := T.Rw;' 'nicht am Typnamen'
use privat         'var a: int64 := h.Geheim;' 'nicht sichtbar'
use struct-kopie   'h.Pos.x := 1;'  'nur eine Kopie'
use falscher-typ   'h.Rw := "x";'   'erwartet'
dk() { ab "$1" "type T = class { private v: int64; private s: pchar; $2 };
fn main(): int64 { return 0; }" "$3"; }
dk ohne-accessor  'property A: int64;'            'braucht read oder write'
dk unbekannt      'property A: int64 read Nix;'   'weder Feld noch Methode'
dk feldtyp        'property A: int64 read s;'     'passt nicht'
dk getter-param   'fn G(a: int64): int64 { return a; } property A: int64 read G;' 'passt nicht'
dk getter-typ     'fn G(): pchar { return self.s; } property A: int64 read G;'    'passt nicht'
dk setter-typ     'fn W(a: pchar) { } property A: int64 write W;'                 'passt nicht'
dk statisch       'static fn G(): int64 { return 1; } property A: int64 read G;'  'passt nicht'
dk name-feld      'property v: int64 read v;'     'schon vergeben'
dk name-methode   'fn A() { } property A: int64 read v;' 'schon vergeben'
dk virtual        'virtual property A: int64 read v;' 'Accessor-Methode'
ab name-geerbt 'type B = class { private v: int64; pub property A: int64 read v; };
type T = class extends B { A: int64; };
fn main(): int64 { return 0; }' 'geerbte property'
ab null-setzen 'type N = class { v: int64; };
type T = class { private f: N; pub property P: N write f; };
type U = class { private f: N; private fn S(a: N) { self.f := a; } pub property P: N write S; };
fn main(): int64 { var h: U := new U(); h.P := null; return 0; }' 'null'

# Gegenprobe: property/read/write bleiben gewoehnliche Namen.
cat > "$TMP/soft.lyx" <<'L'
import src.std.io;
type T = class { property: int64; read: int64; write: int64; };
fn s(property: int64, read: int64, write: int64): int64 { return property + read + write; }
fn main(): int64 { var h: T := new T(); h.property := 1; h.read := 2; h.write := 3; PrintLn(s(h.property, h.read, h.write)); return 0; }
L
lauf "weiche Woerter" x86 "$ROOT" "$TMP/soft.lyx" "6 "

echo "properties_4056: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
