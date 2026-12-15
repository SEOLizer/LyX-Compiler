#!/usr/bin/env bash
# tests/win64_syscalls_test.sh — #1678: keine Linux-Syscalls in PE-Dateien.
#
# Ein `syscall`-Befehl in einer PE-Datei ruft auf Windows einen NT-Dienst mit
# ganz anderer Bedeutung auf, und die Argumente stehen in den falschen
# Registern (Windows nimmt r10, nicht rdi). Beim Freigeben hat genau das Wines
# Buchfuehrung ueber die Speicherbereiche zerstoert:
#
#   create_view: Zusicherung »view->protect & VPROT_SYSTEM« nicht erfuellt
#
# Der win64-Ruecken ersetzte `mmap` durch einen VirtualAlloc-Helfer, fuer
# `munmap` gab es keinen Gegenpart — jedes `free` ueber APOOL_MAX war ein
# Schuss ins Blaue.
#
# Geprueft wird auf ZWEI Wegen, weil beide fuer sich zu wenig sagen:
#   * in den BYTES, weil das deterministisch ist und kein Wine braucht,
#   * unter WINE, weil nur der echte Lader zeigt, dass es auch laeuft.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

# Wie viele rohe Syscalls duerfen noch drinstehen und mit welchen Nummern.
# Stand 1.1.5C: drei, alle nachweislich unerreichbar (siehe unten). Die Zahl
# ist eine SCHRANKE, kein Ziel — sie darf nur sinken. Wer sie erhoehen will,
# braucht einen Grund im Ticket.
#
# #2461: von drei auf NULL gesenkt. Seit write/read/open/close/lseek ueber die
# Win32-API gehen und exit_group auf ExitProcess, enthalten diese drei
# Programme keinen rohen Syscall mehr — gemessen, nicht gehofft. Die Schranke
# auf 3 stehen zu lassen waere eine Waechtermeldung, die nichts mehr bewacht.
#
# Null ist hier die richtige Schranke und kein Uebermut: taucht wieder einer
# auf, ist das eine neue Luecke und soll laut sein. Grosse Programme (lyxc.exe
# selbst) tragen weiterhin welche — Prozess- und Verzeichnisaufrufe, die
# dieser Test nicht erzeugt.
ERLAUBT=0

zaehle() {   # Datei -> "gesamt|nr:anzahl,..."
  python3 - "$1" <<'PY'
import sys, collections
d = open(sys.argv[1], 'rb').read()
pos = [i for i in range(len(d) - 1) if d[i] == 0x0F and d[i+1] == 0x05]
# #2324: `0F 05` im Bytestrom ist nicht zwingend ein `syscall`-BEFEHL — es kann
# auch MITTEN in einem anderen Befehl stehen. Gesehen bei einem `call rel32`
# mit der Verschiebung 0xFFFF050F: dort stehen die beiden Bytes als Teil der
# Weite. Ein solcher Treffer wandert mit dem Code-Layout, taucht also auf und
# verschwindet, sobald sich irgendwo eine Laenge aendert — genau so wurde
# dieser Test rot, obwohl die ECHTEN Syscalls (1, 231, 231) unveraendert waren.
#
# Das ist die Lehre aus #1370 auf der Zaehlseite: verglichen werden
# BEFEHLSGRENZEN, nicht Text. Ein vollstaendiger Dekodierer waere hier zu
# viel; es genuegt, die Faelle auszuschliessen, in denen die beiden Bytes
# nachweislich in der Verschiebung eines unmittelbar davorstehenden Ruf- oder
# Sprungbefehls liegen (E8/E9 rel32, 0F 8x rel32). Die Weite ist vier Byte
# lang, `0F 05` kann darin an drei Stellen beginnen.
# #2682: `in_verschiebung` ist weg. Sie entschaerfte nur EINEN Sonderfall --
# `0F 05` in der Weite eines Ruf- oder Sprungbefehls -- und liess alles andere
# als Syscall durchgehen. Gemessen bei 1.2.56C: `var x: int64 := 0x050F;`
# machte das win64-Ziel unbaubar, bei NULL `syscall` im PE.
#
# Gezaehlt wird jetzt nur die VOLLSTAENDIGE Folge, genauso wie
# wxb_replaceSyscallNr sie verlangt und wie wxb_pruefeSyscalls sie seit #2682
# verlangt. Die drei muessen denselben Begriff von "Syscall" haben: einen, den
# der Ersetzer nicht sieht, kann niemand zuordnen.

c = collections.Counter()
for p in pos:
    nr = None
    if p >= 10 and d[p-10] == 0x48 and d[p-9] == 0xB8 and d[p-4:p] == b'\x00\x00\x00\x00':
        nr = int.from_bytes(d[p-8:p-4], 'little')     # movabs rax, imm64 (obere vier Byte 0)
    elif p >= 7 and d[p-7] == 0x48 and d[p-6] == 0xC7 and d[p-5] == 0xC0:
        nr = int.from_bytes(d[p-4:p], 'little')       # mov rax, imm32 (#3204: cg_genArrayNewEx)
    elif p >= 5 and d[p-5] == 0xB8:
        nr = int.from_bytes(d[p-4:p], 'little')       # mov eax, imm32
    else:
        continue                                      # kein Befehl, nur Bytes (#2682)
    c[nr] += 1
print("%d|%s" % (sum(c.values()), ",".join("%s:%d" % (k, v) for k, v in sorted(c.items(), key=lambda x: (x[0] is None, x[0])))))
PY
}

