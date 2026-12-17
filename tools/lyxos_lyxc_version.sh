#!/usr/bin/env bash
# tools/lyxos_lyxc_version.sh — laeuft lyxc AUF LyxOS, und nennt es die richtige Version?
#
# Baut lyxc fuer --target=lyxos (LBF), spielt es in eine KOPIE des LyxOS-Abbilds,
# bootet die Kopie headless unter QEMU (KVM, OVMF), tippt `lyxc --version` in das
# Terminal des Gastes und liest den Bildschirm per OCR. Urteil:
#
#   0   der Gast nennt "lyxc <Version aus Makefile>"
#   1   anderer Stand: Programm bricht ab (Ring-3-Fehler auf der seriellen
#       Konsole) oder keine Versionszeile im Terminal
#   77  Voraussetzung fehlt (KVM, QEMU, OVMF, tesseract, LyxOS-Abbild) — LAUT,
#       und ausdruecklich NICHT gruen: ein uebersprungener Lauf belegt nichts
#
# Warum es das gibt: der Linux-Lader (src.tools.lbf.loader) fuehrt LyxOS-Abbilder
# unter Linux aus und liefert Syscall-Ergebnisse in rax statt rdx; alles, was
# Speicher anfordert, faultet dort — lyxc auf LyxOS ist damit von aussen NICHT
# messbar (CLAUDE.md, Messsonden). Nur der echte Kernel in QEMU sagt, ob es laeuft.
#
# Gehoert in jeden Nachweislauf vor einem PR (neben Fixpunkt, make test,
# make test-lyx), ist aber KEIN Ziel von `make test`: es braucht das Abbild aus
# dem Nachbarprojekt lyx-os und KVM. Der Lauf dauert etwa eine Minute.
#
# Umgebung:  LYX_OS_DIR   Wurzel von lyx-os (Standard ../lyx-os neben dem Repo
#                          bzw. /home/andreas/PhpstormProjects/lyx-os)
#            LYXC         Compiler (Standard ./lyxc)
#            LYX_LBF      fertiges lyxc.lbf statt es zu bauen
#            WORK         Arbeitsverzeichnis fuer Kopien (Standard mktemp)
# Ins lyx-os-Verzeichnis wird NIE geschrieben; alles geschieht auf Kopien.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
OSDIR="${LYX_OS_DIR:-}"
[ -z "$OSDIR" ] && for d in "$ROOT/../lyx-os" /home/andreas/PhpstormProjects/lyx-os; do [ -d "$d/bootloader" ] && OSDIR="$d" && break; done
WORK="${WORK:-$(mktemp -d)}"; mkdir -p "$WORK"
QPID=""
cleanup() { [ -n "$QPID" ] && kill "$QPID" 2>/dev/null; [ -z "${KEEP:-}" ] && rm -rf "$WORK"; }
trap cleanup EXIT
skip() { echo "SKIP (77): $1 — das ist KEIN Nachweis"; exit 77; }

[ -c /dev/kvm ] && [ -w /dev/kvm ] || skip "kein schreibbares /dev/kvm"
command -v qemu-system-x86_64 >/dev/null || skip "qemu-system-x86_64 fehlt"
command -v tesseract >/dev/null || skip "tesseract fehlt"
command -v mcopy >/dev/null || skip "mtools (mcopy) fehlt"
python3 -c "from PIL import Image" 2>/dev/null || skip "python3-pil fehlt"
OVMF_CODE=""; OVMF_VARS=""
for d in /usr/share/OVMF /usr/share/edk2/ovmf /usr/share/edk2-ovmf; do
  for s in _4M ""; do [ -f "$d/OVMF_CODE$s.fd" ] && [ -f "$d/OVMF_VARS$s.fd" ] && OVMF_CODE="$d/OVMF_CODE$s.fd" && OVMF_VARS="$d/OVMF_VARS$s.fd" && break 2; done
done
[ -n "$OVMF_CODE" ] || skip "OVMF fehlt"
[ -n "$OSDIR" ] || skip "lyx-os nicht gefunden (LYX_OS_DIR setzen)"
BOOT="$OSDIR/bootloader/lyx_boot.img"; DATA="$OSDIR/bootloader/data.img"; QTYPE="$OSDIR/tools/qtype.py"
[ -f "$BOOT" ] && [ -f "$DATA" ] && [ -f "$QTYPE" ] || skip "LyxOS-Abbild oder tools/qtype.py fehlt in $OSDIR (bash bootloader/build.sh)"

WANT="$(sed -n 's/^VERSION  *:= *\([0-9A-Za-z.]*\).*/\1/p' "$ROOT/Makefile" | head -1)"
echo "== lyxc auf LyxOS: erwartet 'lyxc $WANT' =="

LBF="${LYX_LBF:-$WORK/lyxc.lbf}"
if [ -z "${LYX_LBF:-}" ]; then
  ( cd "$ROOT" && ulimit -v 8000000 && "$LYXC" --std-path="$ROOT" --target=lyxos src/lyxc.lyx -o "$LBF" ) >"$WORK/bau.log" 2>&1 \
    || { echo "FAIL: lyxc --target=lyxos baut sich nicht selbst"; tail -3 "$WORK/bau.log"; exit 1; }
