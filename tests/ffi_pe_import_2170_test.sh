#!/usr/bin/env bash
# tests/ffi_pe_import_2170_test.sh — #2170: `extern fn` auf windows-arm64.
#
# Bis 1.2.60H wies der Compiler jede `extern fn` auf diesem Ziel LAUT ab
# (#2169): EmitARM64 legte am Aufrufort die Linux-Folge mit einem GOT-Platz
# an, den nur der ELF-Lader fuellt; ein PE hat kein GLOB_DAT, der Aufruf
# waere nach Adresse 0 gesprungen. Jetzt bekommt jedes extern-Symbol einen
# Platz in DERSELBEN Importtabelle, die der Compiler fuer seine eigenen
# Win32-Aufrufe benutzt.
#
# Geprueft wird am ERZEUGNIS, denn fuer windows-arm64 gibt es keinen
# Laeufer: das Importverzeichnis wird dekodiert (DLL-Name, Hint/Name-Tabelle)
# und das ADRP+LDR-Paar an der Aufrufstelle wird ausgerechnet. Nur das
# zusammen zeigt, dass der Aufruf den Platz des RICHTIGEN Symbols trifft --
# ein Name in der Tabelle allein beweist nichts ueber den Sprung, und ein
# Sprung auf einen Platz nichts ueber den Namen darin.
#
# Beide Seiten (Arbeitsregeln, #1823): es wird auch geprueft, dass ohne
# `extern fn` KEIN zusaetzlicher Import entsteht, und dass eine Bibliothek
# ohne DLL-Entsprechung laut scheitert statt eine DLL zu raten.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

baue() {  # quelle ausgabe [ziel]
  local z="${3:-windows-arm64}"
  ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target="$z" "$1" -o "$2" ) >"$2.log" 2>&1
}

# Liest das PE-Importverzeichnis. Ausgabe je DLL eine Zeile:
#   <DLL> <Funktion>,<Funktion>,...
# und je Benutzeraufruf (ADRP x9 + LDR x9 + BLR x9) eine Zeile
#   RUF <RVA des IAT-Platzes>
cat > "$TMP/pe.py" <<'PY'
import sys, struct
d = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', d, 0x3c)[0]
nsec = struct.unpack_from('<H', d, pe + 6)[0]
optsz = struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<Q', d, pe + 24 + 24)[0]
secs = {}
for i in range(nsec):
    o = pe + 24 + optsz + i * 40
    nm = d[o:o+8].rstrip(b'\0').decode()
    vs, va, rs, pr = struct.unpack_from('<IIII', d, o + 8)
    secs[nm] = (va, vs, rs, pr)
def r2o(va):
    for va0, vs, rs, pr in secs.values():
        if va0 <= va < va0 + max(vs, rs):
            return pr + (va - va0)
    return None
# PE32+: das DataDirectory beginnt 112 Byte im Optional-Header, Import ist [1].
imp = struct.unpack_from('<I', d, pe + 24 + 112 + 8)[0]
o = r2o(imp); n = 0
slots = {}
while True:
    oft, ts, fc, nameva, ft = struct.unpack_from('<IIIII', d, o + n * 20)
    if oft == 0 and nameva == 0 and ft == 0:
        break
    no = r2o(nameva)
    dll = d[no:d.index(b'\0', no)].decode()
    t = r2o(oft); k = 0; fns = []
    while True:
        v = struct.unpack_from('<Q', d, t + k * 8)[0]
        if v == 0:
            break
        ho = r2o(v)
        nm = d[ho+2:d.index(b'\0', ho+2)].decode()
        fns.append(nm)
        slots[ft + k * 8] = nm
        k += 1
    if (ft % 8) != 0:
        print('UNAUSGERICHTET %s 0x%x' % (dll, ft))
    print('%s %s' % (dll, ','.join(fns)))
    n += 1
tva, tvs, trs, tpr = secs['.text']
for off in range(0, trs - 8, 4):
    w1, w2, w3 = struct.unpack_from('<III', d, tpr + off)
    if (w1 & 0x9f000000) == 0x90000000 and (w1 & 31) == 9 \
       and (w2 & 0xffc003ff) == 0xf9400129 and w3 == 0xd63f0120:
        immlo = (w1 >> 29) & 3
        immhi = (w1 >> 5) & 0x7ffff
        imm = (immhi << 2) | immlo
        if imm & (1 << 20):
            imm -= (1 << 21)
        tgt = ((base + tva + off) & ~0xfff) + (imm << 12) + ((w2 >> 10) & 0xfff) * 8
        rva = tgt - base
        print('RUF 0x%x %s' % (rva, slots.get(rva, '?')))
PY

