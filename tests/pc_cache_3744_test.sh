#!/usr/bin/env bash
# tests/pc_cache_3744_test.sh -- #3744: Zwischenspeicher der Variantensuche.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { rm -f p; timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP" p.lyx -o p --perf-search=bounded --perf-cache=c --explain-performance "$@" > log 2>&1; }
stand() { grep -m1 -o 'cache: .*' log; }
erwarte() { # name, Cache-Stand
  [ "$(stand)" = "cache: $2" ] && ./p && ok || no "$1" "$(stand) $(grep -m3 error log)"
}
schreib() { # grenze
  cat > p.lyx <<E
import helfer;
@performance(max_code_size: $1)
fn calculate(data: int64): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s + null_(); }
fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); poke64(p + 8, 5); return calculate(p) - 5; }
E
}
printf 'unit helfer;\npub fn null_(): int64 { return 0; }\n' > helfer.lyx

schreib 500; baue; erwarte "kalt" verfehlt
cp p p.kalt
baue; erwarte "warm" Treffer
cmp -s p p.kalt && ok || no "gleiches Image" "weicht ab"
schreib 400; baue; erwarte "nur Grenze" "Grenzen neu bewertet"
grep -q 'schrumpft: .* -> ' log && ok || no "Reserve" "$(grep -i reserve log)"
printf 'unit helfer;\npub fn null_(): int64 { return 1 - 1; }\n' > helfer.lyx
baue; erwarte "Abhaengigkeit" verfehlt
baue -O2; erwarte "Option" verfehlt
printf 'id = a\nversion = 1\narch = x86_64\ncost.default = 1\ncost.mem = 4\ncost.mul = 3\ncost.div = 30\ncost.branch = 2\ncost.call = 5\ncost.simd = 1\n' > prof
baue --target-profile=prof; erwarte "Profil neu" verfehlt
baue --target-profile=prof; erwarte "Profil warm" Treffer
sed -i 's/cost.mem = 4/cost.mem = 5/' prof; baue --target-profile=prof; erwarte "Profil geaendert" verfehlt
echo "# leer" > m1; baue --perf-messung=m1; erwarte "Korpus" verfehlt
echo "# anders" > m1; baue --perf-messung=m1; erwarte "Korpus geaendert" verfehlt
# zu enge Grenze aus Rohwerten: neu bauen, nicht aus dem Cache urteilen
schreib 100; baue; [ $? != 0 ] && grep -q 'LYX-PERF-005' log && [ ! -f p ] && ok || no "005" "$(grep -m3 error log)"
# verfaelschter Cache erzeugt nie PASS: Grenze verletzt bleibt Abbruch
echo Muell > c; schreib 500; baue; erwarte "defekter Cache" verfehlt
# Schnellmodus: nur der letzte Gewinner, als unvollstaendig gemeldet
printf 'unit helfer;\npub fn null_(): int64 { return 2 - 2; }\n' > helfer.lyx
baue --perf-fast && ./p && grep -q 'Schnellmodus' log && grep -q 'search_complete: false' log && ok || no "schnell" "$(grep -E 'search|Gew|error' log)"
timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP" p.lyx -o q --perf-cache=c > log 2>&1; [ $? != 0 ] && grep -q 'LYX-PERF-001' log && ok || no "ohne Suche" "$(head -2 log)"

# eine nur als .lyu vorhandene Abhaengigkeit gehoert zum Schluessel
mkdir bib
lyu() { printf 'unit nur;\npub fn %s(): int64 { return 1; }\n' "$1" > nur.lyx; timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit nur.lyx -o bib/nur.lyu > lyu.log 2>&1; mv nur.lyx nur.weg; }
sed -i '1s/^/import nur;\n/' p.lyx
lyu n_; rm c; baue -I "$TMP/bib"; erwarte "lyu kalt" verfehlt
baue -I "$TMP/bib"; erwarte "lyu warm" Treffer
lyu m_; baue -I "$TMP/bib"; erwarte "lyu geaendert" verfehlt
# Ohne --with-objcode traegt eine .lyu keine Ruempfe (ein geaenderter Rumpf
# ergibt dieselbe Datei, also zu Recht Treffer). Mit Objektcode zaehlt er.
obj() { printf 'unit nur;\npub fn m_(): int64 { return %s; }\n' "$1" > nur.lyx; timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit --with-objcode nur.lyx -o bib/nur.lyu > lyu.log 2>&1; mv nur.lyx nur.weg; }
obj 1; baue -I "$TMP/bib"; baue -I "$TMP/bib"; erwarte "Objektcode warm" Treffer
obj 2; baue -I "$TMP/bib"; erwarte "Objektcode geaendert" verfehlt
for s in --perf-kandidaten=. --perf-auftrag=auf; do
  baue -I "$TMP/bib" $s; [ $? != 0 ] && grep -q 'LYX-PERF-001.*vertraegt sich nicht' log && ok || no "$s" "$(grep -m2 error log)"
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
