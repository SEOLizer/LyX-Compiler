#!/usr/bin/env bash
# tests/zip_portabel_test.sh — tools/build_zip.sh am ERZEUGNIS messen.
#
# Gemessen wird das fertige Archiv, nicht das Skript: entpackt wird es und der
# Inhalt gelesen. Geprueft werden BEIDE Seiten — dass ein tragfaehiger Baum ein
# brauchbares Archiv ergibt UND dass die Pruefungen im Skript anschlagen, wenn
# der Baum kaputt ist (fehlender Compiler, ELF statt PE, zu wenige .lyu).
#
# Der Baum kommt aus diesem Test (ZIP_BAUM + ZIP_NUR_PACKEN=1): einen echten
# build/win64 zu bauen dauert Minuten bis Stunden und haengt am Zustand des
# Compilers. Was hier gemessen wird, ist die PAKETIERUNG — Ordnerform,
# Starter, Signaturpruefung, Zeilenenden —, und die ist vom Inhalt des Baums
# unabhaengig.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

FEHLER=0
pr() { # pr ok|fail <text>
  if [ "$1" = ok ]; then printf '  OK    %s\n' "$2"; else printf '  FAIL  %s\n' "$2"; FEHLER=$((FEHLER+1)); fi
}

command -v zip >/dev/null && command -v unzip >/dev/null || {
  echo "zip/unzip fehlen — ohne sie ist 'make zip-win64' nicht fahrbar."
  echo "FAIL"
  exit 1
}

# ── Minimalbaum, wie ihn tools/build_dist.sh hinterlaesst ────────────────────
baum_bauen() { # baum_bauen <dir> <magic-2-byte-hex> <anzahl-lyu>
  local d="$1" magic="$2" n="$3" i
  mkdir -p "$d/bin" "$d/include/lyx/units/std" "$d/share/lyx" "$d/examples"
  printf 'lyxc 9.9.9T\nBackend:  win64\n' > "$d/VERSION"
  printf 'Lizenztext\n' > "$d/LICENSE"
  printf 'Lizenzen je Bestandteil\n' > "$d/LIZENZEN.txt"
  printf '# INSTALL\n' > "$d/INSTALL.md"
  printf 'OK hello_world.lyx\n' > "$d/EXAMPLES-STATUS.txt"
  printf 'fn main() {}\n' > "$d/examples/hello_world.lyx"
  printf 'pci\n' > "$d/share/lyx/pci.ids"
  printf 'reste\n' > "$d/.lyu_bau_x86_64.log"
  printf 'bauprotokoll\n' > "$d/bin/compiler-bau.log"
  if [ -n "$magic" ]; then
    printf '%b' "$(printf '%s' "$magic" | sed 's/\(..\)/\\x\1/g')" > "$d/bin/lyxc.exe"
    printf 'Rest\n' >> "$d/bin/lyxc.exe"
  fi
  i=0; while [ "$i" -lt "$n" ]; do printf 'u\n' > "$d/include/lyx/units/std/u$i.lyu"; i=$((i+1)); done
}

packen() { # packen <baum> -> Archivpfad auf stdout, rc des Skripts als Rueckgabe
  ZIP_NUR_PACKEN=1 ZIP_BAUM="$1" ZIP_AUSGABE="$T/aus" ZIP_MIN_LYU=3 \
    bash tools/build_zip.sh win64 > "$T/lauf.log" 2>&1
}

# ── 1) tragfaehiger Baum ─────────────────────────────────────────────────────
# 2000 Units sind kein Zierrat: die Pruefung im Skript las die Dateiliste
# frueher ueber eine Pipe in `grep -q`. Das brach beim ersten Treffer ab, das
# schreibende Ende fing sich SIGPIPE, und `set -o pipefail` machte daraus
# rc 141 -- gemeldet wurden damit genau die Eintraege, die WEIT VORNE im
# Archiv stehen (lyxc.cmd, bin/lyxc.exe), waehrend die hinteren durchgingen.
# Mit einer kurzen Liste passt alles in den Pipe-Puffer und der Fehler bleibt
# unsichtbar. Die Liste muss also laenger sein als der Puffer (64 KiB).
baum_bauen "$T/gut" 4d5a 2000
if packen "$T/gut"; then pr ok "Lauf gruen bei tragfaehigem Baum"; else
  pr fail "Lauf rot bei tragfaehigem Baum"; sed 's/^/        /' "$T/lauf.log"
