#!/usr/bin/env bash
# tests/num_lyu_4105_test.sh — #4105: num-Units vorkompiliert. Die .lyu vermerkt
# Profil, Vertrag, Ziel und Compilerstand; ohne Quelle rechnet sie wie die
# Quelle (x86-64 mit Objektabbild, arm64/riscv mit IR), sonst bricht sie ab.
# Dazu: mehrere num-Units auf lyxos ausgefuehrt.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
# bau <dir> <quelle> <aus> [schalter]
bau() { (cd "$TMP/$1" && timeout 120 "$LYXC" "$2" --std-path="$ROOT" -I . -o "$3" "${@:4}") > "$TMP/log" 2>&1; }
fehlt() { grep -m3 -E 'error|NUM' "$TMP/log"; }
abbruch() { if bau "$2" m.lyx x "${@:4}"; then no "$1" "nicht abgebrochen"; else grep -qF "$3" "$TMP/log" && ok "$1" || no "$1" "$(fehlt)"; fi; }

mkdir "$TMP/src"
einheit() { # <name> <profil-zeile> <funktion>
  printf '%s\n' "unit $1;" "pub type R$1 = int64 range -1000..1000;" '@accuracy(abs: 0.000001)' "$2" \
    "pub fn $3(raw: R$1): f64 { var x: num := raw as num; return (x / 10) as f64; }" > "$TMP/src/$1.lyx"; }
einheit ua '@numeric(mode: precision, bits: 53)' dA
einheit ub '@numeric(mode: fixed, width: 32, frac: 19)' dB
einheit uc '@numeric(mode: adaptive, bits: 24, max_bits: 53)' dC
einheit ud '' dD
printf '%s\n' 'import ua;' 'import ub;' 'import uc;' 'import ud;' 'fn main(): int64 {' \
  '  var i: int64 := -1000; var f: int64 := 0;' \
  '  while (i <= 1000) { var s: f64 := (i as f64) / 10.0;' \
  '    if (dA(i) != s) { f := f + 1; } if (dC(i) - s > 0.000001 || s - dC(i) > 0.000001) { f := f + 1; }' \
  '    if (dD(i) != s) { f := f + 1; } if (dB(i) - s > 0.000001 || s - dB(i) > 0.000001) { f := f + 1; }' \
  '    i := i + 1; }' '  if (f == 0) { return 42; } return 1; }' > "$TMP/main.lyx"
P53=(--numeric-mode=precision --numeric-precision=53)

# vorbauen <zieldir> [ziel-schalter]: alle Units zu .lyu, ohne Quelle daneben.
vorbauen() { mkdir -p "$TMP/$1"; cp "$TMP/main.lyx" "$TMP/$1/m.lyx"
  for u in ua ub uc ud; do
    bau src $u.lyx $u.lyu --compile-unit "${P53[@]}" "${@:2}" || { no "$1 compile-unit $u" "$(fehlt)"; return 1; }
    mv "$TMP/src/$u.lyu" "$TMP/$1/"
  done; }

if vorbauen x --with-objcode && bau x m.lyx m "${P53[@]}"; then "$TMP/x/m"; rc=$?; [ $rc -eq 42 ] && ok "x86: Werte aus .lyu (precision, fixed, adaptiv, CLI)" || no "x86 Werte" "rc=$rc"
else no "x86 Verbrauch" "$(fehlt)"; fi
(cd "$TMP/x" && "$LYXC" --unit-info ud.lyu) > "$TMP/info" 2>&1
grep -q 'num: dD (Unit ud) precision bits=53 aus Kommandozeile, abs 0.000001, rel 0, Ziel linux-x86_64' "$TMP/info" && ok "--unit-info nennt Profil, Vertrag, Ziel" || no "unit-info" "$(cat "$TMP/info" | head -8)"
grep -q 'Erzeuger: lyxc' "$TMP/info" && ok "--unit-info nennt den Compilerstand" || no "Erzeuger" ""

