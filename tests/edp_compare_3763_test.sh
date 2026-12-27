#!/usr/bin/env bash
# tests/edp_compare_3763_test.sh -- #3763: Verhaltensvergleich gegen eine
# fixierte Referenz. Referenz ist ein echter Commit in einem Wegwerf-Repository.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
command -v python3 >/dev/null && command -v git >/dev/null || { echo "HINWEIS: python3/git fehlt, Vergleich nicht geprueft"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
C="$ROOT/tools/behaviour_compare.py"; P="$ROOT/tools/evidence_check.py"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
mkdir "$TMP/r"; cd "$TMP/r" || exit 1
g() { git -c user.name=t -c user.email=t@example.invalid "$@"; }

# Referenz: je Fall eine Funktion
cat > p.lyx <<'EOT'
var z: int64 := 0;
@preserve_behaviour("v1") fn gleich(a: uint8): int64 { return (a as int64) * 2; }
@preserve_behaviour("v1") fn ueber(a: uint8, b: uint8): int64 { return (a as int64) + (b as int64); }
@preserve_behaviour("v1") fn weit(a: int64): int64 { return a * 3; }
@preserve_behaviour("v1") fn teil(a: uint8): int64 { if (a == 0) { return 0; } return 1000 / (a as int64); }
@preserve_behaviour("v1") fn zufall(a: uint8): int64 { return a as int64; }
fn main(): int64 { return gleich(0) + ueber(0, 0) + weit(0) + teil(0) + zufall(0) - z; }
EOT
sed -i '/^var z/d; s/ - z; }/; }/' p.lyx
g init -q . && g add p.lyx && g commit -qm ref || { echo "FAIL git"; exit 1; }
COMMIT="$(git rev-parse HEAD)"
timeout 120 "$LYXC" "--std-path=$ROOT" p.lyx -o "$TMP/ref" --evidence-report "$TMP/ref.json" > "$TMP/log" 2>&1 || { echo "FAIL Bau: $(tail -3 "$TMP/log")"; exit 1; }
# refs <ziel> <python-anweisung auf e>
refs() { python3 -I -c 'import json,sys
b=json.load(open(sys.argv[3])); e={"commit":sys.argv[4],"source":"p.lyx","artifact_sha256":b["subject"]["artifact_sha256"],
 "compiler_build_id":b["compiler"]["build_id"],"options":[],"reason":"Ausgangsstand"}
exec(sys.argv[2]); json.dump({"references":{"v1":e}},open(sys.argv[1],"w"))' "$1" "${2:-}" "$TMP/ref.json" "$COMMIT"; }
refs "$TMP/v.json"

# Kandidat
sed -i 's|return (a as int64) \* 2;|return (a as int64) + (a as int64);|
s|return (a as int64) + (b as int64);|var s: uint8 := a + b; return s as int64;|
s|return a \* 3;|return a + a + a;|
s|if (a == 0) { return 0; } return 1000 / (a as int64);|return 1000 / (a as int64);|
s|return a as int64; }$|return (a as int64) + (Random() % 1); }|' p.lyx
cmp() { timeout 600 python3 -I "$C" p.lyx "$1" --lyxc "$LYXC" --std-path "$ROOT" > "$TMP/aus" 2>&1; }
hat() { grep -qE -- "$2" "$TMP/aus" && ok || no "$1" "$(cat "$TMP/aus")"; }

