#!/usr/bin/env bash
# #3428 — --meta-safe muss ein Erzeugnis liefern, das Standardwerkzeuge lesen
# (readelf -S, objcopy --dump-section), und --check-binary akzeptiert die im
# Hilfetext genannte Zweiwort-Form `--check-binary <datei>`.
#
# Gemessen am ERZEUGNIS: e_shentsize im ELF-Kopf (Offset 58) muss 64 sein,
# readelf muss .meta_safe listen, objcopy muss den Abschnitt mit der Kennung
# METASAF3 ausschneiden. Vor dem Fix stand dort 0, und readelf/objcopy
# scheiterten an der Sektionstabelle.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

for t in readelf objcopy python3; do
  command -v "$t" >/dev/null 2>&1 || { echo "FAIL Werkzeug fehlt: $t"; exit 1; }
done

echo "=== #3428: --meta-safe-Erzeugnis fuer readelf/objcopy lesbar ==="
printf 'import std.io;\nfn main(): int64 { PrintLn("hi"); return 0; }\n' > "$TMP/ms.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/ms.lyx" --meta-safe -o "$TMP/ms" >/dev/null 2>&1; then
  ok "--meta-safe uebersetzt"
else
  no "--meta-safe uebersetzt" "Uebersetzung fehlgeschlagen"; echo "PASS=$PASS FAIL=$FAIL"; exit 1
fi

# e_shentsize (Offset 58, 2 Byte) = Groesse eines Sektionskopfs = 64
shent="$(python3 -I -c "
import struct
d=open('$TMP/ms','rb').read()
print(struct.unpack_from('<H',d,58)[0])")"
if [ "$shent" = "64" ]; then ok "e_shentsize = 64"
else no "e_shentsize = 64" "gemessen $shent"; fi

if readelf -S -W "$TMP/ms" 2>/dev/null | grep -q '\.meta_safe'; then
  ok "readelf -S listet .meta_safe"
else
  no "readelf -S listet .meta_safe" "Sektion nicht sichtbar"
fi

if objcopy --dump-section .meta_safe="$TMP/m.bin" "$TMP/ms" 2>/dev/null \
   && [ -s "$TMP/m.bin" ] && grep -q 'METASAF3' "$TMP/m.bin"; then
  ok "objcopy --dump-section .meta_safe liefert die Kennung METASAF3"
else
  no "objcopy --dump-section .meta_safe" "kein Abschnitt oder ohne METASAF3"
fi

echo "=== #3428: --check-binary <datei> (Zweiwort-Form) ==="
out="$("$LYXC" --check-binary "$TMP/ms" 2>&1)"; rc=$?
case "$out" in *"check-binary: $TMP/ms"*) ok "Zweiwort-Form nimmt den Pfad an" ;;
  *) no "Zweiwort-Form nimmt den Pfad an" "rc=$rc: $out" ;; esac
case "$out" in *"unbekannter Schalter"*) no "Zweiwort-Form ohne Schalterfehler" "$out" ;;
  *) ok "Zweiwort-Form ohne Schalterfehler" ;; esac

# Gegenprobe: ohne Pfad wird laut abgelehnt, nicht als Zeiger gelesen
out="$("$LYXC" --check-binary 2>&1)"; rc=$?
if [ "$rc" = "2" ] && case "$out" in *"erwartet einen Dateipfad"*) true;; *) false;; esac; then
  ok "--check-binary ohne Pfad: rc 2 mit Meldung"
else
  no "--check-binary ohne Pfad: rc 2 mit Meldung" "rc=$rc: $out"
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
