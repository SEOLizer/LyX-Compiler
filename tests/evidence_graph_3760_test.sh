#!/usr/bin/env bash
# tests/evidence_graph_3760_test.sh -- #3760: welche Belege eine Aenderung
# entwertet. Ausgang ist EIN Programm mit zwei Vertragsfunktionen; je Fall genau
# eine Aenderung, geprueft wird Urteil UND Grund. Was wiederverwendbar heisst,
# muss im neuen (vollstaendig geprueften) Bericht denselben Status und Wert haben.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Nachweisgraph nicht geprueft"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
G="$ROOT/tools/evidence_graph.py"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

cat > basis.lyx <<'EOF'
con K: int64 := 3;
type P = struct { a: int64; };
var z: int64 := 1;
fn tief(x: int64): int64 { return x * K; }
fn helfer(x: int64): int64 { return tief(x); }
fn fremd(x: int64): int64 { return x + 1; }
@no_heap @no_network @performance(max_stack: 500) fn f(a: int64): int64 { return helfer(a); }
@no_heap @performance(max_stack: 500) fn g(a: int64): int64 { return fremd(a); }
fn main(): int64 { return f(0) + g(0) - 1; }
EOF
# bau <ziel.json> [schalter]: uebersetzt p.lyx
bau() { local z="$1"; shift; timeout 120 "$LYXC" "--std-path=$ROOT" -I "$TMP" p.lyx -o p "$@" --evidence-report "$z" > log 2>&1; }
neu() { cp basis.lyx p.lyx; sed -i "$1" p.lyx; cmp -s basis.lyx p.lyx && { no "Aufbau $1" "ohne Wirkung"; return 1; }; bau neu.json || { no "Bau $1" "$(tail -3 log)"; return 1; }; timeout 60 python3 -I "$G" alt.json neu.json > aus 2>&1; }
# hat <name> <muster> / nicht <name> <muster>
hat() { grep -qE -- "$2" aus && ok || no "$1" "$(cat aus)"; }
nicht() { grep -qE -- "$2" aus && no "$1" "$(cat aus)" || ok; }
# gleich: jede wiederverwendbare Verpflichtung hat im neuen Bericht dasselbe Urteil
gleich() {
  python3 -I - <<'EOF' || no "$1" "wiederverwendet, aber anderes Urteil"
import json
a={p["id"]:p for p in json.load(open("alt.json"))["obligations"]}
n={p["id"]:p for p in json.load(open("neu.json"))["obligations"]}
for l in open("aus"):
    if l.startswith("WIEDERVERWENDBAR "):
        i=l.split()[1]
        assert all(a[i][k]==n[i][k] for k in ("status","evidence_kind","value","limit")), i
EOF
}

cp basis.lyx p.lyx; bau alt.json || { echo "FAIL Ausgangsbau: $(tail -3 log)"; exit 1; }

# 1 gleicher Stand: alles wiederverwendbar
bau neu.json; timeout 60 python3 -I "$G" alt.json neu.json > aus 2>&1
hat "gleich" 'Summe: 5 wiederverwendbar, 0 neu bewertet, 0 neu zu pruefen'
# 2 nur Kommentar und Leerraum
neu 's|^fn tief|// neu\nfn   tief|' && { hat "Kommentar" 'Summe: 5 wiederverwendbar'; gleich Kommentar; }
# 3 Helfer zwei Stufen tief, gleiche Signatur: alle Belege von f, keiner der no_heap von g
neu 's|return x \* K;|return x + x + K;|' && {
  for k in no_heap no_network max_stack; do hat "Helfer $k" "NEUPRUEFEN p.f/$k: .*Rumpf geaendert: p.f -> p.helfer -> p.tief"; done
  hat "Unbeteiligte no_heap wiederverwendet" 'WIEDERVERWENDBAR p.g/no_heap'
  nicht "Unbeteiligte ohne Rumpfgrund" 'p.g/.*Rumpf geaendert'
  gleich Helfer; }
