#!/bin/bash
# #2682  Der Zaehler der rohen Linux-Syscalls im PE meldete mehr, als im
#        Erzeugnis steht. Er suchte die zwei Bytes `0F 05` im Codebereich und
#        entschied damit ueber BEFEHLSGRENZEN, die ein Bytescan nicht kennen
#        kann (#1370). #2324 hatte nur einen Sonderfall entschaerft: `0F 05`
#        in der Weite eines Ruf- oder Sprungbefehls.
#
#        Gemessen bei 1.2.56C, und schwerer als die Meldung sagte: die Zahl
#        weist den Bau AB (#2519), eine Konstante machte das Ziel also
#        unbaubar.
#
#          var x: int64 := 0x050F;   ->  error: win64: 1 rohe Linux-Syscalls
#                                        bleiben im PE stehen, KEIN Erzeugnis
#          dasselbe ohne Konstante   ->  80.896 Byte Erzeugnis
#          objdump im PE             ->  NULL syscall in beiden Faellen
#
#        0x050F ist als 32-Bit-Unmittelbarwert die Bytefolge 0F 05 00 00.
#
#        Seit dem Fix wird nur die VOLLSTAENDIGE Folge gezaehlt, genauso wie
#        wxb_replaceSyscallNr sie verlangt. Das ist das tragende Argument:
#        einen Syscall, den der Ersetzer nicht sieht, kann der Zaehler nicht
#        zuordnen -- die beiden muessen denselben Begriff von "Syscall" haben.
#
# Geprueft werden BEIDE Seiten: die Konstante darf nichts ausloesen UND ein
# echter roher Syscall muss weiter gemeldet werden, mit seiner Nummer. Ein
# Test, der nur die erste Haelfte prueft, waere auch von einem Zaehler
# erfuellt, der gar nichts mehr findet.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# objdump mit PE-Ziel: fehlt es, laufen die PE-Zaehlungen als Hinweis.
HAT_OBJDUMP=0
command -v objdump >/dev/null 2>&1 && HAT_OBJDUMP=1

im_pe() {   # $1 exe -> Zahl der syscall-Befehle
  objdump -d --target=pei-x86-64 "$1" 2>/dev/null | grep -c syscall
}

cat > "$T/konstante.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  // 0x050F ist als 32-Bit-Unmittelbarwert die Bytefolge 0F 05 00 00 --
  // dieselben zwei Bytes, mit denen der syscall-Befehl anfaengt.
  var x: int64 := 0x050F;
  PrintInt(x); PrintLn("");
  return 0;
}
LYX

cat > "$T/ohne.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var x: int64 := 1234;
  PrintInt(x); PrintLn("");
  return 0;
}
LYX

# sys_stat hat keine Win32-Entsprechung und bleibt roh im PE stehen.
cat > "$T/echt.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var r: int64 := sys_stat("x.txt"c, 0);
  PrintInt(r); PrintLn("");
  return 0;
}
LYX

baue() {   # $1 Name, $2 zusaetzliche Flags -> rc, Ausgabe in $T/$1.log
  ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" --target=win64 --format=pe $2 \
      "$T/$1.lyx" -o "$T/$1.exe" ) > "$T/$1.log" 2>&1
}

# ── 1) Die Konstante darf den Bau nicht abweisen
if baue konstante ""; then
  pr ok "die Konstante 0x050F laesst sich fuer win64 bauen"
  if [ -s "$T/konstante.exe" ]; then
    pr ok "und es entsteht ein Erzeugnis ($(stat -c%s "$T/konstante.exe") Byte)"
  else
    pr no "kein Erzeugnis, obwohl der Aufruf gelang"
  fi
else
  pr no "die Konstante 0x050F weist den Bau ab: $(grep -E '^error' "$T/konstante.log" | head -1)"
fi
if grep -q "rohe Linux-Syscalls" "$T/konstante.log"; then
  pr no "die Konstante wird als roher Syscall gemeldet: $(grep -E 'rohe Linux' "$T/konstante.log" | head -1)"
else
  pr ok "die Konstante wird nicht als roher Syscall gemeldet"
fi

# ── 2) Gegenprobe: ein ECHTER roher Syscall muss weiter gemeldet werden
baue echt "--win64-syscalls=warnen"
if grep -q "rohe Linux-Syscalls" "$T/echt.log"; then
  pr ok "ein echter roher Syscall wird weiter gemeldet"