cmp "$TMP/v.json"; [ $? = 1 ] && ok || no "rc bei Abweichung" "$(cat "$TMP/aus")"
hat "gleichwertiger Umbau vollstaendig" '^PASS EXHAUSTIVE p.gleich/preserve_behaviour Eingaben: 256 von 256'
hat "Ueberlauf mit Eingabe" "^FAIL EXHAUSTIVE p.ueber/preserve_behaviour ueber\(1, 255\): Referenz 'R 256', Kandidat 'R 0'"
hat "Stichprobe ist TESTED" '^UNPROVEN TESTED p.weit/preserve_behaviour'
hat "Fehlerpfad" "^FAIL EXHAUSTIVE p.teil/preserve_behaviour teil\(0\): Referenz 'R 0', Kandidat 'abbruch rc=-?[0-9]+'"
hat "nichtdeterministisch" '^UNPROVEN None p.zufall/preserve_behaviour .*(nichtdeterministisch|Effekte)'
grep -q STATIC_PROOF "$TMP/aus" && no "nie STATIC_PROOF" "$(cat "$TMP/aus")" || ok
# Referenz: nur voller Commit, Hash und Compiler muessen passen, Grund ist Pflicht
for m in 'e["commit"]="master"' 'e["commit"]=e["commit"][:12]' 'e["artifact_sha256"]="0"*64' 'e["compiler_build_id"]="x"' 'e["reason"]=" "'; do
  refs "$TMP/m.json" "$m"; cmp "$TMP/m.json"
  grep -q '^PASS' "$TMP/aus" && no "Referenz $m" "$(cat "$TMP/aus")" || hat "Referenz $m" '^UNPROVEN None p.gleich/.*(Commit|Artefakthash|Compiler|Begruendung)'
done
# Domaene einschraenken: dann vollstaendig
refs "$TMP/d.json" 'e["domain"]={"ueber":{"a":[0,100],"b":[0,100]}}'
cmp "$TMP/d.json"; hat "Domaene" '^PASS EXHAUSTIVE p.ueber/preserve_behaviour Eingaben: 10201 von 10201'
# Modulvariable: hoechstens TESTED, Zustandsabweichung wird gemeldet
rm -rf "$TMP/s"; mkdir "$TMP/s"; cd "$TMP/s"
printf 'var z: int64 := 0;\n@preserve_behaviour("v1") fn zaehl(a: uint8): int64 { z := z + 1; return a as int64; }\nfn main(): int64 { return zaehl(0); }\n' > p.lyx
g init -q . && g add p.lyx && g commit -qm ref; COMMIT="$(git rev-parse HEAD)"
timeout 120 "$LYXC" "--std-path=$ROOT" p.lyx -o "$TMP/ref" --evidence-report "$TMP/ref.json" > "$TMP/log" 2>&1
refs "$TMP/s.json"
cmp "$TMP/s.json"; hat "Modulvariable nur TESTED" '^UNPROVEN TESTED p.zaehl'
sed -i 's|z := z + 1;|z := z + 2;|' p.lyx
cmp "$TMP/s.json"; hat "Zustand abweichend" "^FAIL .*zaehl\(0\): Referenz 'R 0 1', Kandidat 'R 0 2'"

# Freigabe: der Pruefer vergleicht selbst
rm -rf "$TMP/f"; mkdir "$TMP/f"; cd "$TMP/f"
printf '@preserve_behaviour("v1") fn gleich(a: uint8): int64 { return (a as int64) * 2; }\nfn main(): int64 { return gleich(0); }\n' > p.lyx
g init -q . && g add p.lyx && g commit -qm ref; COMMIT="$(git rev-parse HEAD)"
BAU=("$LYXC" "--std-path=$ROOT" p.lyx)
timeout 120 "${BAU[@]}" -o "$TMP/ref" --evidence-report "$TMP/ref.json" > "$TMP/log" 2>&1
refs "$TMP/f.json"
printf '{"target_profile":"linux-x86_64","required":["p.gleich/preserve_behaviour"]}' > "$TMP/pol.json"
frei() { timeout 120 "${BAU[@]}" -o p --evidence-report r.json > "$TMP/log" 2>&1; timeout 600 python3 -I "$P" r.json p --release "$TMP/pol.json" "$@" -- "${BAU[@]}" > "$TMP/aus" 2>&1; }
frei --behaviour "$TMP/f.json"; [ $? = 0 ] && ok || no "Freigabe mit Vergleich" "$(cat "$TMP/aus")"
frei; [ $? = 1 ] && ok || no "ohne Vergleich gesperrt" "$(cat "$TMP/aus")"
sed -i 's|\* 2;|* 3;|' p.lyx
frei --behaviour "$TMP/f.json"; [ $? = 1 ] && grep -q 'Status FAIL' "$TMP/aus" && ok || no "Abweichung sperrt" "$(cat "$TMP/aus")"

