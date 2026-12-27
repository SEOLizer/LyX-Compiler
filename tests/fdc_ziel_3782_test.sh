#!/usr/bin/env bash
# tests/fdc_ziel_3782_test.sh -- #3782 FDC-15: Zielbindung arm64 und riscv64 am
# Pilot (#3775). Zu jeder Regel eine fehlerhafte Variante, die rot werden muss.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Zielvergleich nicht gelaufen"; exit 0; }
. "$(dirname "$0")/lib/qemu.sh"
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "HINWEIS: qemu fehlt, Zielvergleich nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
Z="$ROOT/tools/fdc_zielvergleich.py"
export PYTHONDONTWRITEBYTECODE=1
cp "$ROOT"/tests/fdc/pilot/*.lyx "$TMP"/; cd "$TMP" || exit 1
timeout 120 "$LYXC" --std-path="$ROOT" "$ROOT/tools/fdc_referenz.lyx" -o ref > log 2>&1 || { echo "FAIL Referenz: $(tail -3 log)"; exit 1; }
./ref --fixtures > alle.jsonl
grep '"model":"capacity/0.1"' alle.jsonl | sed 's/,"expected":.*$/}/' > kap.jsonl
grep '"model":"timeout/0.1"' alle.jsonl | sed 's/,"expected":.*$/}/' > zeit.jsonl
# z <rc> <muster> <name> <argumente...>
z() {
  local rc="$1" muster="$2" name="$3" out r; shift 3
  out="$(timeout 900 python3 -I "$Z" --std-path "$ROOT" "$@" 2>&1)"; r=$?
  [ $r = "$rc" ] && grep -qF -- "$muster" <<<"$out" && ok || no "$name" "rc=$r $out"
}
for t in arm64 riscv64; do
  for p in kap zeit; do
    z 0 "GLEICH STICHPROBE $t" "$p $t" beleg $p.lyx $p.jsonl --ziel $t --lyxc "$LYXC" --out $p.$t.json
    z 0 "GUELTIG STICHPROBE $t" "$p $t pruefen" pruefe $p.$t.json $p.lyx $p.jsonl --ziel $t --lyxc "$LYXC"
  done
done
# Invalidierung: Quelle, Eingaben, Schalter, Ziel, Laufzeit, Toolchain
sed 's/var nach: int64 := u as int64;/var nach: int64 := (u as int64) + 0;/' kap.lyx > k2.lyx; mkdir q; cp k2.lyx q/kap.lyx; cp pilot_io.lyx q/
z 1 "UNGUELTIG" "Quelle" pruefe kap.arm64.json q/kap.lyx kap.jsonl --ziel arm64 --lyxc "$LYXC"
head -100 kap.jsonl > k100.jsonl
z 1 "inputs_sha256" "Eingaben" pruefe kap.arm64.json kap.lyx k100.jsonl --ziel arm64 --lyxc "$LYXC"
z 1 "UNGUELTIG" "Optimierungsgrad" pruefe kap.arm64.json kap.lyx kap.jsonl --ziel arm64 --lyxc "$LYXC" -- -O0
z 1 "target" "Beleg eines anderen Ziels" pruefe kap.arm64.json kap.lyx kap.jsonl --ziel riscv64 --lyxc "$LYXC"
mkdir bin; printf '#!/bin/sh\n[ "$1" = --version ] && { echo "qemu-aarch64 version 0.0"; exit 0; }\nexec %s "$@"\n' "$(command -v "$QEMU_ARM64")" > "bin/$QEMU_ARM64"; chmod +x "bin/$QEMU_ARM64"
PATH="$TMP/bin:$PATH" z 1 "runtime" "Laufzeit" pruefe kap.arm64.json kap.lyx kap.jsonl --ziel arm64 --lyxc "$LYXC"
python3 -I -c 'import json;b=json.load(open("kap.arm64.json"));b["candidate"]["compiler"]["build_id"]="0"*64;json.dump(b,open("alt.json","w"))'
z 1 "candidate" "Toolchain" pruefe alt.json kap.lyx kap.jsonl --ziel arm64 --lyxc "$LYXC"

# Fehlerhafte Kandidaten: ein Uebersetzer, der nur fuer das Ziel anders baut
# boese <datei> <muster-im-quellnamen> <sed>
boese() { printf '#!/bin/sh\ncase "$*" in *--target=*) for a; do shift; case "$a" in *%s) sed "%s" "$a" > "%s/_m.lyx"; a="%s/_m.lyx";; esac; set -- "$@" "$a"; done;; esac\nexec %s "$@"\n' "$2" "$3" "$TMP" "$TMP" "$LYXC" > "$1"; chmod +x "$1"; }
boese b1 kap.lyx 's/if (u - 2 \\* n >= c) { return 2; }//'
z 1 "Kleinster Ablauf" "Abweichung mit kleinstem Ablauf" beleg kap.lyx kap.jsonl --ziel arm64 --lyxc "$TMP/b1" --out b1.json
n="$(python3 -I -c 'import json;print(len(json.load(open("b1.json"))["counterexample"]["input"].splitlines()))')"
[ "$n" = 1 ] && ok || no "Reduktion" "$n Zeilen"
boese b2 static_fabrik_3638.lyx 's/PrintInt(/PrintInt(1+/'
z 2 "gesperrt: #3638" "Vorbedingung" beleg kap.lyx kap.jsonl --ziel arm64 --lyxc "$TMP/b2" --out b2.json

# x86-64-Nachweise gelten nicht fuer ein anderes Ziel
timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP" kap.lyx -o x86 --evidence-report x86.json > log 2>&1
printf '{"target_profile":"linux-x86_64","required":[]}' > pol.json
timeout 600 python3 -I "$ROOT/tools/evidence_check.py" x86.json x86 --release pol.json -- "$LYXC" --std-path="$ROOT" -I "$TMP" kap.lyx --target=arm64 > aus 2>&1
[ $? != 0 ] && grep -q 'target_profile' aus && ok || no "x86-Bericht fuer arm64" "$(cat aus)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