fi

Z="$T/aus/lyxc-9.9.9T-win64-portabel.zip"
if [ -f "$Z" ]; then
  pr ok "Archiv heisst lyxc-<version>-win64-portabel.zip"
else
  pr fail "Archiv fehlt: $Z"
  echo "FAIL"
  exit 1
fi

unzip -tqq "$Z" >/dev/null 2>&1 && pr ok "unzip -t: Archiv ist intakt" || pr fail "unzip -t meldet das Archiv als defekt"

mapfile -t L < <(unzip -Z1 "$Z")
OBEN="$(printf '%s\n' "${L[@]}" | cut -d/ -f1 | sort -u)"
[ "$(printf '%s\n' "$OBEN" | wc -l)" -eq 1 ] && [ "$OBEN" = "lyxc-9.9.9T-win64" ] \
  && pr ok "genau ein oberster Ordner ($OBEN)" \
  || pr fail "oberste Ebene ist nicht EIN Ordner: $OBEN"

for e in lyxc.cmd lyxc.ps1 PORTABEL.txt VERSION LICENSE bin/lyxc.exe \
         include/lyx/units/std/u0.lyu share/lyx/pci.ids examples/hello_world.lyx; do
  # Here-String statt Pipe: `grep -q` bricht beim Treffer ab, und mit
  # `set -o pipefail` wuerde das SIGPIPE des schreibenden Endes als rc 141
  # durchschlagen -- genau der Fehler, den dieser Test im Skript messen soll.
  grep -qxF "lyxc-9.9.9T-win64/$e" <<<"$(printf '%s\n' "${L[@]}")" \
    && pr ok "im Archiv: $e" || pr fail "fehlt im Archiv: $e"
done

# Baureste des Quellbaums duerfen NICHT mitgehen.
grep -q '\.lyu_bau_' <<<"$(printf '%s\n' "${L[@]}")" \
  && pr fail "Baurest .lyu_bau_*.log liegt im Archiv" \
  || pr ok "Baureste (.lyu_bau_*.log) sind nicht im Archiv"
# bin/ nimmt der Nutzer in PATH auf; ein Bauprotokoll darin sieht aus wie ein
# Werkzeug.
grep -q 'bin/compiler-bau.log' <<<"$(printf '%s\n' "${L[@]}")" \
  && pr fail "bin/compiler-bau.log liegt im Archiv" \
  || pr ok "bin/ traegt kein Bauprotokoll"

# ── 2) der Starter traegt die Schalter, und zwar wirksam ─────────────────────
CMD="$(unzip -p "$Z" 'lyxc-9.9.9T-win64/lyxc.cmd')"
printf '%s' "$CMD" | tr -d '\n' | grep >/dev/null -c $'\r' \
  && pr ok "lyxc.cmd hat CRLF-Zeilenenden" \
  || pr fail "lyxc.cmd hat LF statt CRLF"
C="$(printf '%s' "$CMD" | tr -d '\r')"
grep -q -- '--target=win64' <<<"$C" && pr ok "lyxc.cmd: --target=win64 vorbelegt" || pr fail "lyxc.cmd ohne --target=win64"
grep -q -- '--format=pe' <<<"$C"    && pr ok "lyxc.cmd: --format=pe vorbelegt"    || pr fail "lyxc.cmd ohne --format=pe"
# Der Pfad muss RELATIV zum Starter sein (%~dp0) und darf keinen festen Platz
# im Dateisystem nennen — sonst ist das Archiv nicht portabel.
grep -q 'set "LYXROOT=%~dp0"' <<<"$C" \
  && pr ok "lyxc.cmd leitet den Pfad aus %~dp0 ab" \
  || pr fail "lyxc.cmd leitet den Pfad nicht aus %~dp0 ab"
grep -q -- '--std-path="%LYXROOT%include\\lyx\\units"' <<<"$C" \
  && pr ok "lyxc.cmd: --std-path zeigt relativ in den Unit-Baum" \
  || pr fail "lyxc.cmd: --std-path ist nicht relativ zum Starter"