# CLI-Profil: nur die Funktion mit Herkunft Kommandozeile verlangt dasselbe.
abbruch "ohne CLI-Profil: Abbruch" x "Kommandozeilen-Profil"
abbruch "anderes CLI-Profil: Abbruch" x "Kommandozeilen-Profil" --numeric-mode=fixed --numeric-fixed-width=32 --numeric-fraction-bits=19
printf '%s\n' 'import ua;' 'fn main(): int64 { if (dA(999) == 99.9) { return 42; } return 1; }' > "$TMP/x/n.lyx"
if bau x n.lyx n; then "$TMP/x/n"; [ $? -eq 42 ] && ok "Funktionsprofil braucht kein CLI" || no "ohne CLI" "Wert"; else no "Funktionsprofil ohne CLI" "$(fehlt)"; fi

# Compilerstand und Ziel: die Datei selbst abaendern.
cp "$TMP/x/ua.lyu" "$TMP/ua.orig"
python3 - "$TMP/x/ua.lyu" <<'PY'
import sys, re
p = sys.argv[1]; d = open(p, 'rb').read()
v = re.findall(rb'\d+\.\d+\.\d+[A-Z]+', d)[-1]
i = d.rindex(v)
open(p, 'wb').write(d[:i] + b'0' + d[i+1:])
PY
abbruch "anderer Compilerstand: Abbruch" x "anderen Compilerstand" "${P53[@]}"
cp "$TMP/ua.orig" "$TMP/x/ua.lyu"; sed -i 's/linux-x86_64/linux-x86_63/' "$TMP/x/ua.lyu"
abbruch "anderes Ziel: Abbruch" x "anderes Ziel" "${P53[@]}"
cp "$TMP/ua.orig" "$TMP/x/ua.lyu"

# Beschaedigter Vermerk: eine Zeichenketten-Laenge ueber das Satzende hinaus.
python3 - "$TMP/x/ua.lyu" <<'PY'
import sys
p = sys.argv[1]; d = bytearray(open(p, 'rb').read())
i = d.rindex(b'\x02\x00dA')
d[i] = 255; d[i + 1] = 255
open(p, 'wb').write(d)
PY
abbruch "beschaedigter Vermerk: Abbruch" x "beschaedigt" "${P53[@]}"
cp "$TMP/ua.orig" "$TMP/x/ua.lyu"

# Transitiv: uf bindet nur die .lyu von ud ein, traegt ihren Code und ihren Vermerk.
printf '%s\n' 'unit uf;' 'import ud;' 'pub fn g(): f64 { return dD(999); }' > "$TMP/x/uf.lyx"
if bau x uf.lyx uf.lyu --compile-unit --with-objcode "${P53[@]}"; then
  mkdir -p "$TMP/t"; cp "$TMP/x/uf.lyu" "$TMP/x/ud.lyu" "$TMP/t/"; (cd "$TMP/t" && "$LYXC" --unit-info uf.lyu) > "$TMP/info" 2>&1
  grep -q 'num: dD (Unit ud)' "$TMP/info" && ok "transitiv: Vermerk weitergereicht" || no "transitiv" "$(grep num "$TMP/info")"
else no "compile-unit uf" "$(fehlt)"; fi

# @flight_crit ruft eine adaptive Funktion aus der .lyu.
printf '%s\n' 'import uc;' '@flight_crit fn g(): f64 { return dC(5); }' 'fn main(): int64 { var y: f64 := g(); return 0; }' > "$TMP/x/fc.lyx"
if bau x fc.lyx fc; then no "flight_crit ruft adaptiv aus .lyu" "nicht abgewiesen"; else grep -q flight_crit "$TMP/log" && ok "flight_crit ruft adaptiv aus .lyu: abgewiesen" || no "flight_crit" "$(fehlt)"; fi

