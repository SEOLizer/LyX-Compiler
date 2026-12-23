#!/usr/bin/env bash
# tests/vlibm_3866_summen_test.sh -- #3866: Reduktionen (Summe, Skalarprodukt) in den neuen
# Formen (for..to, Array-Index, Hilfsvariable) unter @fp_reassoc: Werte wie die unerkannte
# Schleife (kleine ganze Zahlen, die Summen sind exakt), addpd nur mit Freigabe; ein
# Array-Zugriff hinter dem Ende bricht mit Grenzpruefung weiter ab (keine Vektorfassung).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# $1 = Annotation der Kern-Funktionen
quelle() {
  echo 'import std.io;'
  echo 'import std.alloc;'
  local a="$1" nix='var nix: int64 := 0; ' p t
  for t in e r; do
    p=""; [ $t = r ] && p="$nix"
    cat <<LYX
$a fn ${t}_sum(a: int64, n: int64): f64 { var s: f64 := 5.0; for i := 0 to n - 1 do { ${p}s := s + peekf64(a + i * 8); } return s; }
$a fn ${t}_dot(a: int64, n: int64): f64 { var s: f64 := 5.0; for i := 0 to n - 1 do { ${p}s := s + peekf64(a + i * 8) * peekf64(a + i * 8); } return s; }
$a fn ${t}_hilf(a: int64, n: int64): f64 { var s: f64 := 5.0; var i: int64 := 0; while (i < n) { ${p}var x: f64 := peekf64(a + i * 8); s := s + x * x; i := i + 1; } return s; }
$a fn ${t}_asum(v: [16]f64, n: int64): f64 { var s: f64 := 5.0; for i := 0 to n - 1 do { ${p}s := s + v[i]; } return s; }
$a fn ${t}_adot(v: [16]f64, n: int64): f64 { var s: f64 := 5.0; for i := 0 to n - 1 do { ${p}s := s + v[i] * v[i]; } return s; }
LYX
  done
  cat <<'LYX'
fn main(): int64 {
  var p: int64 := alloc(128); var v: [16]f64; var i: int64 := 0;
  while (i < 16) { pokef64(p + i * 8, (i + 1) as f64); v[i] := (i + 1) as f64; i := i + 1; }
  var bad: int64 := 0; var n: int64 := 0;
  while (n <= 16) {
    if (e_sum(p, n) != r_sum(p, n)) { bad := bad + 1; }
    if (e_dot(p, n) != r_dot(p, n)) { bad := bad + 1; }
    if (e_hilf(p, n) != r_hilf(p, n)) { bad := bad + 1; }
    if (e_asum(v, n) != r_asum(v, n)) { bad := bad + 1; }
    if (e_adot(v, n) != r_adot(v, n)) { bad := bad + 1; }
    n := n + 1;
  }
  Print("ABW "c); PrintIntLn(bad);
  Print("SUM "c); PrintIntLn((e_sum(p, 16) + e_adot(v, 3)) as int64);
  return 0;
}
LYX
}
# Funktionen ($2..) aus Objekt $1, die addpd tragen
mitAddpd() {
  objdump -d --no-show-raw-insn "$1" > "$T/d.s"; shift
  for f in "$@"; do awk -v f="<$f>:" 'index($0,f){p=1;next} /^$/{p=0} p' "$T/d.s" | grep -qw addpd && printf '%s ' "$f"; done
}
E_ALLE="e_sum e_dot e_hilf e_asum e_adot"
R_ALLE="r_sum r_dot r_hilf r_asum r_adot"

for art in frei strikt; do
  an=""; [ $art = frei ] && an="@fp_reassoc(true)"
  quelle "$an" > "$T/$art.lyx"
  if "$LYXC" --std-path=. "$T/$art.lyx" -o "$T/$art" > "$T/c.log" 2>&1 \
     && "$LYXC" --std-path=. --emit=obj "$T/$art.lyx" -o "$T/$art.o" >> "$T/c.log" 2>&1; then
    got=$("$T/$art" 2>&1)
    [ "$got" = "$(printf 'ABW 0\nSUM 160')" ] && ok "$art: Werte wie die unerkannte Schleife, n=0..16" || no "$art: Werte" "$got"
    ist="$(mitAddpd "$T/$art.o" $E_ALLE $R_ALLE)"
    soll=""; [ $art = frei ] && soll="$E_ALLE "
    [ "$ist" = "$soll" ] && ok "$art: addpd genau in: ${soll:-keiner Funktion}" || no "$art: addpd" "in '$ist', soll '$soll'"
  else no "$art: uebersetzt nicht" "$(grep -i error "$T/c.log" | head -3)"; fi
done

# Grenzpruefung: n = 20 auf [16]f64 muss abbrechen, auch mit Freigabe und erkannter Form.
cat > "$T/g.lyx" <<'LYX'
import std.io;
@fp_reassoc(true) fn summe(v: [16]f64, n: int64): f64 { var s: f64 := 0.0; for i := 0 to n - 1 do { s := s + v[i]; } return s; }
fn kopie(a: [16]f64, c: [16]f64, n: int64): void { for i := 0 to n - 1 do { c[i] := a[i] * a[i]; } }
fn main(): int64 {
  var v: [16]f64; var w: [16]f64; var n: int64 := 20;
  if (argc_oder() == 1) { var s: f64 := summe(v, n); PrintIntLn(s as int64); } else { kopie(v, w, n); }
  Print("DURCHGELAUFEN"c);
  return 0;
}
LYX
for w in 1 2; do
  sed "s/argc_oder()/$w/" "$T/g.lyx" > "$T/g$w.lyx"
  "$LYXC" --std-path=. --runtime-checks "$T/g$w.lyx" -o "$T/g$w" > "$T/c.log" 2>&1
  (ulimit -v 4000000; "$T/g$w" > "$T/g$w.txt" 2>&1); rc=$?
  [ -x "$T/g$w" ] && [ $rc != 0 ] && ! grep -q DURCHGELAUFEN "$T/g$w.txt" && ok "Grenzpruefung bricht ab (Fall $w, rc=$rc)" || no "Grenzpruefung Fall $w" "rc=$rc $(head -3 "$T/g$w.txt") $(tail -2 "$T/c.log")"
done

echo "---- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
