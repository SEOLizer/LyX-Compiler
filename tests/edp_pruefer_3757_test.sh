#!/usr/bin/env bash
# tests/edp_pruefer_3757_test.sh -- #3757: die Pruefer selbst geprueft.
# Aufzaehlung (tests/lib/edp_aufzaehlung.py), externe Zusammenfassungen,
# Analysetiefe und Pruefung am fertigen Code. Mutationen:
# tests/edp_mutation_3757_test.sh.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
lauf() { printf '%b\n' "$1" > c.lyx; shift; rm -f c ev.json; timeout 60 "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o c "$@" > log 2>&1; }
kurz() { grep -m4 -iE 'EVID|PERF|ASSUMED|rror' log; }
hat() { if grep -qF -- "$2" log; then ok; else no "$1" "$(kurz)"; fi; }

# ── Aufzaehlung gegen die Wirkung ─────────────────────────────────────────
if command -v python3 >/dev/null && command -v strace >/dev/null && strace -o /dev/null true 2>/dev/null; then
  if timeout 900 python3 -I "$ROOT/tests/lib/edp_aufzaehlung.py" "$LYXC" "$ROOT" "$TMP" > auf.log 2>&1; then ok
  else no "Aufzaehlung" "$(tail -5 auf.log)"; fi
  cat auf.log
else
  echo "HINWEIS: python3 oder strace fehlt, Aufzaehlung nicht gelaufen"
fi

# ── Externe Zusammenfassungen: ungeprueft = ASSUMED, nie PASS ─────────────
printf 'Inhalt der Bibliothek\n' > lib.so
S=$(sha256sum lib.so | cut -d' ' -f1)
X='@cap(system.exit)\nextern fn fremd(x: int64): int64 link "libc.so.6";\n@no_heap fn f(a: int64): int64 { return fremd(a); }\nfn main(): int64 { return f(0); }'
ext() { printf '%s\n' "$1" > s.txt; lauf "$X" --external-summary=s.txt --explain-contract f; rc=$?
  if [ $rc != 0 ] && [ ! -e c ] && ! grep -q 'Status: PASS' log; then ok; else no "$2: nie PASS" "rc=$rc $(kurz)"; fi; }
ext "# Kommentar\nfremd lib.so $S x86_64-linux-sysv Team-A no_heap" "gueltig"
printf 'fremd lib.so %s x86_64-linux-sysv Team-A no_heap\n' "$S" > s.txt
lauf "$X" --external-summary=s.txt --explain-contract f
hat "gueltig: ASSUMED" "Nachweisart: ASSUMED"
hat "gueltig: Inhaltskennung in der Annahme" "ungeprueft, sha256 $S"
ext "fremd lib.so $(printf '0%.0s' {1..64}) x86_64-linux-sysv Team-A no_heap" "falscher Hash"
hat "falscher Hash gemeldet" "Zusammenfassung ungueltig fuer fremd: Inhaltskennung passt nicht"
grep -q 'ASSUMED' log && no "falscher Hash nicht ASSUMED" "$(kurz)" || ok
ext "fremd lib.so $S aarch64-linux Team-A no_heap" "fremdes Zielprofil"
hat "Zielprofil gemeldet" "Geltungsbereich (Zielprofil) passt nicht"
grep -q 'ASSUMED' log && no "Zielprofil nicht ASSUMED" "$(kurz)" || ok
for z in "fremd lib.so $S x86_64-linux-sysv Team-A no_network" "anders lib.so $S x86_64-linux-sysv Team-A no_heap"; do
  ext "$z" "ausserhalb"
  grep -q 'ASSUMED' log && no "ausserhalb des Geltungsbereichs" "$z" || ok
done
printf 'fremd lib.so\n' > s.txt; lauf "$X" --external-summary=s.txt
[ $? != 0 ] && grep -q 'Zeile 1: erwartet' log && ok || no "kaputte Zeile" "$(kurz)"
lauf "$X" --external-summary=fehlt.txt
[ $? != 0 ] && grep -q 'nicht lesbar' log && ok || no "fehlende Datei" "$(kurz)"

# ── Analysetiefe: eine tiefe Huelle ergibt nie PASS ───────────────────────
tiefe() { lauf "@no_heap fn f(a: int64): int64 { return a$(printf ' + a%.0s' $(seq 1 "$1")); }\nfn main(): int64 { return f(0); }"; }
tiefe 3 && [ -e c ] && ok || no "flacher reiner Baum: PASS" "$(kurz)"
tiefe 3000
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-003.*Baum zu tief verschachtelt' log && ok || no "tiefer reiner Baum: nie PASS" "$(kurz)"

# ── Optimierung: geprueft wird der fertige Code, in jeder Fassung ─────────
for o in "" --no-opt --gc-functions; do
  lauf '@no_heap fn f(a: int64): int64 { var x: int64[5000]; x[a] := 1; return x[3]; }\nfn main(): int64 { return f(0); }' $o
  [ $? != 0 ] && [ ! -e c ] && grep -q '@no_heap verletzt' log && ok || no "fertiger Code ${o:-Standard}" "$(kurz)"
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