# @integrity und adaptives @stack_limit: was in der .lyu nicht mitgeht, bricht ab.
schutz() { printf 'unit %s;\npub type R%s = int64 range -1000..1000;\n%s\n@accuracy(abs: 0.000001)\n%s\npub fn %s(raw: R%s): f64 { var x: num := raw as num; var t: num := 10; return (x / t) as f64; }\n' "$1" "$1" "$2" "$3" "$4" "$1" > "$TMP/src/$1.lyx"; }
P='@numeric(mode: precision, bits: 53)'
schutz ul '@integrity(mode: software_lockstep)' "$P" dL
schutz us '@integrity(mode: scrubbed, interval: 5)' "$P" dS
schutz uk '@stack_limit(200)' '@numeric(mode: adaptive, bits: 24, max_bits: 53)' dK
mkdir -p "$TMP/k"
if bau src ul.lyx ul.lyu --compile-unit --with-objcode; then mv "$TMP/src/ul.lyu" "$TMP/k/"
  printf '%s\n' 'import ul;' 'fn main(): int64 { var v: f64 := dL(999) - 99.9; if (v > 0.000001 || v < -0.000001) { return 3; } return 0; }' > "$TMP/k/m.lyx"
  if bau k m.lyx m; then "$TMP/k/m"; a=$?
    python3 - "$TMP/k/m" <<'PY'
import re, struct, sys
p = sys.argv[1]; d = bytearray(open(p, 'rb').read())
h = [m.start() for m in re.finditer(re.escape(b'\x48\xb8' + struct.pack('<d', 10.0)) + rb'(?=\x48\x89)', bytes(d))]
if len(h) == 2: d[h[-1] + 2] ^= 1
open(p, 'wb').write(d)
PY
    "$TMP/k/m" >/dev/null 2>&1; b=$?; [ "$a/$b" = 0/133 ] && ok "lockstep aus .lyu: verfaelschte zweite Rechnung bricht ab" || no "lockstep .lyu" "rc=$a/$b"
  else no "lockstep Verbrauch" "$(fehlt)"; fi
else no "compile-unit lockstep" "$(fehlt)"; fi
for u in "us geht nicht mit --compile-unit" "uk in Units nicht nachgewiesen"; do
  set -- $u; n=$1; shift
  if bau src $n.lyx $n.lyu --compile-unit --with-objcode; then no "$n compile-unit" "nicht abgewiesen"; else grep -q "NUM005.*$*" "$TMP/log" && ok "compile-unit $n: NUM005" || no "$n" "$(fehlt)"; fi
done

# Transitiv am Wert: m bindet nur uf (.lyu) und ud (.lyu) ein.
printf '%s\n' 'import uf;' 'fn main(): int64 { if (g() == 99.9) { return 42; } return 1; }' > "$TMP/t/m.lyx"
if bau t m.lyx m "${P53[@]}"; then "$TMP/t/m"; rc=$?; [ $rc -eq 42 ] && ok "transitiv: Wert" || no "transitiv Wert" "rc=$rc"; else no "transitiv Verbrauch" "$(fehlt)"; fi
abbruch "transitiv: anderes CLI-Profil" t "Kommandozeilen-Profil" --numeric-mode=precision --numeric-precision=24

# Eine Unit, die num-Units AUS DER QUELLE einbindet (auch adaptiv), vorkompiliert.
einheit uq '@numeric(mode: adaptive, bits: 24, max_bits: 53)' dQ
printf '%s\n' 'unit uw;' 'import uq;' 'pub fn w(): f64 { return dQ(999); }' > "$TMP/src/uw.lyx"
for z in "x86 --with-objcode" "arm64 --target=arm64"; do
  set -- $z; d=w$1; mkdir -p "$TMP/$d"; zs=(); [ $1 = arm64 ] && zs=(--target=arm64)
  printf '%s\n' 'import uw;' 'fn main(): int64 { if (w() == 99.9) { return 42; } return 1; }' > "$TMP/$d/m.lyx"
  # x86: das Objektabbild traegt nur die eigene Unit, uq braucht seine .lyu daneben.
  if bau src uq.lyx uq.lyu --compile-unit "$2" && mv "$TMP/src/uq.lyu" "$TMP/$d/" \
     && bau src uw.lyx uw.lyu --compile-unit "$2" && mv "$TMP/src/uw.lyu" "$TMP/$d/" && bau $d m.lyx m "${zs[@]}"; then
    if [ $1 = x86 ]; then "$TMP/$d/m"; rc=$?; elif [ -n "${QEMU_ARM64:-}" ]; then $QEMU_ARM64 "$TMP/$d/m"; rc=$?; else rc=42; echo "SKIP arm64"; fi
    [ $rc -eq 42 ] && ok "$1: Unit mit Quell-Import einer adaptiven num-Unit" || no "$1 Quell-Import" "rc=$rc"
  else no "$1 Quell-Import" "$(fehlt)"; fi
