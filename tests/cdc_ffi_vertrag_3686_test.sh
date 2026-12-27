#!/usr/bin/env bash
# tests/cdc_ffi_vertrag_3686_test.sh -- #3686: fremde extern fn mit Vertrag (Bibliothekshash,
# Effektbeschreibung) in --flow-trust: hoechstens PASS (ASSUMED), ohne passenden Vertrag offen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v gcc >/dev/null 2>&1 || { echo "HINWEIS: gcc fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: rc $RC $(grep -a -m6 -e CDC -e LYX -e rror -e ASSUMED "$TMP/p.log")"; FAIL=1; }
cd "$TMP" || exit 1
printf 'long foo_add(long a, long b) { return a + b; }\n' > foo.c
gcc -shared -fPIC -o libfoo.so foo.c || exit 1
SHA="$(sha256sum libfoo.so | cut -d' ' -f1)"
C="contract foo_add link=libfoo.so lib=libfoo.so sha256=$SHA abi=sysv64 params=2 owner=team-a"
pol() { printf '%s\n' "$@" > policy; }
src() { printf '%b\n' '@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "libfoo.so";\n'"${1:-}"'fn main(): int64 { if (foo_add(40, 2) == 42) { return 0; } return 1; }' > p.lyx; }
bau() { rm -f p; timeout 120 "$LYXC" p.lyx --std-path="$ROOT" -o p "$@" > p.log 2>&1; RC=$?; }
mit() { bau --capability-profile=strict --flow-trust=policy "$@"; }
# geht NAME MUSTER: gebaut, Muster vorhanden, Programm laeuft.
geht() { if [ $RC = 0 ] && grep -aqF -- "$2" p.log && LD_LIBRARY_PATH="$TMP" timeout 20 ./p; then ok "$1"; else nok "$1"; fi; }
faellt() { if [ $RC != 0 ] && [ ! -e p ] && grep -aqF -- "$2" p.log; then ok "$1"; else nok "$1"; fi; }

src
bau --capability-profile=strict; faellt ohne_vertrag "UNPROVEN extern-Aufruf (FFI) 'foo_add'"
pol "$C effects=none"
mit; geht vertrag "CDC-Ergebnis: PASS (ASSUMED)"
if grep -aqF "ASSUMED extern 'foo_add' nach Vertrag owner=team-a lib_sha256=$SHA" p.log; then ok vertrag_genannt; else nok vertrag_genannt; fi
pol "$C"                                    # IFC-Vertrag ohne effects= zaehlt nicht
mit; faellt ohne_effects "CDC004"
pol "${C/$SHA/${SHA//[0-9a-f]/0}} effects=none"
mit; faellt hash "CDC004"
if grep -aq 'warning: LYX-IFC-016' p.log; then ok hash_gemeldet; else nok hash_gemeldet; fi
pol "${C/link=libfoo.so/link=libbar.so} effects=none"; mit; faellt link "CDC004"
pol "${C/params=2/params=1} effects=none"; mit; faellt params "CDC004"
cp libfoo.so anders.so
pol "${C/lib=libfoo.so/lib=anders.so} effects=none"; mit; faellt datei_andere_bibliothek "CDC004"
pol "$C effects=fs.gibtsnicht"; mit; faellt effects_name "LYX-IFC-015"
# die Effektbeschreibung wird gegen @capabilities und @forbid geprueft
pol "$C effects=fs.write"
mit; faellt recht_fehlt "CDC003: Effekt ohne Recht: fs.write"
src '@capabilities([fs.write])\n'; mit; geht recht_da "CDC-Ergebnis: PASS (ASSUMED)"
src; { printf '@forbid([fs.write])\n'; cat p.lyx; } > q.lyx; cp q.lyx p.lyx; mit; faellt verboten "CDC001"
src; pol "$C effects=none"
bau --flow-trust=policy; faellt ohne_verbraucher "LYX-IFC-009"
# @no_heap: die Annahme ist kein Beweis
src '@no_heap\n'; bau --capability-profile=audit --flow-trust=policy
if grep -aqF 'LYX-PERF-003' p.log; then ok no_heap_kein_beweis; else nok no_heap_kein_beweis; fi
# JSON-Bericht nennt Eigentuemer und Hash src; mit --capability-report=b.json if grep -q "\"owner\": \"team-a\"" b.json && grep -q "lib_sha256=$SHA" b.json; then ok bericht; else nok bericht; fi # --effects liest den Vertrag auch ohne Profil bau --effects --flow-trust=policy if grep -aqF "Effektergebnis: PASS (ASSUMED)" p.log && grep -aqF "nach Vertrag owner=team-a" p.log; then ok effects; else nok effects; fi # @no_network: auch mit effects=none nicht bewiesen src "@no_network\\n"; bau --capability-profile=audit --flow-trust=policy if grep -aqF "LYX-PERF-003" p.log; then ok no_network_kein_beweis; else nok no_network_kein_beweis; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
