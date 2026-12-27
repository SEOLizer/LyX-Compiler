#!/usr/bin/env bash
# tests/vertragswege_4123_test.sh -- #4123: @stack_limit, @dal, @wcet und
# @overflow_check auf den Wegen, die bis 1.3.16A durchfielen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { timeout 120 "$LYXC" --std-path="$ROOT" -I . "$@" > log 2>&1; }
gut()      { local n="$1"; shift; if bau "$@"; then ok "$n"; else nok "$n: $(grep -a error log | head -3)"; fi; }
schlecht() { local n="$1" t="$2"; shift 2; if bau "$@"; then nok "$n: uebersetzt"; elif grep -aqF -- "$t" log; then ok "$n"; else nok "$n: $(grep -a error log | head -3)"; fi; }

# @stack_limit: Rekursion in @if (Modulebene und im Rumpf).
printf '@if (TARGET_LINUX) {\n@stack_limit(4096)\nfn f(a: int64): int64 { if (a > 0) { return f(a - 1); } return 0; }\n}\nfn main(): int64 { return f(1); }\n' > sm.lyx
schlecht stack_modul "Rekursion" sm.lyx -o sm
printf '@stack_limit(4096)\nfn f(a: int64): int64 { @if (TARGET_LINUX) { if (a > 0) { return f(a - 1); } } return 0; }\nfn main(): int64 { return f(1); }\n' > sr.lyx
schlecht stack_rumpf "Rekursion" sr.lyx -o sr

# @dal: importiertes Ziel.
mkdir d
u() { printf 'unit d.u;\n%spub fn g(a: int64): int64 { return a; }\n' "$1" > d/u.lyx; }
printf 'import d.u;\n@dal(A)\nfn f(a: int64): int64 { return g(a); }\nfn main(): int64 { return f(1); }\n' > da.lyx
printf 'import d.u as z;\n@dal(A)\nfn f(a: int64): int64 { PrintLn("x"c); return z.g(a); }\nfn main(): int64 { return f(1); }\n' > dz.lyx
u ''
schlecht dal_import "ohne Einstufung" da.lyx -o da
schlecht dal_alias  "ohne Einstufung" dz.lyx -o dz
# Gegenprobe: ein Methodenaufruf und ein Builtin gleichen Namens sind kein
# importiertes Ziel.
printf 'pub fn StrLen(s: pchar): int64 { return 3; }\n' >> d/u.lyx
printf 'pub type K = class { fn g(x: int64): int64 { return x; } };\n' >> d/u.lyx
printf 'import d.u;\n@dal(A)\nfn f(a: int64): int64 { var k: K := new K(); return k.g(a); }\nfn main(): int64 { return f(1); }\n' > dm.lyx
gut dal_methode dm.lyx -o dm
printf 'import d.u;\n@dal(A)\nfn f(a: int64): int64 { return StrLen("ab"c) + a; }\nfn main(): int64 { return f(1); }\n' > db.lyx
gut dal_builtin_gleichen_namens db.lyx -o db
u $'@dal(E)\n'
schlecht dal_schwaecher "weniger streng" dz.lyx -o dz
u $'@dal(A)\n'
gut dal_eingestuft da.lyx -o da
gut dal_eingestuft_alias dz.lyx -o dz   # Builtin PrintLn bleibt ausgenommen

# @wcet: alias.F() aus einer .lyu.
mkdir w
printf 'unit w.u;\n@wcet(5)\npub fn F(a: int64): int64 { return a; }\n' > w/u.lyx
printf 'import w.u as al;\n@wcet(20)\nfn f(a: int64): int64 { return al.F(a); }\nfn main(): int64 { return f(1); }\n' > wc.lyx
sed 's/@wcet(20)/@wcet(2)/' wc.lyx > wk.lyx
if bau --compile-unit --target=arm64 w/u.lyx -o w/u.lyu && rm w/u.lyx; then
  gut wcet_lyu_alias --target=arm64 wc.lyx -o wc
  schlecht wcet_lyu_alias_schranke "@wcet(2) verletzt" --target=arm64 wk.lyx -o wk
else nok "wcet_lyu: $(grep -a error log | head -3)"; fi

# @overflow_check: Argument im Unit-Rumpf und `a >> 1` in schmales Ziel.
mkdir o
cat > o/u.lyx <<'EOU'
unit o.u;
@overflow_check(true)
pub fn nimm(x: int8): int64 { return x; }
@overflow_check(true)
pub fn ruf(a: int64): int64 { return nimm(a); }
@overflow_check(true)
pub fn schieb(a: int64): int64 { var b: int8 := a >> 1; return b; }
EOU
lauf() { # name arg erwarteter_rc ziel emulator
  printf 'import o.u;\nfn main(): int64 { PrintInt(%s); return 0; }\n' "$2" > "$1.lyx"
  if ! bau $4 "$1.lyx" -o "$1"; then nok "$1$4: $(grep -a error log | head -3)"; return; fi
  timeout 20 $5 "./$1" > out 2>&1; local rc=$?
  if [ $rc = "$3" ]; then ok "$1$4"; else nok "$1$4: rc=$rc $(cat out)"; fi; rm -f "$1"; }
for z in ":" "--target=arm64:$QEMU_ARM64" "--target=riscv64:$QEMU_RISCV64"; do
  ziel=${z%%:*}; q=${z#*:}
  if [ -n "$ziel" ] && [ -z "$q" ]; then echo "HINWEIS kein qemu fuer $ziel"; continue; fi
  lauf arg_gross 'ruf(1000)' 1 "$ziel" "$q"
  lauf arg_passt 'ruf(100)' 0 "$ziel" "$q"
  lauf shr_gross 'schieb(1000)' 1 "$ziel" "$q"
  lauf shr_passt 'schieb(200)' 0 "$ziel" "$q"
done

# ebnf: die Rahmengrenze ist 256 Elemente, auch bei int8.
rahmen() { printf '@stack_limit(1)\nfn f(): int64 { var a: [%s]int8; a[0] := 0 as int8; return 0; }\nfn main(): int64 { return f(); }\n' "$1" > r.lyx; bau r.lyx -o r; grep -ao 'belegt [0-9]*' log | awk '{print $2}'; }
a=$(rahmen 256); b=$(rahmen 257)
if [ "${a:-0}" -ge 2048 ] && [ "${b:-9999}" -lt 512 ]; then ok rahmengrenze_256; else nok "rahmengrenze: 256->$a 257->$b"; fi
exit $FAIL