fi
IMG="$WORK/boot.img"; cp "$BOOT" "$IMG"; cp "$DATA" "$WORK/data.img"; cp "$OVMF_VARS" "$WORK/vars.fd"
# Partition 1 (EFI) beginnt bei LBA 2048: dort liegen kernel, term.lbf, vega.
# ZIEL IST ::/bin: das Terminal startet /bin/lyxc.lbf. Eine Kopie nach ::/ wurde
# nie ausgefuehrt, das Abbild bringt sein eigenes (aelteres) /bin/lyxc.lbf mit --
# alle ersten Messungen haben dieses alte Programm gemessen (Wirkung, nicht
# Anwesenheit; darum unten die Groessenpruefung am Kernelprotokoll).
mcopy -o -i "$IMG@@$((2048*512))" "$LBF" ::/bin/lyxc.lbf || { echo "FAIL: lyxc.lbf nicht ins Abbild kopierbar"; exit 1; }
LBFSIZE="$(stat -c %s "$LBF")"

SER="$WORK/ser.txt"; SOCK="$WORK/q.sock"; : > "$SER"
qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -machine pc -m 1024M \
  -drive if=pflash,format=raw,unit=0,file="$OVMF_CODE",readonly=on -drive if=pflash,format=raw,unit=1,file="$WORK/vars.fd" \
  -drive file="$IMG",format=raw,if=ide,index=0 -drive file="$WORK/data.img",format=raw,if=ide,index=1 \
  -netdev user,id=n0 -device e1000,netdev=n0 -display none -serial file:"$SER" -no-reboot \
  -qmp unix:"$SOCK",server,nowait >/dev/null 2>&1 </dev/null &
QPID=$!
for i in $(seq 1 90); do grep -q "Plaetze eingesammelt" "$SER" 2>/dev/null && break; sleep 1; done
grep -q "Plaetze eingesammelt" "$SER" || { echo "FAIL: LyxOS kam in 90 s nicht hoch"; exit 1; }
sleep 12   # Desktop und Terminal fertig aufbauen lassen

python3 "$QTYPE" "$SOCK" "lyxc --version
" >/dev/null 2>&1 || { echo "FAIL: Eingabe per QMP gescheitert"; exit 1; }
sleep 10
python3 - "$SOCK" "$WORK/scr.ppm" <<'PY'
import json,socket,sys
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); f=s.makefile('rw')
f.readline(); f.write('{"execute":"qmp_capabilities"}\n'); f.flush(); f.readline()
f.write(json.dumps({"execute":"screendump","arguments":{"filename":sys.argv[2]}})+"\n"); f.flush()
while 'return' not in json.loads(f.readline()): pass
PY
python3 -c "
from PIL import Image
Image.open('$WORK/scr.ppm').crop((80,110,980,420)).resize((1800,620)).save('$WORK/scr.png')"
TEXT="$(tesseract "$WORK/scr.png" - 2>/dev/null)"
echo "$TEXT" | sed '/^$/d' | head -8 | sed 's/^/   | /'

# Hat der Kernel WIRKLICH unsere Datei geladen? (Das Protokoll nennt Pfad und Groesse.)
# Das LBF-Kopffeld file_size ist 0; der Kernel nennt die Summe der Abschnitte (bei
# 13037568 Byte Datei gemessen: 12836864). Gleichheit waere zu streng -- das
# mitgelieferte alte lyxc.lbf hat 3,7 MB, ein Anteil von >= 90 % trennt sauber.
GELADEN="$(sed -n 's/.*lbf    \/bin\/lyxc.lbf size=\([0-9]*\) .*/\1/p' "$SER" | tail -1)"
if [ -z "$GELADEN" ] || [ $((GELADEN * 100)) -lt $((LBFSIZE * 90)) ]; then
  echo "FAIL: der Kernel hat /bin/lyxc.lbf nicht in der Groesse unserer Datei ($LBFSIZE) geladen (geladen: ${GELADEN:-nichts}) -- gemessen wurde ein anderes Programm:"
  grep "/bin/lyxc.lbf" "$SER" | head -2 | cut -c1-120 | sed 's/^/   /'
  exit 1
fi
FAULTS="$(grep -c 'ring-3 fault' "$SER")"
# Die Versionszeile ist eine ANDERE Zeile als die getippte (die enthaelt "--version").
if echo "$TEXT" | grep -v -- '--version' | grep -q "lyxc *$WANT"; then
  echo "PASS: lyxc laeuft auf LyxOS und nennt $WANT"; exit 0
fi
# Tesseract liest "lyxc" im Terminal gelegentlich als "lyxe" (1.3.6C: dreimal, das Bild
# und die serielle Konsole zeigten die richtige Zeile). Die serielle Konsole traegt die
# Ausgabe des Gastprogramms im Klartext; die Datei ist oben schon als die eigene belegt.
if grep -qx "lyxc $WANT" "$SER" 2>/dev/null; then
  echo "PASS: lyxc laeuft auf LyxOS und nennt $WANT (serielle Konsole; OCR las: $(echo "$TEXT" | grep -v -- '--version' | grep -m1 -i 'lyx[ce] ' | tr -d '\n'))"; exit 0
fi
if [ "$FAULTS" -gt 0 ]; then
  echo "FAIL: lyxc bricht auf LyxOS ab ($FAULTS Ring-3-Fehler auf der seriellen Konsole):"
  grep -m1 -A1 "CR2" "$SER" | sed 's/^/   /'
else
  echo "FAIL: keine Versionszeile 'lyxc $WANT' im Terminal (und kein Absturz gemeldet)"
fi
[ -n "${KEEP:-}" ] && echo "   Bild: $WORK/scr.png  seriell: $SER"
exit 1
