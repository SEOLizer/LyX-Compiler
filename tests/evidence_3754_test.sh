#!/usr/bin/env bash
# tests/evidence_3754_test.sh -- #3754: lyx.evidence/1.0, deterministisch und
# ans Erzeugnis gebunden (1 Byte geaendert -> STALE).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, evidence-Pruefer nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
P="$ROOT/tools/evidence_check.py"
cd "$TMP" || exit 1

printf 'unit u;\npub fn w(): int64 { return 1; }\n' > u.lyx
printf 'import u;\n@stack_limit(4096) fn f(): int64 { return 3; }\n@wcet(1000) fn g(): int64 { return 2; }\nfn main(): int64 { return f() + g() + w(); }\n' > c.lyx
bau() { "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o c "$@" > log 2>&1; }

bau --evidence-report a.json || no "Bau" "$(tail -3 log)"
cp c c.erst
bau --evidence-report b.json || no "Bau 2" "$(tail -3 log)"
if cmp -s a.json b.json && [ -s a.json ]; then ok; else no "deterministisch" "$(diff a.json b.json | head -4)"; fi
r="$(python3 "$P" a.json c)"; if [ $? -eq 0 ]; then ok; else no "Schema+Hash" "$r"; fi
if grep -qF "\"artifact_sha256\": \"$(sha256sum c | cut -d' ' -f1)\"" a.json; then ok; else no "Hash = sha256sum" "$(grep artifact a.json)"; fi
for s in '"path": "c.lyx", "sha256": "'"$(sha256sum c.lyx | cut -d' ' -f1)"'"' \
         '"path": "unit:u", "sha256": "'"$(sha256sum u.lyx | cut -d' ' -f1)"'"' \
         '"id": "c.f/stack_limit"' '"id": "c.g/wcet"' '"name": "linux-x86_64"'; do
  if grep -qF -- "$s" a.json; then ok; else no "Inhalt $s" "fehlt"; fi
done
# @stack_limit ist nie STATIC_BOUND (untere Schranke, #3820)
z="$(python3 -c 'import json;print([(p["status"],p["evidence_kind"]) for p in json.load(open("a.json"))["obligations"] if p["kind"]=="stack_limit"])')"
case "$z" in *STATIC_BOUND*|*PASS*|"[]") no "stack_limit" "$z";; *) ok;; esac
# 1 Byte aendern, Laenge gleich
cp c c.falsch; n=$(( $(stat -c %s c) - 1 )); b=$(od -An -tu1 -j $n -N1 c | tr -d ' ')
printf "\\$(printf '%03o' $(( (b + 1) % 256 )))" | dd of=c.falsch bs=1 seek=$n conv=notrunc 2>/dev/null
r="$(python3 "$P" a.json c.falsch)"; rc=$?
if [ $rc -eq 1 ] && case "$r" in STALE*) true;; *) false;; esac; then ok; else no "STALE" "rc=$rc $r"; fi
# Bericht mit fehlendem Feld ist kein Bericht
sed 's/"model_version": [0-9]*, //' a.json > kaputt.json
python3 "$P" kaputt.json c > /dev/null; if [ $? -eq 2 ]; then ok; else no "Schemapruefung" "rc != 2"; fi
# laut statt still
bau --evidence-report; [ $? -ne 0 ] && grep -q "braucht einen Pfad" log && ok || no "ohne Pfad" "$(tail -2 log)"
bau --evidence-report /gibt/es/nicht.json; [ $? -ne 0 ] && grep -q "nicht schreibbar" log && ok || no "Schreibfehler" "$(tail -2 log)"
# .lyu-Eingabe steht in den Quellen
printf 'unit k;\npub con K: int64 := 1;\n' > k.lyx; printf 'import k;\nfn main(): int64 { return K; }\n' > c2.lyx
mkdir lyu && "$LYXC" --std-path="$ROOT" --compile-unit k.lyx -o lyu/k.lyu > log 2>&1 && mv k.lyx k.quelle \
  && "$LYXC" --std-path="$ROOT" -I "$TMP/lyu" c2.lyx -o c2 --evidence-report l.json > log 2>&1
if grep -qF "\"path\": \"lyu:k\", \"sha256\": \"$(sha256sum lyu/k.lyu | cut -d' ' -f1)\"" l.json 2>/dev/null; then ok; else no ".lyu-Quelle" "$(tail -3 log)"; fi

# offene Huelle: die @wcet-Schranke ist kein PASS
printf 'type K = class { x: int64; virtual @wcet(10) fn m(): int64 { return 1; } };\n@wcet(1000) fn f(k: K): int64 { return k.m(); }\nfn main(): int64 { var k: K := new K(); return f(k); }\n' > w.lyx
"$LYXC" --std-path="$ROOT" w.lyx -o w --evidence-report w.json > log 2>&1
z="$(python3 -c 'import json;print([(p["status"],p["open"]) for p in json.load(open("w.json"))["obligations"] if p["symbol"]=="f"])')"
case "$z" in *"'PASS'"*) no "wcet offen" "$z";; *"UNPROVEN"*"virtueller"*) ok;; *) no "wcet offen" "$z $(tail -2 log)";; esac
# #3731: @wcet mit asm wird abgewiesen statt mit Schranke 0 angenommen
printf '@wcet(1000) fn f(): int64 { asm { nop; } return 1; }\nfn main(): int64 { return f(); }\n' > a.lyx
rm -f a; "$LYXC" --std-path="$ROOT" a.lyx -o a > log 2>&1; [ $? != 0 ] && [ ! -e a ] && grep -q 'Inline-Assembler hat keine Schranke' log && ok || no "wcet asm" "$(tail -2 log)"
# Weg ohne Vertragssammlung: laut, kein leerer Bericht
printf 'pub fn main(a: Tensor[2,f32], b: Tensor[2,f32]): Tensor[2,f32] { return a + b; }\n' > s.lyx
"$LYXC" --std-path="$ROOT" --target=stablehlo s.lyx -o s.mlir --evidence-report s.json > log 2>&1; rc=$?
if [ $rc -ne 0 ] && [ ! -f s.json ] && grep -q "sammelt keine Vertraege" log; then ok; else no "kein leerer Bericht" "rc=$rc $(tail -2 log)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
