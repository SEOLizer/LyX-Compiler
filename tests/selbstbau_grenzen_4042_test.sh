#!/usr/bin/env bash
# #4042: zwei Speicherfehler, die den Selbstbau erst bei gewachsenem Quelltext trafen.
#  1. sema las mit dem Funktions-Knotenindex einer FREMDEN Unit hinter pNodes
#     (SIGSEGV je nach Arenalage). Gemessen mit einer Sonde in sn_off: ein
#     Compiler mit Sonde darf beim gross/klein-Programm keinen Treffer melden.
#  2. codegen schrieb Sprung-Platzhalter ohne Kapazitaetspruefung hinter den
#     Codepuffer (genullte Namen). Nur an einer 2^n-Grenze sichtbar, daher hier
#     als Quelltextregel: am Puffer haengt allein cg_e8 an.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LYXC_VM_KB=$(( 8 * 1024 * 1024 )); LYXC_TIMEOUT="${LYXC_TIMEOUT:-900}"   # baut den Compiler
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0

n=$(grep -cE 'codeLen *(\+=|:= *self\.codeLen *\+)' "$ROOT/src/codegen_x86.lyx")
if [ "$n" = 1 ]; then echo "PASS codepuffer: nur cg_e8 haengt an"; else echo "FAIL codepuffer: $n Stellen erhoehen codeLen (soll 1)"; fail=1; fi

cp -r "$ROOT/src" "$ROOT/std" "$TMP/"
anker='  fn sn_off(i: int64): int64    { return self.pNodes + i \* SEMA_NODE_SIZE; }'
grep -q "^$anker\$" "$TMP/src/sema.lyx" || { echo "FAIL sonde: sn_off nicht gefunden"; exit 1; }
sed -i "s/^$anker\$/  fn sn_off(i: int64): int64 { if (i >= self.pNodeCount) { PrintStr(\"SNOFF-OOB\\\\n\"c); } return self.pNodes + i * SEMA_NODE_SIZE; }/" "$TMP/src/sema.lyx"
(cd "$TMP" && "$LYXC" src/lyxc.lyx -o sonde >build.log 2>&1) || { echo "FAIL sonde: Bau"; tail -5 "$TMP/build.log"; exit 1; }

cd "$TMP" || exit 1
{ echo 'unit gross;'; for i in $(seq 200); do echo "fn q_$i(a: int64): int64 { return a + $i; }"; done
  echo 'pub fn Spaet(a: int64): int64 { return a + 1; }'; } > gross.lyx
printf 'unit klein;\nimport gross;\npub fn Ruf(a: int64): int64 { return Spaet(a); }\n' > klein.lyx
printf 'import klein;\nfn main(): int64 { return Ruf(41); }\n' > main.lyx
./sonde main.lyx -o main >run.log 2>&1; rc=$?
./main; r=$?
oob=$(grep -c SNOFF-OOB run.log)
if [ $rc = 0 ] && [ $r = 42 ] && [ "$oob" = 0 ]; then echo "PASS knotenindex: 0 Zugriffe hinter dem Baum"; else echo "FAIL knotenindex: rc=$rc run=$r treffer=$oob"; fail=1; fi
exit $fail