baue() {     # Name, Quelle -> $TMP/<name>.exe
  printf '%s' "$2" > "$TMP/$1.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" --target=win64 --format=pe -o "$TMP/$1.exe" >"$TMP/$1.log" 2>&1
}

# ---------------------------------------------------------------- Programme
# Drei Formen, weil sie unterschiedliche Emissionswege nehmen: die
# Speicherverwaltung der stdlib, der direkte Aufruf und das Array-Wachstum
# (letzteres laedt die Nummer in der KURZFORM `mov eax, 9`, an der der
# Ersetzer bis 1.1.5B vorbeiging).
P_ALLOC='import std.io;
import std.alloc;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 300) { var p: int64 := alloc(1048576); poke64(p, i); free(p, 1048576); i := i + 1; }
  PrintLn("alloc-frei-durch");
  return 0;
}'
P_DIREKT='import std.io;
import std.alloc;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 200) {
    var p: int64 := mmap(0, 1048576, 3, 34, -1, 0);
    poke64(p, i);
    munmap(p, 1048576);
    i := i + 1;
  }
  PrintLn("mmap-munmap-durch");
  return 0;
}'
P_ARRAY='import std.io;
fn main(): int64 {
  var a: int64[];
  var i: int64 := 0;
  while (i < 200) { a.push(i * 3); i := i + 1; }
  PrintLn("a199=" + IntToStr(a[199]));
  return 0;
}'

# #3204: `new T[n]` laedt die mmap-Nummer als `mov rax, imm32` (48 C7 C0), eine
# dritte Form neben movabs und mov eax. Unter wine laeuft der Syscall trotzdem
# durch (wine sitzt auf dem Linux-Kern) -- NUR die Bytes verraten ihn.
P_NEU='import std.io;
fn main(): int64 {
  var n: int64 := 6;
  var a: int64[] := new int64[4];
  var b: int64[] := new int64[n];
  a[1] := 5; b[5] := 7;
  PrintLn("neu=" + IntToStr(a[1] + b[5]));
  return 0;
}'

