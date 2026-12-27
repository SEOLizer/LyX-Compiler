#!/usr/bin/env bash
# tests/cdc_capcheck_3681_test.sh -- #3681: lyxc-capcheck nimmt ehrliche strikte Builds an und
# verwirft Aenderungen am Erzeugnis, gefaelschte Berichte und zu weite Rechte
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null 2>&1 || { echo "HINWEIS: python3 fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }

# Der Pruefer darf keine Analyse des Compilers mitbenutzen.
if grep -hE '^import +src\.(cg_|frontend\.|security\.|codegen|sema|parser)' "$ROOT"/src/tools/capcheck/*.lyx; then
  nok "Pruefer importiert Compilercode"; else ok "keine gemeinsame Analyse"; fi

(cd "$ROOT" && ulimit -v 8000000 && timeout 300 "$LYXC" src/tools/capcheck/lyxc_capcheck.lyx -I . --std-path="$ROOT" -o "$TMP/capcheck" > "$TMP/log" 2>&1) \
  || { nok "Bau des Pruefers: $(grep -a error "$TMP/log" | head -3)"; exit 1; }
cd "$TMP" || exit 1
ly() { (ulimit -v 8000000; timeout 120 "$LYXC" "$@" -I . --std-path="$ROOT" > log 2>&1); }
bau() { ly "$1.lyx" --capability-profile="${2:-strict}" --capability-report="$1.json" -o "$1" || { nok "Bau $1: $(grep -a 'error\|CDC' log | head -3)"; return 1; }; }
# pruefe <name> <erwarteter rc> <artefakt> <bericht> <richtlinie> <text in der Ausgabe>
pruefe() {
  printf '%b' "$5" > p.txt
  (ulimit -v 4000000; timeout 60 ./capcheck --artifact "$3" --report "$4" --policy p.txt --require-pass > aus 2>&1)
  local rc=$?
  if [ $rc = "$2" ] && grep -q -- "$6" aus; then ok "$1"; else nok "$1: rc=$rc $(head -4 aus)"; fi
}

cat > a.lyx <<'LYX'
@capabilities([fs.read(path: "/etc")])
import std.fs;
fn main(): int64 { var b: int64 := alloc(64); if (ReadFile("/etc/hostname"c, b as pchar, 63) > 0) { return 0; } return 1; }
LYX
bau a || exit 1
pruefe "ehrlicher Build angenommen"      0 a a.json 'fs.read /etc\n' ANGENOMMEN
pruefe "Pfad ausserhalb der Richtlinie"  1 a a.json 'fs.read /var\n' "Landlock-Regel ausserhalb"
pruefe "Recht fehlt in der Richtlinie"   1 a a.json 'fs.write\n' "der Filter erlaubt mehr"
pruefe "unbekanntes Recht"               1 a a.json 'alles.duerfen\n' "unbekanntes Recht"
(timeout 60 ./capcheck --artifact a --report a.json > aus 2>&1); [ $? = 2 ] && ok "ohne Richtlinie abgewiesen" || nok "ohne Richtlinie"
pruefe "Bericht fehlt"                   1 a fehlt.json 'fs.read /etc\n' "Bericht fehlt"

# audit: dieselben Regeln, aber bei Installationsfehler laeuft das Programm weiter.
cp a.lyx au.lyx
bau au audit && pruefe "audit-Build abgewiesen" 1 au au.json 'fs.read /etc\n' "bricht nicht ab"

cp a a2; python3 -I -c 'd=bytearray(open("a2","rb").read()); d[-1]^=1; open("a2","wb").write(d)'
pruefe "ein geaendertes Byte"            1 a2 a.json 'fs.read /etc\n' "Hash des Erzeugnisses"

# Faelschung: verletzendes Programm, Bericht auf PASS umgeschrieben, Hash stimmt.
cat > v.lyx <<'LYX'
@capabilities([system.exit])
fn main(): int64 { var fd: int64 := open("/etc/hostname"c, 0, 0); return 0; }
LYX
bau v audit
python3 -I - <<'PY'
import json
b = json.load(open("v.json"))
for o in b["obligations"]:
    if o["kind"] == "capability":
        o["status"] = "PASS"; o["evidence_kind"] = "STATIC_PROOF"
        o["capability"]["result"] = "PASS"; o["capability"]["required"] = ["system.exit"]
        o["capability"]["runtime_policy"]["installed"] = True
json.dump(b, open("v2.json", "w"))
PY
pruefe "gefaelschter PASS"               1 v v2.json 'system.exit\n' "den der Filter verweigert"

# Filter weiter als die Richtlinie, Bericht verschweigt es.
printf '@capabilities([fs.write])\nfn main(): int64 { var fd: int64 := open("x"c, 1, 0); return 0; }\n' > w.lyx
if bau w; then
  python3 -I - <<'PY'
import json
b = json.load(open("w.json"))
for o in b["obligations"]:
    if o["kind"] == "capability": o["capability"]["declared"] = []
json.dump(b, open("w2.json", "w"))
PY
  pruefe "verschwiegenes Recht"          1 w w2.json 'system.exit\n' "der Filter erlaubt mehr"
  pruefe "schreiben mit Recht"           0 w w.json 'fs.write\n' ANGENOMMEN
fi

# Ohne Durchsetzung im Erzeugnis hilft kein Bericht.
printf 'fn main(): int64 { return 0; }\n' > l.lyx
ly l.lyx -o l
python3 -I -c 'import json,hashlib; b=json.load(open("a.json")); b["subject"]["artifact_sha256"]=hashlib.sha256(open("l","rb").read()).hexdigest(); json.dump(b,open("l.json","w"))'
pruefe "Erzeugnis ohne Filter"           1 l l.json 'fs.read /etc\n' "kein seccomp-Filter"

# #4132: ein Systemaufruf, der VOR der Installation des Filters liegt, faellt auf
# (mov eax, landlock_create_ruleset -> socket; der Hash im Bericht stimmt).
python3 -I - <<'PY'
import json, hashlib
d = open("a","rb").read()
alt = bytes.fromhex("b8bc010000")
assert alt in d
d = d.replace(alt, bytes.fromhex("b829000000"), 1)
open("f","wb").write(d)
b = json.load(open("a.json")); b["subject"]["artifact_sha256"] = hashlib.sha256(d).hexdigest()
json.dump(b, open("f.json","w"))
PY
pruefe "Aufruf vor dem Filter"           1 f f.json 'fs.read /etc\n' "vor der Installation des Filters: 41"

# Die Rechtetabelle des Pruefers muss zu den Filtern echter Builds passen.
i=0
for r in fs.create fs.delete fs.meta system.time system.memory.heap; do
  i=$((i+1))
  printf '@capabilities([%s])\nfn main(): int64 { return 0; }\n' "$r" > t$i.lyx
  bau t$i && pruefe "$r angenommen" 0 t$i t$i.json "$r\n" ANGENOMMEN
done
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
