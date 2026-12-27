#!/usr/bin/env bash
# tests/fdc_pilot_3775_test.sh -- #3775: Pilot am echten x86-64-Erzeugnis.
# 2176 Kapazitaetstripel und 288 Zeitfaelle (#3766) laufen durch Programme, die
# lyxc baut; dazu die Modellpruefung, B07 (Binaerpatch) und B08 (Fehlerpfad).
# Profil pilot-x64-v1: x86-64 Linux, System V, statisches ELF, Zielname
# linux-x86_64; die Pflichtliste steht in tests/fdc/pilot/pflichten.tsv.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, FDC-Pilot nicht gelaufen"; exit 0; }
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "HINWEIS: Pilotprofil nur auf x86-64 Linux"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
P="$ROOT/tools/evidence_check.py"
TR="$ROOT/tools/fdc_treiber.sh"
Q="$ROOT/tests/fdc/pilot"
export PYTHONDONTWRITEBYTECODE=1
cd "$TMP" || exit 1
cp "$Q"/*.lyx "$Q"/*.fdc .

"$LYXC" --std-path="$ROOT" "$ROOT/tools/fdc_referenz.lyx" -o ref > log 2>&1 || { no "Referenz" "$(tail -3 log)"; exit 1; }
./ref --fixtures > alle.jsonl
grep '"model":"capacity/0.1"' alle.jsonl > kap.jsonl
grep '"model":"timeout/0.1"' alle.jsonl > zeit.jsonl

# baue <quelle> <ziel> [Schalter] -- Ausgabe in <ziel>.log
baue() { local q="$1" z="$2"; shift 2; "$LYXC" --std-path="$ROOT" -I "$TMP" "$q" -o "$z" "$@" > "$z.log" 2>&1; }
# mutiere <quelle> <ziel> <sed>: ein wirkungsloser Mutant ist ein Testfehler
mutiere() { mkdir -p "m_$2"; sed "$3" "$1" > "m_$2/$1"; cp pilot_io.lyx "m_$2/"; cmp -s "$1" "m_$2/$1" && no "$2" "Mutant wirkungslos"; }
# lauf <name> <bin> <vektoren> <rc> <text>
lauf() {
  local out rc
  out="$(FDC_ARCHIV="$TMP/$1.archiv" "$TR" "$3" "$2" 2>&1)"; rc=$?
  if [ $rc -eq "$4" ] && grep -qF -- "$5" <<<"$out"; then ok; else no "$1" "rc=$rc $out"; fi
}
# modell <name> <quelle> <fdc> <pflicht> <status>
modell() {
  rm -f "$1.json"
  baue "$2" "$1.bin" --fdc-model "$3" --evidence-report "$1.json" || { no "$1 Bau" "$(grep -m3 -E 'error|LYX' "$1.bin.log")"; return; }
  got="$(python3 -I -c 'import json,sys
print(" ".join(p["status"] for p in json.load(open(sys.argv[1]))["obligations"] if p["kind"]==sys.argv[2]))' "$1.json" "$4")"
  [ "$got" = "$5" ] && ok || no "$1 Modell $4" "erwartet $5, ist '$got'"
}

# ── korrigierte Programme: Vektoren und Modell ───────────────────────────────
baue kap.lyx kap || no "kap Bau" "$(tail -3 kap.log)"
baue zeit.lyx zeit || no "zeit Bau" "$(tail -3 zeit.log)"
lauf kap_gut ./kap kap.jsonl 0 "OK: 2176 Ergebnisse richtig"
lauf zeit_gut ./zeit zeit.jsonl 0 "OK: 288 Ergebnisse richtig"
modell kap_pruefe kap.lyx kap_pruefe.fdc fdc_ensures_1 PASS
modell kap_passt kap.lyx kap_passt.fdc fdc_ensures_1 PASS
modell zeit_ok zeit.lyx zeit.fdc fdc_timeout_wd PASS

# ── eingebaute Kernfehler: jeder muss erkannt werden ────────────────────────
mutiere kap.lyx ohne '/if (u - 2 \* n >= c) { return 2; }/d'
baue m_ohne/kap.lyx ohne && lauf ohne_ausgabepruefung ./ohne kap.jsonl 1 "FALSCH: 16 von 2176" || no "ohne Bau" "$(tail -3 ohne.log)"
modell m_ohne_modell m_ohne/kap.lyx kap_pruefe.fdc fdc_ensures_1 FAIL
mutiere kap.lyx wrap4 's/return n <= c - u; }/return ((c - n) \& 15) >= u; }/'
baue m_wrap4/kap.lyx wrap4 && lauf vierbit_unterlauf ./wrap4 kap.jsonl 1 "FALSCH: 680 von 2176" || no "wrap4 Bau" "$(tail -3 wrap4.log)"
modell m_wrap4_modell m_wrap4/kap.lyx kap_passt.fdc fdc_ensures_1 UNSUPPORTED
mutiere kap.lyx wrap32 's/return n <= c - u; }/return u <= c - n; }/'
modell m_wrap32_modell m_wrap32/kap.lyx kap_passt.fdc fdc_ensures_1 FAIL
mutiere zeit.lyx gleich 's/if (age >= lim)/if (age == lim)/'
baue m_gleich/zeit.lyx gleich && lauf gleichheit ./gleich zeit.jsonl 1 "FALSCH: 84 von 288" || no "gleich Bau" "$(tail -3 gleich.log)"
modell m_gleich_modell m_gleich/zeit.lyx zeit.fdc fdc_timeout_wd FAIL
mutiere zeit.lyx wieder 's/st := 2; return cur;/return cur;/'
baue m_wieder/zeit.lyx wieder && lauf mehrfachalarm ./wieder zeit.jsonl 1 "FALSCH: 245 von 288" || no "wieder Bau" "$(tail -3 wieder.log)"
modell m_wieder_modell m_wieder/zeit.lyx zeit.fdc fdc_timeout_wd FAIL

# Archiv je Abweichung: Eingabe, Soll, Ist, Erzeugnis
n="$(wc -l < ohne_ausgabepruefung.archiv)"
sha="$(sha256sum ohne | cut -d' ' -f1)"
a="$(grep -c "\"artifact_sha256\":\"$sha\",\"input\":{.*\"expected\":{.*\"actual\":{" ohne_ausgabepruefung.archiv)"
[ "$n $a" = "16 16" ] && ok || no "Archiv" "$n Zeilen, $a vollstaendig"

# ── B07: am Erzeugnis die Ausgabepruefung wegnehmen (bedingter Sprung -> jmp) ─
if command -v objdump >/dev/null; then
  baue kap.lyx b07 --map-file || no "b07 Bau" "$(tail -3 b07.log)"
  ab="$(awk '$NF=="pruefe"{print $1}' b07.map)"
  bis="$(awk '$1 ~ /^0x/ && $NF!="pruefe"{print $1}' b07.map | awk -v a="$ab" '$1>a' | sort | head -1)"
  # die bedingten Spruenge der Funktion; der zweite gehoert zur Ausgabepruefung
  read -r at op < <(objdump -D -b binary -mi386:x86-64 --adjust-vma=0x400000 --start-address="$ab" --stop-address="$bis" b07 \
    | awk -F'\t' '$3 ~ /^j[a-z]+ / && $3 !~ /^jmp/ {sub(":","",$1); gsub(" ","",$1); split($2,b," "); print $1, b[1]}' | sed -n 2p)
  if [ -n "${at:-}" ]; then
    off=$((16#$at - 4194304)); cp b07 b07.patch; chmod +x b07.patch
    case "$op" in
      7?) printf '\xeb' | dd of=b07.patch bs=1 seek=$off conv=notrunc 2>/dev/null ;;
      0f) printf '\x90\xe9' | dd of=b07.patch bs=1 seek=$off conv=notrunc 2>/dev/null ;;
    esac
    lauf B07_vergleich_entfernt ./b07.patch kap.jsonl 1 "FALSCH: 16 von 2176"
  else
    no "B07" "kein zweiter bedingter Sprung in pruefe ($ab..$bis)"
  fi
else
  echo "HINWEIS: objdump fehlt, B07 nicht gelaufen"
fi

# ── B08: Allokation bzw. blockierende Ausgabe nur im Fehlerpfad ─────────────
mutiere kap.lyx heap 's/^fn pruefe/@no_heap fn pruefe/; s/if (n > u \/ 2) { return 1; }/if (n > u \/ 2) { var s: pchar := StrConcat("a"c, "b"c); return 1; }/'
if ! baue m_heap/kap.lyx heap && grep -qF 'LYX-PERF' heap.log && [ ! -e heap ]; then ok; else no "B08 Allokation" "$(tail -3 heap.log)"; fi
mutiere kap.lyx log 's/if (n > u \/ 2) { return 1; }/if (n > u \/ 2) { PrintStrLn("E"c); return 1; }/'
modell m_log_modell m_log/kap.lyx kap_pruefe.fdc fdc_ensures_1 UNSUPPORTED

# ── Freigabe unter pilot-x64-v1: null unbelegte harte Pflichten ─────────────
for m in kap_pruefe:kap kap_passt:kap zeit:zeit; do
  modell="${m%:*}"; prog="${m#*:}"
  bau=("$LYXC" --std-path="$ROOT" -I "$TMP" "$prog.lyx" --fdc-model "$modell.fdc")
  "${bau[@]}" -o "$modell.rel" --evidence-report "$modell.rel.json" > log 2>&1 || no "$modell Release-Bau" "$(tail -3 log)"
  awk -F'\t' -v m="$modell" '$1==m {print $2"\t"$3}' "$Q/pflichten.tsv" > liste.tsv
  python3 -I - "$modell.rel.json" liste.tsv "$Q/annahmen.json" > "$modell.pol" <<'E'
import json, sys
b = json.load(open(sys.argv[1]))
pf = [l.rstrip("\n").split("\t") for l in open(sys.argv[2])]
print(json.dumps({"target_profile": "linux-x86_64", "required": [],
                  "accepted_assumptions": json.load(open(sys.argv[3])),
                  "fdc": {"version": "pilot-x64-v1",
                          "obligations": [{"id": i, "evidence": e.split(",")} for i, e in pf]}}))
E
  out="$(python3 "$P" "$modell.rel.json" "$modell.rel" --release "$modell.pol" -- "${bau[@]}" 2>&1)"
  case "$out" in *$'\n'"OK "*|"OK "*) ok;; *) no "$modell Freigabe" "$out";; esac
done

# ── erste Messreihe (Konzept 11.3): Ausgabe, kein Urteil ────────────────────
echo "Messreihe pilot-x64-v1"
for m in kap_pruefe:kap kap_passt:kap zeit:zeit; do
  modell="${m%:*}"; prog="${m#*:}"
  t0=$(date +%s%N)
  "$LYXC" --std-path="$ROOT" -I "$TMP" "$prog.lyx" --fdc-model "$modell.fdc" -o mess --static-analysis > mess.log 2>&1
  t1=$(date +%s%N)
  rss="-"; [ -x /usr/bin/time ] && { /usr/bin/time -f %M -o rss "$LYXC" --std-path="$ROOT" -I "$TMP" "$prog.lyx" --fdc-model "$modell.fdc" -o mess >/dev/null 2>&1; rss="$(cat rss)"; }
  fn="pruefe"; [ "$modell" = kap_passt ] && fn="passt"; [ "$modell" = zeit ] && fn="step"
  echo "  $modell: bau+pruefung_ms=$(( (t1-t0)/1000000 )) rss_kB=$rss abbild_B=$(stat -c %s mess)" \
    "stack_B=$(awk -v f="$fn:" '$1==f{v=$2} END{print v}' mess.log)" \
    "offen=$(python3 -I -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["open_obligations"]))' "$modell.rel.json")"
done
t0=$(date +%s%N); ./kap < kap.jsonl >/dev/null; t1=$(date +%s%N); echo "  laufzeit kap 2176 Faelle: $(( (t1-t0)/1000 )) us"
t0=$(date +%s%N); ./zeit < zeit.jsonl >/dev/null; t1=$(date +%s%N); echo "  laufzeit zeit 288 Faelle: $(( (t1-t0)/1000 )) us"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