# 4-6 Konstante, Struktur, Modulvariable: kein Rumpf aendert sich, trotzdem alles neu
for m in 's|:= 3;|:= 4;|' 's|a: int64; };|a: int64; b: int64; };|' 's|z: int64 := 1;|z: int64 := 2;|'; do
  neu "$m" && { hat "Deklaration $m" 'p.g/no_heap: Deklarationen'; nicht "Deklaration $m" '^WIEDERVERWENDBAR'; }
done
# 7 neuer Aufruf: der Pfad steht im Unterschied
neu 's|fn tief(x: int64): int64 { return x \* K; }|fn blatt(x: int64): int64 { return x * K; }\nfn tief(x: int64): int64 { return blatt(x); }|' &&
  hat "neuer Pfad" 'neuer Aufrufpfad: p.f -> p.helfer -> p.tief -> p.blatt'
# 8 nur verschaerfte Grenze: alte Schranke neu bewertet, nichts neu geprueft
neu 's|max_stack: 500) fn f|max_stack: 400) fn f|' && {
  hat "Grenze" 'NEUBEWERTET p.f/max_stack: Grenze 500 -> 400, Schranke [0-9]+ -> PASS'
  hat "Grenze sonst gleich" 'Summe: 4 wiederverwendbar, 1 neu bewertet, 0 neu zu pruefen'
  gleich Grenze; }
# ohne Bau: die Schranke reicht fuer 1 B nicht
timeout 60 python3 -I "$G" alt.json --limit p.f/max_stack=1 > aus 2>&1
[ $? = 1 ] && grep -q 'gegen Grenze 1 -> UNPROVEN' aus && ok || no "--limit" "$(cat aus)"
# 9 Schalter, Compiler, Zielprofil: Kopf anders = nichts weiterverwenden
cp basis.lyx p.lyx; bau neu.json --no-opt || no "Bau --no-opt" "$(tail -3 log)"
timeout 60 python3 -I "$G" alt.json neu.json > aus 2>&1
hat "Schalter" 'Kopf: options'; nicht "Schalter" '^WIEDERVERWENDBAR'
for m in 'b["compiler"]["build_id"]="anders"' 'b["target_profile"]["name"]="linux-arm64"'; do
  python3 -I -c 'import json,sys
b=json.load(open("alt.json")); exec(sys.argv[1]); json.dump(b,open("neu.json","w"))' "$m"
  timeout 60 python3 -I "$G" alt.json neu.json > aus 2>&1
  hat "Kopf $m" 'Kopf: (compiler|target_profile)'; nicht "Kopf $m" '^WIEDERVERWENDBAR'
done
# 10 Verpflichtung ohne Abhaengigkeiten (hier `flow`; gleich bei offener Huelle): nie wiederverwendet
printf 'fn main(): int64 { return 0; }\n' > p.lyx
if bau o.json --flow=explicit; then
  timeout 60 python3 -I "$G" o.json o.json > aus 2>&1
  hat "ohne Abhaengigkeiten" 'NEUPRUEFEN p.program/flow: keine Abhaengigkeiten'
else no "Bau flow" "$(tail -3 log)"; fi

# 11 Bibliothek als .lyu: anderer Inhalt entwertet alles
lib() { printf 'unit lb;\npub con LK: int64 := %s;\n' "$1" > lb.lyx; timeout 120 "$LYXC" "--std-path=$ROOT" --compile-unit lb.lyx -o lb.lyu > log 2>&1; mv lb.lyx "lb.src$1"; }
printf 'import lb;\n@no_heap fn f(a: int64): int64 { return a; }\nfn main(): int64 { return f(LK) * 0; }\n' > p.lyx
if lib 1 && bau a.json && lib 2 && bau n.json; then
  timeout 60 python3 -I "$G" a.json n.json > aus 2>&1
  hat ".lyu" 'Bibliothek oder Eingabedatei'
else no "Bau .lyu" "$(tail -3 log)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
