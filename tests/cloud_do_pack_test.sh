#!/usr/bin/env bash
# tests/cloud_do_pack_test.sh — #3351: packages/pack.sh veroeffentlicht nur
# Pakete mit vollstaendigen Quellen.
#
#   a) std.cloud.do packt alle 13 Dateien aus lyx.toml, Inhalt identisch zu std/
#   b) fehlende Quelle -> rc != 0, kein "bereit"-Ergebnis (Gegenprobe im Kopie-Baum)
#   c) leere files-Liste -> rc != 0 (kein leeres Paket)
#   d) alle Pakete unter packages/: rc 0 und mindestens eine Datei
# Schreibt nur in mktemp-Verzeichnisse (PACK_OUT); kein lpm, kein Publish.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cloud_do_pack.XXXXXX")" || { echo "FAIL mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT

PACK="$ROOT/packages/pack.sh"

# a) std.cloud.do
out="$WORK/a.out"
PACK_OUT="$WORK/a" bash "$PACK" std.cloud.do >"$out" 2>&1; rc=$?
n=$(find "$WORK/a" -type f -name '*.lyx' | wc -l)
if [ "$rc" -eq 0 ] && [ "$n" -eq 13 ]; then ok "a) std.cloud.do: rc 0, 13 .lyx-Dateien gepackt"
else no "a) std.cloud.do" "rc=$rc, Dateien=$n"; fi
bad=0
for f in $(grep -o '"cloud/digitalocean/[^"]*"' "$ROOT/packages/std.cloud.do/lyx.toml" | tr -d '"'); do
  cmp -s "$ROOT/std/$f" "$WORK/a/$f" || { bad=$((bad+1)); echo "  ungleich: $f"; }
done
if [ "$bad" -eq 0 ]; then ok "a) gepackte Dateien gleichen std/ (Byte-Vergleich)"
else no "a) Inhalt" "$bad Datei(en) weichen ab"; fi

# b) fehlende Quelle im Kopie-Baum: eigenes packages/ + std/, eigenes Paket
mkdir -p "$WORK/b/packages/fehlt" "$WORK/b/std/cloud"
cp "$PACK" "$WORK/b/packages/pack.sh"
printf '[package]\nname = "fehlt"\nversion = "0.1.0"\n[sources]\nfiles = ["cloud/gibt_es_nicht.lyx"]\n' \
  > "$WORK/b/packages/fehlt/lyx.toml"
PACK_OUT="$WORK/b/out" bash "$WORK/b/packages/pack.sh" fehlt >"$WORK/b.out" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && grep -q "FEHLER: Quelldatei nicht gefunden" "$WORK/b.out" && ! grep -q "bereit" "$WORK/b.out"; then
  ok "b) fehlende Quelle: rc $rc, kein 'bereit'"
else no "b) fehlende Quelle" "rc=$rc"; fi

# c) leere files-Liste
printf '[package]\nname = "leer"\nversion = "0.1.0"\n[sources]\nfiles = []\n' > "$WORK/b/packages/fehlt/lyx.toml"
PACK_OUT="$WORK/b/out2" bash "$WORK/b/packages/pack.sh" fehlt >"$WORK/c.out" 2>&1; rc=$?
if [ "$rc" -ne 0 ] && ! grep -q "bereit" "$WORK/c.out"; then ok "c) leere files-Liste: rc $rc"
else no "c) leere files-Liste" "rc=$rc"; fi

# d) alle Pakete
total=0; badp=""
for d in "$ROOT"/packages/*/; do
  p="$(basename "$d")"
  [ -f "$d/lyx.toml" ] || continue
  total=$((total+1))
  PACK_OUT="$WORK/all/$p" bash "$PACK" "$p" >"$WORK/all-$p.out" 2>&1; rc=$?
  nf=$(find "$WORK/all/$p" -type f 2>/dev/null | wc -l)
  if [ "$rc" -ne 0 ] || [ "$nf" -lt 2 ]; then badp="$badp $p(rc=$rc,n=$nf)"; fi
done
if [ "$total" -gt 0 ] && [ -z "$badp" ]; then ok "d) alle $total Pakete: rc 0, Quelldateien vorhanden"
else no "d) Pakete" "$badp"; fi

echo "Ergebnis: $PASS ok, $FAIL rot"
[ "$FAIL" -eq 0 ]