else
  pr no "ein echter roher Syscall wird NICHT mehr gemeldet -- der Zaehler findet nichts"
fi
# Die Nummer muss dabei benannt sein; "ohne erkennbare Nummer" war der Weg,
# auf dem die Phantome in die Zahl kamen.
if grep -qE "Nummern:.*4" "$T/echt.log"; then
  pr ok "die Nummer des echten Syscalls steht in der Meldung (4 = stat)"
else
  pr no "die Nummer fehlt: $(grep -E 'Nummern' "$T/echt.log" | head -1)"
fi

# ── 3) Die gemeldete Zahl muss der Summe der AUFGEZAEHLTEN Nummern entsprechen
#
# Das ist die Eigenschaft, um die es in #2682 geht, und sie ist im Issue genau
# so formuliert: dort summierten sich die aufgezaehlten Nummern auf 37, die
# gemeldete Zahl war aber 39 -- die Differenz waren die zwei "ohne erkennbare
# Nummer". Eine Zahl, die groesser ist als die Summe ihrer benannten Posten,
# ist als Fortschrittsmass unbrauchbar.
#
# NICHT geprueft wird Gleichheit mit `objdump` ueber die GANZE Datei. Ich hatte
# das zuerst so geschrieben, und es war falsch: der Zaehler urteilt nur ueber
# den Nutzcode ab WIN_USER_OFF, objdump zaehlt auch den Helferblock davor. In
# fuenf aufeinanderfolgenden Messungen stimmten beide (1/1, bytegleiche
# Erzeugnisse), unter dem parallelen Laeufer kam einmal 1 gegen 2 heraus. Statt
# eine Zusicherung zu behalten, die der Zaehler nie gegeben hat, prueft der
# Test die zugesagte: objdump darf nicht WENIGER finden, als gemeldet wird.
gemeldet=$(sed -n 's/.*win64: \([0-9]*\) rohe Linux-Syscalls.*/\1/p' "$T/echt.log" | head -1)
summe=$(sed -n 's/.*Nummern:\(.*\)/\1/p' "$T/echt.log" | head -1 \
        | tr ' ' '\n' | sed 's/^[0-9][0-9]*x//;t;s/^[0-9][0-9]*$/1/' \
        | awk 'BEGIN{s=0} /^[0-9]+$/{s+=$1} END{print s}')
if [ -n "$gemeldet" ] && [ "$gemeldet" = "$summe" ]; then
  pr ok "die gemeldete Zahl ist die Summe der aufgezaehlten Posten ($gemeldet)"
else
  pr no "gemeldet '$gemeldet', aufgezaehlte Posten '$summe' -- genau die Differenz war #2682"
fi

# Und es darf gar keine unbenannte Kategorie mehr geben: sie war der Weg, auf
# dem die Phantome in eine ABWEISENDE Zahl kamen.
if grep -q "ohne erkennbare Nummer" "$T/echt.log"; then
  pr no "die Kategorie 'ohne erkennbare Nummer' ist noch da"
else
  pr ok "es gibt keine Kategorie 'ohne erkennbare Nummer' mehr"
fi

if [ "$HAT_OBJDUMP" = "1" ]; then
  imPe=$(im_pe "$T/echt.exe")
  if [ -n "$gemeldet" ] && [ "$imPe" -ge "$gemeldet" ]; then
    pr ok "objdump findet mindestens die gemeldeten Befehle (gemeldet $gemeldet, im PE $imPe)"
  else
    pr no "gemeldet '$gemeldet', im PE nur '$imPe' -- die Zahl nennt mehr, als im Erzeugnis steht"
  fi

  baue ohne ""
  if [ "$(im_pe "$T/ohne.exe")" = "$(im_pe "$T/konstante.exe")" ]; then
    pr ok "Konstante und Vergleichsprogramm tragen gleich viele syscall-Befehle im PE"
  else
    pr no "die Konstante hat die Zahl im PE veraendert -- dann ist die Sonde falsch"
  fi
else
  echo "HINWEIS objdump fehlt -- die PE-Zaehlung wurde uebersprungen"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: nur die vollstaendige Folge gilt als Syscall; echte werden weiter gemeldet (#2682)"
