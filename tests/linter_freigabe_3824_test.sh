#!/usr/bin/env bash
# tests/linter_freigabe_3824_test.sh -- #3824: W038/W039 ueber fremde Units,
# virtuelle Methoden, Basisklassen und Empfaenger aus Feld, Element, Ausdruck,
# Modulvariable. Zu jeder Meldung eine Gegenseite, die schweigen muss: die
# Variable heisst dort s1.. (Positivfaelle a1..).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/u3824.lyx" <<'L'
unit u3824;
import src.std.alloc;

pub fn UWeg(p: int64) { free(p, 8); }
pub fn UKette(p: int64) { UWeg(p); }
pub fn UHalb(p: int64, c: int64) { if (c > 0) { free(p, 8); } }
fn Gleich(p: int64) { free(p, 8); }

pub type UK = class {
  fn Los(p: int64) { free(p, 8); }
  fn Liest(p: int64) { var z: int64 := peek64(p); }
};
L

cat > "$T/v3824.lyx" <<'L'
unit v3824;
import src.std.alloc;
pub fn VWeg(p: int64) { free(p, 8); }
L

# Gleichnamige private Funktion, die Variable desselben Namens ist ein Funktionszeiger.
cat > "$T/w3824.lyx" <<'L'
unit w3824;
import src.std.alloc;
fn Cb(p: int64) { free(p, 8); }
pub fn WNutzt(p: int64) { var z: int64 := peek64(p); }
L

cat > "$T/f.lyx" <<'L'
import src.std.alloc;
import std.result;
import u3824;
import v3824 as al;
import w3824;

fn Gleich(p: int64) { var z: int64 := peek64(p); }

type B = class {
  fn Erbe(p: int64) { free(p, 8); }
  virtual fn V(p: int64) { free(p, 8); }
  virtual fn W(p: int64) { free(p, 8); }
  fn Statisch(p: int64) { free(p, 8); }
};
type D = class extends B {
  override fn V(p: int64) { free(p, 8); }
  override fn W(p: int64) { var z: int64 := peek64(p); }
  fn Statisch(p: int64) { var z: int64 := peek64(p); }
  fn InD() { var a1: int64 := alloc(8); self.Erbe(a1); free(a1, 8); }
};

type H = class {
  k: B;
  d: D;
  u: UK;
  fn Mache(): B { return self.k; }
  fn Selbst() { var a2: int64 := alloc(8); self.k.Erbe(a2); free(a2, 8); }
};

var gB: B;

fn Gib(): B { return new B(); }

fn Basis(d: D) { var a3: int64 := alloc(8); d.Erbe(a3); free(a3, 8); }
fn VirtAlle(o: B) { var a4: int64 := alloc(8); o.V(a4); free(a4, 8); }
fn VirtZweimal(o: B) { var a19: int64 := alloc(8); o.V(a19); o.V(a19); }
fn VirtEiner(o: B) { var s1: int64 := alloc(8); o.W(s1); free(s1, 8); }
fn VirtExakt() { var o: B := new B(); var a5: int64 := alloc(8); o.W(a5); free(a5, 8); }
fn VirtExaktD() { var o: B := new D(); var s2: int64 := alloc(8); o.W(s2); free(s2, 8); }
fn Umgebunden(x: B) { var o: B := new B(); o := x; var s3: int64 := alloc(8); o.W(s3); free(s3, 8); }
fn StatischBasis() { var o: B := new D(); var a6: int64 := alloc(8); o.Statisch(a6); free(a6, 8); }
fn StatischAbl(o: D) { var s4: int64 := alloc(8); o.Statisch(s4); free(s4, 8); }
fn Feld(h: H) { var a7: int64 := alloc(8); h.k.Erbe(a7); free(a7, 8); }
fn FeldD(h: H) { var s5: int64 := alloc(8); h.d.W(s5); free(s5, 8); }
fn Element(arr: B[4]) { var a8: int64 := alloc(8); arr[1].Erbe(a8); free(a8, 8); }
fn Aufruf() { var a9: int64 := alloc(8); Gib().Erbe(a9); free(a9, 8); }
fn AufrufM(h: H) { var a10: int64 := alloc(8); h.Mache().Erbe(a10); free(a10, 8); }
fn Cast(p: int64) { var a11: int64 := alloc(8); (p as B).Erbe(a11); free(a11, 8); }
fn Neu() { var a12: int64 := alloc(8); new B().Erbe(a12); free(a12, 8); }
fn Global() { var a13: int64 := alloc(8); gB.Erbe(a13); free(a13, 8); }
fn Verdeckt(gB: D) { var s6: int64 := alloc(8); gB.Statisch(s6); free(s6, 8); }
fn Sicher(h: H) { var s7: int64 := alloc(8); h?.Selbst(); h.k?.Erbe(s7); free(s7, 8); }
fn Neubindung(h: H) { var s8: int64 := alloc(8); h.k.Erbe(s8); s8 := alloc(8); free(s8, 8); }