for fall in "alloc:$P_ALLOC" "direkt:$P_DIREKT" "array:$P_ARRAY" "neu:$P_NEU"; do
  name="${fall%%:*}"; src="${fall#*:}"
  if ! baue "$name" "$src"; then
    no "$name uebersetzt" "$(grep -iE 'error' "$TMP/$name.log" | head -1)"
    continue
  fi
  ok "$name uebersetzt"

  erg=$(zaehle "$TMP/$name.exe")
  n="${erg%%|*}"; verteilung="${erg#*|}"

  if [ "$n" -le "$ERLAUBT" ]; then
    ok "$name: $n rohe Syscalls (Schranke $ERLAUBT) [$verteilung]"
  else
    no "$name: $n rohe Syscalls, erlaubt sind $ERLAUBT" "$verteilung"
  fi

  # Die beiden Nummern, um die es in #1678 geht, muessen VERSCHWUNDEN sein.
  # Die Gesamtzahl allein genuegt nicht: sie koennte stimmen, waehrend
  # ausgerechnet mmap oder munmap noch drinsteht.
  # #2461: dazu die fuenf Datei-Nummern. Sie gehoeren zur selben Familie:
  # write(1), read(0), open(2), close(3), lseek(8). Dass die Gesamtzahl passt,
  # sagt ueber die EINZELNE Nummer nichts — genau deshalb steht hier eine
  # Liste und keine Summe.
  for nr in 9 11 0 1 2 3 8; do
    if echo "$verteilung" | grep -qE "(^|,)$nr:"; then
      no "$name: Syscall $nr steht noch im Code" "$verteilung"
    else
      ok "$name: kein Syscall $nr mehr"
    fi
  done
done

# #3194: Ein LEERES Programm darf kein einziges `0F 05` enthalten -- auch nicht
# als "Bytepaar ohne Nummernladung". Der Zaehler oben (und wxb_pruefeSyscalls)
# wertet nur vollstaendige Folgen als Syscall; ein Syscall, dessen Nummer nicht
# unmittelbar davor geladen wird, faellt durch das Raster und gilt als Datum.
# Genau so blieben beide Syscalls von __lyx_stack_fail roh im PE (das Linux-Muster
# `mov rax,1; mov rdi,2; lea; mov rdx,24; syscall` ladet die Nummer zuerst), und
# wine fuehrt sie auf dem Linux-Kern trotzdem aus -- nur die Bytes verraten es.
printf 'fn main(): int64 { return 0; }\n' > "$TMP/leer.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/leer.lyx" --target=win64 --format=pe -o "$TMP/leer.exe" >"$TMP/leer.log" 2>&1; then
  paare=$(python3 -c "
import sys
d=open(sys.argv[1],'rb').read()
print(sum(1 for i in range(len(d)-1) if d[i]==0x0F and d[i+1]==0x05))" "$TMP/leer.exe")
  if [ "$paare" = 0 ]; then ok "leeres Programm: kein 0F 05 im PE (#3194)"; else no "leeres Programm: $paare Bytepaare 0F 05 im PE"; fi
else no "leeres Programm uebersetzt" "$(grep -m1 -i error "$TMP/leer.log")"; fi

# ---------------------------------------------------------------- Wine
# Die Bytes koennen sauber sein und das Ergebnis trotzdem falsch — der Helfer
# muss auch das Richtige tun. 300 Zyklen zu 1 MB laufen nur durch, wenn der
# Speicher wirklich zurueckgegeben wird.
if command -v wine >/dev/null 2>&1; then
  for fall in "alloc:alloc-frei-durch" "direkt:mmap-munmap-durch" "array:a199=597" "neu:neu=12"; do
    name="${fall%%:*}"; erwartet="${fall#*:}"
    [ -f "$TMP/$name.exe" ] || continue
    aus=$(cd "$TMP" && WINEDEBUG=-all timeout 300 wine "$name.exe" 2>"$TMP/$name.err" | tail -1)
    if [ "$aus" = "$erwartet" ]; then
      ok "wine: $name laeuft durch"
    else
      no "wine: $name laeuft durch" "erhalten '$aus'; $(grep -m1 -iE 'assert|Zusicherung|exception' "$TMP/$name.err")"
    fi
  done
else
  echo "SKIP wine nicht vorhanden"
fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