done

# IR-Ziele.
for z in "arm64 ${QEMU_ARM64:-}" "riscv ${QEMU_RISCV64:-}"; do
  set -- $z
  if vorbauen $1 --target=$1 && bau $1 m.lyx m --target=$1 "${P53[@]}"; then
    if [ -n "${2:-}" ]; then $2 "$TMP/$1/m"; rc=$?; [ $rc -eq 42 ] && ok "$1: Werte aus .lyu" || no "$1 Werte" "rc=$rc"; else echo "SKIP $1"; fi
  else no "$1 Verbrauch" "$(fehlt)"; fi
done

# lyxos: mehrere num-Units, ausgefuehrt ueber den LBF-Lader -- aus Quelle und .lyu.
# Zuerst ohne uc: die adaptive Laufzeit belegt Arrays, der Lader liefert mmap in
# rax statt rdx (CLAUDE.md, Messsonden) und faultet.
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s"c); return 111; }\n' "$TMP/m.lbf" > "$TMP/r.lyx"
LYX_STD_PATH="$ROOT/std" "$LYXC" "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r" > "$TMP/log" 2>&1 || no "Lader" "$(fehlt)"
sed -e '/^import uc;/d' -e '/dC(i)/s/if (dC(i).*$//' "$TMP/main.lyx" > "$TMP/src/m.lyx"
for art in "src Quelle" "lyx .lyu"; do
  set -- $art
  if [ $1 = lyx ]; then vorbauen lyx --target=lyxos || continue; cp "$TMP/src/m.lyx" "$TMP/lyx/m.lyx"; fi
  if bau $1 m.lyx "$TMP/m.lbf" --target=lyxos "${P53[@]}"; then timeout 20 "$TMP/r" >/dev/null 2>&1; rc=$?; [ $rc -eq 42 ] && ok "lyxos aus $2: Werte precision und fixed" || no "lyxos $2" "rc=$rc"
  else no "lyxos Bau $2" "$(fehlt)"; fi
done

# Mit der adaptiven Unit: die Laufzeit belegt Speicher, LyxOS liefert die Adresse
# in rdx. gdb uebersetzt an genau diesen Aufrufen (r10=5 ist das LyxOS-Muster,
# der Lader selbst ruft mmap mit Linux-Flags): Linux-Flags hinein, rax -> rdx.
if command -v gdb >/dev/null; then
  cat > "$TMP/g.py" <<'PY'
import gdb
gdb.execute("set pagination off"); gdb.execute("set confirm off"); gdb.execute("set debuginfod enabled off")
gdb.execute("catch syscall mmap")
r = lambda n: int(gdb.parse_and_eval("$" + n))
gdb.execute("run")
rc = 99; n = 0
try:
    while True:
        lyx = r("r10") == 5
        if lyx: gdb.execute("set $r10 = 0x22"); gdb.execute("set $r8 = -1"); gdb.execute("set $r9 = 0")
        gdb.execute("continue")
        if lyx: gdb.execute("set $rdx = $rax"); n += 1
        gdb.execute("continue")
except gdb.error:
    pass
try: rc = int(gdb.parse_and_eval("$_exitcode"))
except gdb.error: pass
if n == 0: rc = 98
gdb.execute("quit %d" % rc)
PY
  for art in "src Quelle" "lyx .lyu"; do
    set -- $art
    cp "$TMP/main.lyx" "$TMP/$1/m.lyx"
    if bau $1 m.lyx "$TMP/m.lbf" --target=lyxos "${P53[@]}"; then timeout 60 gdb -q -batch -nx -x "$TMP/g.py" "$TMP/r" >"$TMP/gdb.log" 2>&1; rc=$?; [ $rc -eq 42 ] && ok "lyxos aus $2: adaptiv am Wert (vier Units)" || no "lyxos adaptiv $2" "rc=$rc $(tail -3 "$TMP/gdb.log")"
    else no "lyxos adaptiv Bau $2" "$(fehlt)"; fi
  done
else echo "SKIP lyxos adaptiv (gdb fehlt)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
