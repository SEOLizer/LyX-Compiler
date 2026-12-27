#!/usr/bin/env bash
# tests/fdc_lockstep_3779_test.sh -- #3779: Lockstep-Aussagen je Gegenstand,
# Beleg der zweiten Berechnung im Disassemblat, und `monitor` (D06) fuer
# gemeinsame Fehlerursachen zwischen Primaerfunktion und Ueberwachung.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Lockstep-Berichte nicht geprueft"; exit 0; }
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "HINWEIS: nur x86-64 Linux"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1
baue() { local q="$1" z="$2"; shift 2; "$LYXC" --std-path="$ROOT" "$q" -o "$z" "$@" > "$z.log" 2>&1; }
# status <bericht> <id> -> "STATUS|offen"
status() {
  python3 -I -c 'import json,sys
for p in json.load(open(sys.argv[1]))["obligations"]:
    if p["id"]==sys.argv[2]: print(p["status"]+"|"+(p["open"] or ""))' "$1" "$2"
}
# pruefe <name> <bericht> <id> <status> <text in offen|"">
pruefe() {
  local s; s="$(status "$2" "$3")"
  case "$s" in "$4|"*"$5"*) ok;; *) no "$1" "erwartet $4 $5, ist $s";; esac
}

# ── @integrity: fuenf getrennte Aussagen ─────────────────────────────────────
cat > l.lyx <<'LYX'
import std.io;
@integrity(mode: software_lockstep)
fn rein(a: int64, b: int64): int64 { var z: int64 := a + 1; if (z > 100) { z := 100; } return z * b + 12345; }
@integrity(mode: software_lockstep)
fn laut(a: int64): int64 { PrintStrLn("x"c); return a * 3; }
fn main(): int64 { return rein(1, 2) + laut(1); }
LYX
baue l.lyx l --evidence-report l.json || no "Bau" "$(tail -3 l.log)"
pruefe "Rueckgabe belegt"   l.json l.rein/integrity_return PASS ""
pruefe "Zwischenwerte offen" l.json l.rein/integrity_intermediate UNPROVEN "nur einmal"
pruefe "Steuerfluss offen"  l.json l.rein/integrity_control UNPROVEN "nicht wiederholt"
pruefe "Eingaben offen"     l.json l.rein/integrity_inputs UNPROVEN "unerkannt"
pruefe "keine Wirkung"      l.json l.rein/integrity_outputs PASS ""
pruefe "Wirkung vor Vergleich" l.json l.laut/integrity_outputs FAIL "vor dem Vergleich"
# Rueckgabe liest eine Modulvariable: die beiden Rechnungen sind nicht
# byte-gleich, also kein PASS (lieber offen als unbelegt).
printf 'var g: int64 := 3;\n@integrity(mode: software_lockstep)\nfn h(a: int64): int64 { return a + g; }\nfn main(): int64 { return h(1); }\n' > q.lyx
baue q.lyx q --evidence-report q.json || no "Bau q" "$(tail -3 q.log)"
pruefe "ohne byte-gleichen Beleg offen" q.json q.h/integrity_return UNPROVEN "byte-gleiche"
# Ungueltiges Modell: monitor nie PASS, Grund sichtbar.
printf 'model wache version 1\nsymbol n.primaer\ninput a: u32 [5 .. 1]\nmonitor wd primary primaer check waechter\n' > n.fdc
printf 'fn primaer(a: u32): u32 { return a + 1; }\nfn waechter(a: u32): u32 { return 1 + a; }\nfn main(): int64 { return primaer(1) as int64 + waechter(1) as int64; }\n' > n.lyx
baue n.lyx n --fdc-model n.fdc --evidence-report n.json
pruefe "gesperrtes Modell" n.json n.primaer/fdc_independent_wd UNPROVEN "Modell gesperrt"

# Gegenprobe: ohne Attribut keine dieser Pflichten
sed 's/^@integrity(mode: software_lockstep)$//' l.lyx > o.lyx
baue o.lyx o --evidence-report o.json && ! grep -q integrity_ o.json && ok || no "ohne Attribut" "$(tail -3 o.log)"

# ── Disassemblat: die zweite Berechnung existiert ────────────────────────────
if command -v objdump >/dev/null; then
  for z in l o; do
    baue "$z.lyx" "$z" --map-file || no "Karte $z" "$(tail -3 $z.log)"
    ab="$(awk '$NF=="rein"{print $1}' "$z.map")"
    bis="$(awk '$1 ~ /^0x/{print $1}' "$z.map" | awk -v a="$ab" '$1>a' | sort | head -1)"
    objdump -D -b binary -mi386:x86-64 --adjust-vma=0x400000 --start-address="$ab" --stop-address="$bis" "$z" | grep -c 'imul' > "$z.imul"
  done
  [ "$(cat o.imul)" -ge 1 ] && [ "$(cat l.imul)" -eq $(( $(cat o.imul) * 2 )) ] && ok || no "zweite Berechnung" "imul mit=$(cat l.imul) ohne=$(cat o.imul)"