grep -qE '^[^r].*C:\\' <<<"$C" \
  && pr fail "lyxc.cmd nennt einen festen Windows-Pfad" \
  || pr ok "lyxc.cmd nennt keinen festen Windows-Pfad"

PS="$(unzip -p "$Z" 'lyxc-9.9.9T-win64/lyxc.ps1' | tr -d '\r')"
grep -q -- '--target=win64' <<<"$PS" && grep -q 'MyInvocation' <<<"$PS" \
  && pr ok "lyxc.ps1: Schalter vorbelegt, Pfad aus dem Skriptort" \
  || pr fail "lyxc.ps1 belegt nicht vor oder kennt seinen Ort nicht"

# PORTABEL.txt muss sagen, dass nichts installiert wird — das ist die Zusage
# des Archivs und nicht Beiwerk.
unzip -p "$Z" 'lyxc-9.9.9T-win64/PORTABEL.txt' | tr -d '\r' | grep >/dev/null -c 'installiert NICHTS' \
  && pr ok "PORTABEL.txt nennt die Zusage (installiert nichts)" \
  || pr fail "PORTABEL.txt nennt die Zusage nicht"

# ── 3) Gegenprobe: kaputte Baeume muessen ROT sein ───────────────────────────
baum_bauen "$T/ohne_bin" "" 4
packen "$T/ohne_bin" \
  && pr fail "Baum ohne bin/lyxc.exe ergibt ein gruenes Archiv" \
  || pr ok "Baum ohne Compiler ist rot"
grep -q 'fehlt' "$T/lauf.log" && pr ok "und nennt den Grund" || pr fail "ohne Grund im Protokoll"

baum_bauen "$T/elf" 7f45 4
packen "$T/elf" \
  && pr fail "ELF statt PE kommt als gruenes Archiv durch" \
  || pr ok "ELF-Signatur im Archiv ist rot (MZ-Pruefung greift)"
grep -q '4d5a' "$T/lauf.log" && pr ok "und nennt die erwartete MZ-Signatur" || pr fail "ohne Nennung der Signatur"

baum_bauen "$T/leer" 4d5a 1
packen "$T/leer" \
  && pr fail "Archiv mit 1 .lyu kommt durch (Untergrenze greift nicht)" \
  || pr ok "zu wenige .lyu sind rot"

# ── 4) ZIP_BAUM ohne ZIP_NUR_PACKEN bricht ab, statt den falschen Baum zu packen
if ZIP_BAUM="$T/gut" bash tools/build_zip.sh win64 >"$T/lauf2.log" 2>&1; then
  pr fail "ZIP_BAUM ohne ZIP_NUR_PACKEN laeuft weiter"
else
  grep -q 'ZIP_NUR_PACKEN' "$T/lauf2.log" \
    && pr ok "ZIP_BAUM ohne ZIP_NUR_PACKEN bricht ab und sagt warum" \
    || pr fail "ZIP_BAUM ohne ZIP_NUR_PACKEN bricht ab, aber ohne Grund"
fi

# ── 5) unbekanntes Ziel ──────────────────────────────────────────────────────
if ZIP_NUR_PACKEN=1 ZIP_BAUM="$T/gut" bash tools/build_zip.sh linux-x86_64 >"$T/lauf3.log" 2>&1; then
  pr fail "linux-x86_64 wird als ZIP-Ziel angenommen"
else
  grep -q 'kein ZIP-Ziel' "$T/lauf3.log" \
    && pr ok "unixartiges Ziel wird abgewiesen und auf deb/dist verwiesen" \
    || pr fail "unixartiges Ziel abgewiesen, aber ohne Hinweis"
fi

# ── 6) make kennt die Ziele ──────────────────────────────────────────────────
for z in zip-win64 zip-win-arm64 zip-windows; do
  make -n "$z" >/dev/null 2>&1 && pr ok "make $z ist ein Ziel" || pr fail "make $z fehlt"
done
make -n zip-win64 2>/dev/null | grep >/dev/null -c 'tools/build_zip.sh win64' \
  && pr ok "make zip-win64 ruft tools/build_zip.sh win64" \
  || pr fail "make zip-win64 ruft das Skript nicht"

echo
if [ "$FEHLER" -eq 0 ]; then echo "ALL PASS"; exit 0; fi
echo "$FEHLER FAIL"
exit 1
