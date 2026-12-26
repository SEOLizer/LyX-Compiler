#!/usr/bin/env bash
# tests/effekt_luecken_test.sh -- Luecken der Effekt- und Capability-Analyse
# (#3663): was am Erzeugnis passiert, steht auch in --effects.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '%s\n' "$2" > "$TMP/$1.lyx"
  (cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" -I u --std-path="$ROOT" --effects -o "$1" > "$1.eff" 2>&1); }
menge() {
  bau "$1" "$2"
  local ist; ist="$(grep '^Effektmenge:' "$TMP/$1.eff")"
  if [ "$ist" = "Effektmenge: {$3}" ]; then ok "$1: {$3}"; else nok "$1: erwartet {$3}, ist: $ist"; fi
}

# Speicheranforderungen, die erst der Codegen kennt: lokales Array per mmap,
# pchar + pchar, auch in einer importierten Unit. Beide Seiten: kleines Array
# im Rahmen und leeres main fordern nichts an.
mkdir -p "$TMP/u"
printf '%s\n' 'unit uu;' 'pub fn UA(): int64 { var v: int64[1000]; v[0] := 0; return v[0]; }' > "$TMP/u/uu.lyx"
menge leer      'fn main(): int64 { return 0; }' ""
menge rahmen    'fn main(): int64 { var a: int64[4]; a[0] := 1; return a[0] - 1; }' ""
menge lokal     'fn main(): int64 { var a: int64[512]; a[0] := 1; return a[0] - 1; }' "system.memory.heap"
menge konkat    'fn j(a: pchar, b: pchar): pchar { return a + b; }
fn main(): int64 { var x: pchar := j("a"c, "b"c); return 0; }' "system.memory.heap"
menge import    'import uu;
fn main(): int64 { return UA(); }' "system.memory.heap"

menge anfangswert 'var g: pchar := "a"c + "b"c;
fn main(): int64 { return 0; }' "system.memory.heap"
menge lambda      'fn mk(): fn(int64): int64 { return fn(x: int64): int64 { var a: int64[512]; a[0] := x; return a[0]; }; }
fn main(): int64 { var f: fn(int64): int64 := mk(); return 0; }' "system.memory.heap"

# Schreibziel: mit Socket im Programm ist ein fremder Deskriptor unbekannt,
# einer aus `open` nicht; ohne Socket bleibt es fs.write.
w() { printf 'fn f(d: int64) { write(d, "x"c, 1); }\nfn main(): int64 { %s return 0; }' "$1"; }
menge fd_param       "$(w 'f(3);')" "fs.write"
menge fd_socket      "$(w 'var s: int64 := sys_socket(2, 1, 0); f(s);')" "fs.write, network.tcp.bind, network.tcp.connect, unbekannt"
menge fd_open        'fn main(): int64 { var s: int64 := sys_socket(2, 1, 0); var d: int64 := open("x"c, 1, 0); write(d, "x"c, 1); return 0; }' "fs.write, network.tcp.bind, network.tcp.connect"
menge fd_neu_belegt  'fn main(): int64 { var s: int64 := sys_socket(2, 1, 0); var d: int64 := open("x"c, 1, 0); d := s; write(d, "x"c, 1); return 0; }' "fs.write, network.tcp.bind, network.tcp.connect, unbekannt"

# Status als ganze Zeile: die Deskriptor-Annahme ist kein blankes PASS.
ergebnis() { # name zeile  (liest den letzten Bau)
  if grep -qxF "$2" "$TMP/$1.eff"; then ok "$1: $2"; else nok "$1: $(grep '^Effektergebnis' "$TMP/$1.eff")"; fi
}
bau st_annahme "$(w 'f(3);')";                     ergebnis st_annahme "Effektergebnis: PASS (ASSUMED)"
bau st_rein 'fn main(): int64 { return 0; }';     ergebnis st_rein "Effektergebnis: PASS"

# --effects auf einem anderen Ziel: laut abgewiesen und Exit-Code 1.
printf 'fn main(): int64 { var a: int64[512]; a[0] := 1; return a[0] - 1; }\n' > "$TMP/ziel.lyx"
for t in arm64 riscv64 lyxos; do
  (cd "$TMP" && timeout 120 "$LYXC" ziel.lyx --target=$t --effects -o ziel_$t > ziel.log 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'nur fuer linux-x86_64' "$TMP/ziel.log" && ! grep -q 'Effektergebnis' "$TMP/ziel.log"; then ok "--effects $t abgewiesen"
  else nok "--effects $t: rc=$rc"; fi
done

# read auf fd 0 braucht fs.read; unter system.exit allein endet es mit SIGSYS.
menge stdin 'fn main(): int64 { var p: int64 := 0; return read(0, p as pchar, 0); }' "fs.read"
bau stdinl '@capabilities([system.exit])
fn main(): int64 { var p: int64 := 0; var x: int64 := read(0, p as pchar, 0); return 0; }'
{ (cd "$TMP" && ./stdinl </dev/null >/dev/null 2>&1); rc=$?; } 2>/dev/null
if [ $rc -eq 159 ]; then ok "read(0) ohne fs.read endet mit SIGSYS"; else nok "read(0) unter system.exit: rc=$rc"; fi

# system.memory.heap ist deklarierbar und wirkt wie system.exit (bytegleich);
# Gegenseite: system.rand aendert den Filter.
for c in system.exit system.memory.heap system.rand; do
  bau "h_$c" "@capabilities([$c])
fn main(): int64 { var a: int64[512]; a[0] := 1; return a[0] - 1; }"
done
if cmp -s "$TMP/h_system.exit" "$TMP/h_system.memory.heap" && ! cmp -s "$TMP/h_system.exit" "$TMP/h_system.rand"; then
  ok "system.memory.heap aendert den Filter nicht"
else nok "system.memory.heap: Erzeugnis weicht ab oder Gegenprobe greift nicht"; fi

# path: beschraenkt auch das Kuerzen (Landlock TRUNCATE, ABI 3).
mkdir -p "$TMP/ok" "$TMP/nein"; echo hallo > "$TMP/ok/a"; echo hallo > "$TMP/nein/a"
bau kuerzen "@capabilities([fs.read, fs.write(path: \"$TMP/ok\")])
fn main(): int64 {
  var r: int64 := truncate(\"$TMP/ok/a\"c, 1);
  var s: int64 := truncate(\"$TMP/nein/a\"c, 1);
  return 0;
}"
"$TMP/kuerzen" 2>/dev/null
if [ "$(wc -c < "$TMP/ok/a")" -eq 1 ] && [ "$(wc -c < "$TMP/nein/a")" -eq 6 ]; then
  ok "truncate wirkt nur unter path:"
elif ! strace -e trace=landlock_create_ruleset "$TMP/kuerzen" 2>&1 | grep -q 'VERSION) = \([3-9]\|[1-9][0-9]\)'; then echo "HINWEIS Kernel ohne Landlock-ABI 3: truncate nicht pruefbar"
else nok "truncate: ok=$(wc -c < "$TMP/ok/a") nein=$(wc -c < "$TMP/nein/a")"; fi

# Kernel unter ABI 3 (per strace vorgetaeuscht): das Bit faellt heraus, das
# Programm startet.
if command -v strace >/dev/null 2>&1; then
  strace -f -o "$TMP/abi.st" -e trace=landlock_create_ruleset,landlock_add_rule \
    -e inject=landlock_create_ruleset:retval=2:when=1 "$TMP/kuerzen" 2>/dev/null; rc=$?
  if [ $rc -eq 0 ] && grep -q 'handled_access_fs=' "$TMP/abi.st" && ! grep -q 'TRUNCATE' "$TMP/abi.st"; then
    ok "unter ABI 3 ohne TRUNCATE gestartet"
  else nok "ABI 2: rc=$rc $(grep -m3 landlock "$TMP/abi.st")"; fi
else echo "HINWEIS strace fehlt: ABI-2-Zweig nicht pruefbar"; fi

# Zweites @capabilities an derselben Deklaration: Fehler statt still verworfen.
for fall in '@capabilities([fs.read])
@capabilities([system.exit])
fn main(): int64 { return 0; }' \
  'type K = class {
  @capabilities([fs.read])
  @capabilities([system.exit])
  fn m(): void { }
};
fn main(): int64 { return 0; }' \
  '@cap(system.exit)
@cap(system.time)
extern fn getpid(): int32 link "libc.so.6";
fn main(): int64 { return 0; }'; do
  bau doppelt "$fall"
  if [ $? -ne 0 ] && grep -q 'CDC005' "$TMP/doppelt.eff"; then ok "doppeltes @capabilities ist CDC005"
  else nok "doppeltes @capabilities: $(head -3 "$TMP/doppelt.eff")"; fi
done

exit $FAIL