# Fehlfreigaben: Schalter und Ziel des Release, Rahmung der Ausgabe, Importe
fall() { rm -rf "$TMP/x"; mkdir "$TMP/x"; cd "$TMP/x" || exit 1; printf "$1" > p.lyx; [ -n "${2:-}" ] && printf "$2" > zaehl.lyx
  g init -q . && g add . && g commit -qm ref; COMMIT="$(git rev-parse HEAD)"; BAU=("$LYXC" "--std-path=$ROOT" p.lyx)
  timeout 120 "${BAU[@]}" -o "$TMP/ref" --evidence-report "$TMP/ref.json" > "$TMP/log" 2>&1; refs "$TMP/x.json"; }
fall '@preserve_behaviour("v1") fn gleich(a: uint8): int64 { return a as int64; }\nfn main(): int64 { return gleich(0); }\n'
printf '{"target_profile":"linux-x86_64","required":[]}' > "$TMP/pol.json"
for s in --target=arm64 -O0; do
  timeout 120 "${BAU[@]}" $s -o p --evidence-report r.json > "$TMP/log" 2>&1
  timeout 600 python3 -I "$P" r.json p --release "$TMP/pol.json" --behaviour "$TMP/x.json" -- "${BAU[@]}" $s > "$TMP/aus" 2>&1
  [ $? != 0 ] && ! grep -q '^VERGLEICH PASS' "$TMP/aus" && grep -q '^VERGLEICH UNPROVEN' "$TMP/aus" && ok || no "Release $s ohne passende Referenz" "$(cat "$TMP/aus")"
done
fall '@preserve_behaviour("v1") fn druck(a: uint8): int64 { PrintStr("R 1\\n"); return 1; }\nfn main(): int64 { return 0; }\n'
cmp "$TMP/x.json"; hat "Ausgabe wie ein Rahmen, gleich" '^PASS EXHAUSTIVE p.druck'
sed -i 's|return 1; }|return 2; }|' p.lyx; cmp "$TMP/x.json"; hat "Ausgabe wie ein Rahmen verdeckt nichts" '^FAIL .*druck\(0\)'
fall '@preserve_behaviour("v1") fn leer(a: uint8): int64 { PrintStr("x"); return 1; }\nfn main(): int64 { return 0; }\n'
cmp "$TMP/x.json"; hat "Ausgabe ohne Zeilenende" '^PASS EXHAUSTIVE p.leer'
sed -i 's|PrintStr("x");|PrintStr("x\\n");|' p.lyx; cmp "$TMP/x.json"; hat "ein Zeilenende mehr" '^FAIL .*leer\(0\)'
fall 'import zaehl;\n@preserve_behaviour("v1") fn n(a: uint8): int64 { return naechst(); }\nfn main(): int64 { return 0; }\n' 'unit zaehl;\nvar z: int64 := 0;\npub fn naechst(): int64 { z := z + 1; return 1; }\n'
cmp "$TMP/x.json"; hat "importierter Zustand nur TESTED" '^UNPROVEN TESTED p.n/'

cd "$TMP/f" || exit 1
BAU=("$LYXC" "--std-path=$ROOT" p.lyx)
# @portable: x86-64 gegen arm64 und riscv64 unter qemu
if [ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ]; then
  printf '@portable(["linux-x86_64-sysv-v1", "linux-arm64-aapcs64-v1", "linux-riscv64-lp64d-v1"])\nfn m(a: uint8, b: uint8): int64 { var s: uint8 := a * b; return s as int64; }\nfn main(): int64 { return m(0, 0); }\n' > p.lyx
  printf '{"references":{}}' > "$TMP/leer.json"
  printf '{"target_profile":"linux-x86_64","required":["p.m/portable:linux-arm64-aapcs64-v1"]}' > "$TMP/pol.json"
  frei --behaviour "$TMP/leer.json"; rc=$?
  [ $rc = 0 ] && [ "$(grep -c '^VERGLEICH PASS EXHAUSTIVE' "$TMP/aus")" = 3 ] && ok || no "Portabilitaet" "rc=$rc $(cat "$TMP/aus")"
else
  echo "HINWEIS: qemu fehlt, Zielvergleich nicht gelaufen"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