# --- 1: pow aus libm landet in msvcrt.dll, und der Aufruf trifft es --------
cat > "$TMP/pow.lyx" <<'LYX'
@cap(system.ffi)
extern fn pow(b: f64, e: f64): f64 link "libm.so.6";
fn main(): int64 { var r: f64 := pow(2.0, 5.0); return r as int64; }
LYX
if baue "$TMP/pow.lyx" "$TMP/pow.exe"; then
  AUS="$(python3 "$TMP/pe.py" "$TMP/pow.exe" 2>&1)"
  if echo "$AUS" | grep >/dev/null -c "^msvcrt.dll .*\bpow\b"; then
    ok "pow steht als Import in msvcrt.dll"
  else
    nok "pow nicht in msvcrt.dll: $(echo "$AUS" | grep msvcrt)"
  fi
  # Der Aufruf im Benutzercode muss genau den Platz von pow treffen. Ein
  # Treffer auf irgendeinen Platz waere auch von einer falschen Rechnung
  # erfuellt -- deshalb wird der NAME am Platz verlangt.
  if echo "$AUS" | grep >/dev/null -cE "^RUF 0x[0-9a-f]+ pow$"; then
    ok "Aufrufstelle trifft den IAT-Platz von pow"
  else
    nok "kein Aufruf auf pow: $(echo "$AUS" | grep '^RUF' | tr '\n' ' ')"
  fi
  if echo "$AUS" | grep >/dev/null -c UNAUSGERICHTET; then
    nok "Thunk-Feld nicht auf 8-Byte-Grenze: $(echo "$AUS" | grep UNAUSGERICHTET)"
  else
    ok "alle Thunk-Felder 8-Byte-ausgerichtet"
  fi
else
  nok "pow uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/pow.exe.log")"
fi

# --- 2: eine DLL, die es in der Compilertabelle NICHT gibt -----------------
# Erzeugt einen fuenften Importdeskriptor. Das IDT ist (DLLs+1)*20 Byte lang
# und bei ungerader DLL-Zahl nicht durch 8 teilbar -- genau die Falle aus
# #2795, die hier wieder aufgeht, wenn die Ausrichtung nicht nachgerechnet
# wird.
cat > "$TMP/ssl.lyx" <<'LYX'
@cap(system.ffi)
extern fn SSL_library_init(): int64 link "libssl.so.3";
fn main(): int64 { return SSL_library_init(); }
LYX
if baue "$TMP/ssl.lyx" "$TMP/ssl.exe"; then
  AUS="$(python3 "$TMP/pe.py" "$TMP/ssl.exe" 2>&1)"
  if echo "$AUS" | grep >/dev/null -c "^libssl-3-arm64.dll SSL_library_init$"; then
    ok "neue DLL als eigener Importdeskriptor"
  else
    nok "libssl fehlt: $(echo "$AUS" | grep -i ssl)"
  fi
  if echo "$AUS" | grep >/dev/null -cE "^RUF 0x[0-9a-f]+ SSL_library_init$"; then
    ok "Aufruf trifft den Platz in der neuen DLL"
  else
    nok "Aufruf trifft die neue DLL nicht"
  fi
  if echo "$AUS" | grep >/dev/null -c UNAUSGERICHTET; then
    nok "fuenf DLLs: Thunk-Feld unausgerichtet (#2795)"
  else
    ok "fuenf DLLs: Ausrichtung haelt"
  fi
else
  nok "libssl uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/ssl.exe.log")"
fi

# --- 3: Winsock-Namen gehoeren nach ws2_32, nicht nach msvcrt --------------
# Die link-Klausel lautet auf UNIX "libc"; socket, connect und ihresgleichen
# stehen unter Windows aber nicht in msvcrt. Entschieden wird am
# FUNKTIONSNAMEN, wie in win_x86.lyx (wxb_istWinsock).
cat > "$TMP/sock.lyx" <<'LYX'
@cap(system.ffi)
extern fn socket(d: int64, t: int64, p: int64): int64 link "libc.so.6";
fn main(): int64 { return socket(2, 1, 0); }
LYX
if baue "$TMP/sock.lyx" "$TMP/sock.exe"; then
  AUS="$(python3 "$TMP/pe.py" "$TMP/sock.exe" 2>&1)"
  if echo "$AUS" | grep >/dev/null -c "^WS2_32.DLL socket$"; then
    ok "socket kommt aus WS2_32.DLL"
  else
    nok "socket nicht aus ws2_32: $(echo "$AUS" | grep -iE 'ws2|socket')"
  fi
  # Gegenseite: es darf NICHT zusaetzlich in msvcrt stehen.
  if echo "$AUS" | grep "^msvcrt.dll" | grep >/dev/null -c socket; then
    nok "socket steht auch in msvcrt.dll"
  else
    ok "socket steht nicht in msvcrt.dll"
  fi
