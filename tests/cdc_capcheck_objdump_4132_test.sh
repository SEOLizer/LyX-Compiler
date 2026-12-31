#!/usr/bin/env bash
# tests/cdc_capcheck_objdump_4132_test.sh -- #4132: lyxc-capcheck teilt den
# Befehlsdekodierer mit lyxc; tools/befehlsgrenzen.sh haelt jeden gelesenen
# Befehl gegen GNU objdump.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v objdump >/dev/null 2>&1 || { echo "HINWEIS: objdump fehlt"; exit 0; }
[ "$(uname -m)" = x86_64 ] || { echo "HINWEIS: nur x86-64"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
(cd "$ROOT" && ulimit -v 8000000 && timeout 300 "$LYXC" src/tools/capcheck/lyxc_capcheck.lyx -I . --std-path="$ROOT" -o "$TMP/capcheck" > "$TMP/log" 2>&1) \
  || { nok bau_capcheck "$(grep -a error "$TMP/log" | head -3)"; exit 1; }
cd "$TMP" || exit 1
lese() {   # lese NAME: angenommen und Befehlsliste in NAME.bef
  (ulimit -v 4000000; timeout 120 ./capcheck --artifact "$1" --report "$1.json" --policy "$1.pol" --require-pass --befehle > "$1.bef" 2>&1) \
    && grep -qx ANGENOMMEN "$1.bef" || nok "$1_angenommen" "$(grep -v ^befehl "$1.bef" | head -4)"
}
cat > a.lyx <<'LYX'
@capabilities([fs.read(path: "/etc")])
import std.fs;
fn main(): int64 { var b: int64 := alloc(64); if (ReadFile("/etc/hostname"c, b as pchar, 63) > 0) { return 0; } return 1; }
LYX
printf 'fs.read /etc\n' > a.pol
cat > g.lyx <<'LYX'
@capabilities([system.exit])
fn f(x: f64): f64 { var s: f64 := 0.0; var i: int64 := 0; while (i < 100) { s := s + x * (i as f64); i := i + 1; } return s; }
fn main(): int64 {
  var a: array<int64> := [];
  var i: int64 := 0;
  while (i < 50) { push(a, i * 7 / 3); i := i + 1; }
  var sum: int64 := 0;
  for k := 0 to 49 do { sum := sum + a[k] % 5; }
  PrintInt(sum); PrintFloat(f(1.5)); PrintStr("\n"c);
  return 0;
}
LYX
printf 'system.exit\n' > g.pol
for n in a g; do
  timeout 300 "$LYXC" "$n.lyx" --std-path="$ROOT" --capability-profile=strict --capability-report="$n.json" -o "$n" > log 2>&1 || { nok "bau_$n" "$(grep -a 'error\|CDC' log | head -3)"; continue; }
  lese "$n"
  if bash "$ROOT/tools/befehlsgrenzen.sh" "$n" "$n.bef" > aus 2>&1; then ok "${n}_grenzen_gleich"
  else nok "${n}_grenzen_gleich" "$(head -3 aus)"; fi
done
# Gegenprobe: eine um 1 falsche Laenge in beide Richtungen faellt auf.
for d in 1 -1; do
  awk -v d="$d" '$1=="befehl" && !g && $3>1 { $3+=d; g=1 } { print }' a.bef > falsch.bef
  if ! bash "$ROOT/tools/befehlsgrenzen.sh" a falsch.bef > aus 2>&1 && grep -q 'weicht von objdump ab' aus; then ok "laenge${d}_erkannt"
  else nok "laenge${d}_erkannt" "$(head -3 aus)"; fi
done
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