else
  echo "HINWEIS: objdump fehlt, Disassemblat nicht geprueft"
fi

# ── monitor: D06 ─────────────────────────────────────────────────────────────
printf 'model wache version 1\nsymbol m.primaer\ninput a: u32 [0 .. 9]\nmonitor wd primary primaer check waechter\n' > m.fdc
# fall <name> <Quelle> <Status> <Text> [accept-Zusatz]
fall() {
  printf '%s\nfn main(): int64 { return primaer(1) as int64 + waechter(1) as int64; }\n' "$2" > m.lyx
  sed "s/check waechter$/check waechter${5:-}/" m.fdc > n.fdc
  rm -f m.json
  baue m.lyx m --fdc-model n.fdc --evidence-report m.json || { no "$1 Bau" "$(tail -3 m.log)"; return; }
  pruefe "$1" m.json m.primaer/fdc_independent_wd "$3" "$4"
}
fall "getrennt" 'fn primaer(a: u32): u32 { return a + 1; }
fn waechter(a: u32): u32 { return 1 + a; }' PASS ""
grep -q 'Stromversorgung' m.json && ok || no "gemeinsame Ursachen" "Annahme fehlt"
H='fn h(a: u32): u32 { return a + 1; }
fn primaer(a: u32): u32 { return h(a); }
fn waechter(a: u32): u32 { return h(a); }'
fall "gemeinsamer Helfer" "$H" FAIL "Funktion h"
fall "Helfer akzeptiert" "$H" PASS "" " accept h"
grep -q 'akzeptierte gemeinsame Knoten: Funktion h' m.json && ok || no "akzeptiert sichtbar" "fehlt"
fall "gemeinsame Konfiguration" 'var schwelle: u32 := 3;
fn primaer(a: u32): u32 { return a + schwelle; }
fn waechter(a: u32): u32 { return a + schwelle; }' FAIL "Modulvariable schwelle"
fall "externe Wirkung" 'import std.io;
fn primaer(a: u32): u32 { return a + 1; }
fn waechter(a: u32): u32 { PrintStrLn("w"c); return a + 1; }' FAIL "externe Wirkung"
fall "unbekannter externer Knoten" '@cap(system.exit)
extern fn abs(x: int64): int64 link "c";
fn primaer(a: u32): u32 { return a + 1; }
fn waechter(a: u32): u32 { return abs(a as int64) as u32; }' UNPROVEN ""
# Importierte Modulvariable als gemeinsamer Knoten: nie PASS.
printf 'unit cfg;\npub var schwelle: u32 := 3;\n' > cfg.lyx
fall "importierte Variable" 'import cfg;
fn primaer(a: u32): u32 { return a + schwelle; }
fn waechter(a: u32): u32 { return a + schwelle; }' UNPROVEN "schwelle"
# Mehrere return: je einer ein Vergleich; Pruefer liest den Bericht.
printf '@integrity(mode: software_lockstep)\nfn f(a: int64): int64 { if (a > 5) { return 7; } if (a > 2) { return a; } return a * 3; }\nfn main(): int64 { return f(1); }\n' > r.lyx
baue r.lyx r --evidence-report r.json || no "Bau r" "$(tail -3 r.log)"
python3 -I -c 'import json,sys
p=[p for p in json.load(open("r.json"))["obligations"] if p["id"]=="r.f/integrity_return"][0]
sys.exit(0 if (p["limit"],p["value"],p["status"])==(3,3,"PASS") else 1)' && ok || no "je return ein Vergleich" "$(grep integrity_return r.json)"
python3 -I "$ROOT/tools/evidence_check.py" r.json r > p.log 2>&1 && ok || no "Pruefer integrity" "$(head -3 p.log)"
python3 -I "$ROOT/tools/evidence_check.py" m.json m > p.log 2>&1 && ok || no "Pruefer monitor" "$(head -3 p.log)"

printf 'model wache version 1\nsymbol m.primaer\ninput a: u32\nmonitor wd primary primaer check primaer\n' > s.fdc
! baue m.lyx m --fdc-model s.fdc && grep -q 'LYX-FDC-004' m.log && ok || no "gleiche Funktion" "$(tail -3 m.log)"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