fn Fremd() { var a14: int64 := alloc(8); UWeg(a14); free(a14, 8); }
fn FremdKette() { var a15: int64 := alloc(8); UKette(a15); var z: int64 := peek64(a15); }
fn FremdMethode(o: UK) { var a16: int64 := alloc(8); o.Los(a16); free(a16, 8); }
fn FremdFeld(h: H) { var a17: int64 := alloc(8); h.u.Los(a17); free(a17, 8); }
fn FremdAlias() { var a18: int64 := alloc(8); al.VWeg(a18); free(a18, 8); }
fn FremdHalb() { var s9: int64 := alloc(8); UHalb(s9, 1); free(s9, 8); }
fn FremdLiest(o: UK) { var s10: int64 := alloc(8); o.Liest(s10); free(s10, 8); }
fn Lokal() { var s11: int64 := alloc(8); Gleich(s11); free(s11, 8); }

fn Zeiger(Cb: fn(int64)) { var s12: int64 := alloc(8); Cb(s12); free(s12, 8); }
fn Arrays(w: int64) {
  var s13: int64 := alloc(8);
  if (w > 0) { var arr: D[4]; arr[0].W(s13); free(s13, 8); } else { var arr: B[4]; }
}
type Q = class {
  virtual abstract fn Ab(p: int64);
};
type R = class extends Q {
  override fn Ab(p: int64) { free(p, 8); }
};
fn Abstrakt(q: Q) { var a20: int64 := alloc(8); q.Ab(a20); free(a20, 8); }
fn Frage(p: int64, r: ResultInt64): ResultInt64 { var z: int64 := r?; free(p, 8); return r; }
fn NachFrage(r: ResultInt64) { var s14: int64 := alloc(8); Frage(s14, r); free(s14, 8); }

fn main(): int64 { return 0; }
L

out="$("$LYXC" --std-path="$ROOT" -I "$T" --lint-only --warn-all "$T/f.lyx" 2>&1)"
got="$(printf '%s\n' "$out" | grep -E 'W03[89]' | grep -oE "'[as][0-9]+'" | tr -d "'" | sort -V | tr '\n' ' ')"
want="$(printf 'a%s ' $(seq 1 20))"
if [ "$got" = "$want" ]; then ok "genau a1..a20 gemeldet, kein s*"; else no "Meldungen: $got"; printf '%s\n' "$out" | grep -E 'W03[89]|rror'; fi
has() { if printf '%s\n' "$out" | grep -qF -- "$1"; then ok "$2"; else no "$2"; fi; }
has "W038 double free of 'a19' (via call of 'V')" "virtuell, alle Umsetzungen geben frei"
has "W039 use after free of 'a15' (freed by call of 'UKette')" "fremde Kette"

# Ohne main ist die Welt offen: eine Ableitung koennte V ohne free ueberschreiben.
sed 's/^fn main(): int64 { return 0; }$//' "$T/f.lyx" > "$T/g.lyx"
out="$("$LYXC" --std-path="$ROOT" -I "$T" --lint-only --warn-all "$T/g.lyx" 2>&1)"
if printf '%s\n' "$out" | grep -qE "W03[89].*'a4'"; then no "Bibliothek: virtueller Aufruf gemeldet"; else ok "Bibliothek: virtueller Aufruf still"; fi
if printf '%s\n' "$out" | grep -qF "W038 double free of 'a5'"; then ok "Bibliothek: exakter Typ meldet weiter"; else no "exakter Typ"; fi

# Eine Unit nur als .lyu: eine Ableitung darin bliebe unsichtbar.
cat > "$T/x3824.lyx" <<'L'
unit x3824;
pub fn XNix(): int64 { return 0; }
L
( cd "$T" && "$LYXC" --std-path="$ROOT" --compile-unit x3824.lyx -o x3824.lyu >/dev/null 2>&1 ) && rm "$T/x3824.lyx"
sed 's/^import w3824;$/import w3824;\nimport x3824;/' "$T/f.lyx" > "$T/h.lyx"
out="$("$LYXC" --std-path="$ROOT" -I "$T" --lint-only --warn-all "$T/h.lyx" 2>&1)"
if [ -f "$T/x3824.lyu" ] && printf '%s\n' "$out" | grep -qF "W038 double free of 'a5'" \
  && ! printf '%s\n' "$out" | grep -qE "W03[89].*'a4'"; then ok ".lyu-Unit: virtueller Aufruf still"; else no ".lyu-Unit"; printf '%s\n' "$out" | grep -E 'rror'; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