else
  nok "socket uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/sock.exe.log")"
fi

# --- 3b: die Bibliothek des Bestands, nicht nur ein Kunstfall -------------
# std/net/socket_win.lyx ist der Weg, auf dem Lyx-Programme unter Windows
# Netzwerk machen (WSAStartup vor dem ersten Aufruf, closesocket statt
# close). Bis 1.2.60H war die Unit auf windows-arm64 unbenutzbar, weil jede
# ihrer extern-Deklarationen die Abweisung ausloeste -- win64 konnte sie,
# windows-arm64 nicht. Genau der Rueckstand, um den es in #2170 geht.
cat > "$TMP/swin.lyx" <<'LYX'
import std.net.socket_win;
fn main(): int64 {
  var rc: int64 := WinsockInit();
  var s: int64 := WinTCPSocket();
  var w: int64 := WinTCPClose(s);
  return rc + w;
}
LYX
if baue "$TMP/swin.lyx" "$TMP/swin.exe"; then
  AUS="$(python3 "$TMP/pe.py" "$TMP/swin.exe" 2>&1)"
  Z="$(echo "$AUS" | grep '^WS2_32.DLL')"
  FEHLT=""
  for f in WSAStartup socket closesocket; do
    echo "$Z" | grep >/dev/null -c "\b$f\b" || FEHLT="$FEHLT $f"
  done
  if [ -z "$FEHLT" ]; then
    ok "std.net.socket_win: WSAStartup, socket, closesocket aus WS2_32.DLL"
  else
    nok "std.net.socket_win, fehlende Importe:$FEHLT"
  fi
else
  nok "std.net.socket_win uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/swin.exe.log")"
fi

# --- 4: ohne extern fn kein zusaetzlicher Import ---------------------------
# Ohne diese Gegenprobe waere der Test auch von einem Compiler erfuellt, der
# jedem Programm wahllos Importe anhaengt.
printf 'fn main(): int64 { return 7; }\n' > "$TMP/ohne.lyx"
if baue "$TMP/ohne.lyx" "$TMP/ohne.exe"; then
  AUS="$(python3 "$TMP/pe.py" "$TMP/ohne.exe" 2>&1)"
  N="$(echo "$AUS" | grep -cvE '^RUF|^$')"
  if [ "$N" -eq 4 ]; then
    ok "ohne extern fn genau die vier Compiler-DLLs"
  else
    nok "ohne extern fn $N DLLs: $(echo "$AUS" | grep -vE '^RUF' | cut -d' ' -f1 | tr '\n' ' ')"
  fi
else
  nok "Programm ohne extern fn uebersetzt nicht"
fi

# --- 5: Bibliothek ohne DLL-Entsprechung scheitert laut --------------------
# Eine geratene DLL waere ein Erzeugnis, das erst der Windows-Lader abweist,
# also mit einer Meldung, die nichts mit dem Quelltext zu tun hat.
cat > "$TMP/unbek.lyx" <<'LYX'
@cap(system.ffi)
extern fn frobnicate(x: int64): int64 link "libfrobnitz.so.1";
fn main(): int64 { return frobnicate(1); }
LYX
if baue "$TMP/unbek.lyx" "$TMP/unbek.exe"; then
  nok "unbekannte Bibliothek uebersetzt (DLL geraten?)"
else
  if grep -q "keine DLL-Entsprechung" "$TMP/unbek.exe.log" \
     && grep -q "libfrobnitz.so.1" "$TMP/unbek.exe.log"; then
    ok "unbekannte Bibliothek laut abgewiesen, Name genannt"
  else
    nok "Meldung nennt die Bibliothek nicht: $(grep -m1 -iE 'error' "$TMP/unbek.exe.log")"
  fi
fi

# --- 6: macos-arm64 bleibt abgewiesen -------------------------------------
# Die Mach-O-Haelfte von #2170 (dyld-Bindungen, ad-hoc-Signatur) ist NICHT
# umgesetzt. Dieser Punkt haelt die Meldung dort am Leben: faellt sie weg,
# weil jemand die Sperre pauschal entfernt, wird dieser Test rot statt eines
# Erzeugnisses, das zur Laufzeit nach 0 springt.
if baue "$TMP/pow.lyx" "$TMP/pow.macho" macos-arm64; then
  nok "macos-arm64: extern fn uebersetzt, obwohl es dort keine Bindung gibt"
else
  if grep -q "nicht gebunden" "$TMP/pow.macho.log"; then
    ok "macos-arm64 weiterhin laut abgewiesen (#2169)"
  else
    nok "macos-arm64: andere Meldung: $(grep -m1 -iE 'error' "$TMP/pow.macho.log")"
  fi
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
