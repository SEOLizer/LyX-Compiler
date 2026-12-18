#!/usr/bin/env bash
# tests/differenz_test.sh — Differenzlaeufer (#3463): dasselbe Programm fuer
# x86-64 (Codegen direkt aus dem AST), arm64 und riscv (ueber ir_lower), je -O0
# und -O2. Verglichen werden stdout und stderr (bytegenau) und Exit-Code gegen den SOLLWERT;
# aus dem Muster der Abweichungen folgt die Zuordnung.
#
# Aufruf: differenz_test.sh [Datei.lyx | Verzeichnis]...   (Vorgabe: tests/differenz)
# Je Programm: <name>.lyx, <name>.expected (stdout), optional <name>.stderr
# (Vorgabe leer), <name>.rc (Vorgabe 0), optional <name>.flags (Compiler-Schalter, z. B. --runtime-checks).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  echo "FAIL qemu: arm64 und riscv64 werden gebraucht (arm64='$QEMU_ARM64' riscv='$QEMU_RISCV64')"
  exit 1
fi

# zelle PROGRAMM ZIEL STUFE -> $TMP/ZIEL-STUFE.out, .rc ("bau" = uebersetzt nicht)
zelle() {
  local src="$1" ziel="$2" stufe="$3" k="$TMP/$2$3" tflag="" emu=""
  case "$ziel" in
    arm64) tflag="--target=arm64"; emu="$QEMU_ARM64" ;;
    riscv) tflag="--target=riscv"; emu="$QEMU_RISCV64" ;;
  esac
  rm -f "$k.bin"; : > "$k.out"; : > "$k.err"
  # $FLAGS unquotiert: mehrere Schalter.
  if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" $tflag "$stufe" $FLAGS "$src" -o "$k.bin") >"$k.log" 2>&1; then
    echo bau > "$k.rc"; return
  fi
  # Deckel je Lauf: Zeit, Adressraum, Ausgabemenge; qemu legt .core ins CWD.
  (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
    exec timeout 20 $emu "$k.bin" </dev/null >"$k.out" 2>"$k.err") 2>/dev/null
  echo $? > "$k.rc"
  sed -i '/^qemu: uncaught target signal/d' "$k.err"   # Meldung des Emulators, nicht des Programms
}

# zuordnung STUFE — liest BAD[ziel] und die Zellen, nennt den Verdacht.
zuordnung() {
  local s="$1" muster="${BAD[x86]}${BAD[arm64]}${BAD[riscv]}" gleich_ir=0 gleich_alle=0
  cmp -s "$TMP/arm64$s.out" "$TMP/riscv$s.out" && cmp -s "$TMP/arm64$s.rc" "$TMP/riscv$s.rc" &&
    cmp -s "$TMP/arm64$s.err" "$TMP/riscv$s.err" && gleich_ir=1
  [ $gleich_ir = 1 ] && cmp -s "$TMP/x86$s.out" "$TMP/arm64$s.out" && cmp -s "$TMP/x86$s.rc" "$TMP/arm64$s.rc" &&
    cmp -s "$TMP/x86$s.err" "$TMP/arm64$s.err" && gleich_alle=1
  case "$muster" in
    100) echo "x86-Backend (codegen_x86): arm64 und riscv liefern den Sollwert" ;;
    010) echo "arm64-Backend: x86-64 und riscv liefern den Sollwert" ;;
    001) echo "riscv-Backend: x86-64 und arm64 liefern den Sollwert" ;;
    011) if [ $gleich_ir = 1 ]; then echo "ir_lower (gemeinsamer IR-Weg): arm64 == riscv != x86-64"
         else echo "arm64- UND riscv-Backend: verschieden falsch"; fi ;;
    111) if [ $gleich_alle = 1 ]; then echo "Frontend (Parser/sema) oder falscher Sollwert: alle drei Ziele gleich"
         else echo "uneinheitlich: alle drei Ziele falsch, aber verschieden"; fi ;;
    *)   echo "uneinheitlich: x86-64 und ein IR-Ziel falsch" ;;
  esac
}

programm() {
  local src="$1" base="${1%.lyx}" name soll_rc=0 s z k
  name="${base##*/}"
  if [ ! -f "$base.expected" ]; then
    echo "FAIL $name: $base.expected fehlt"; FAIL=$((FAIL+1)); return
  fi
  [ -f "$base.rc" ] && soll_rc="$(tr -d '[:space:]' < "$base.rc")"
  local soll_err=/dev/null; [ -f "$base.stderr" ] && soll_err="$base.stderr"
  FLAGS=""; [ -f "$base.flags" ] && FLAGS="$(cat "$base.flags")"
  local -A BAD
  local rot=0 o0_bad="" o2_bad=""
  for s in -O0 -O2; do
    for z in x86 arm64 riscv; do
      zelle "$src" $z $s
      k="$TMP/$z$s"; BAD[$z]=0
      if [ "$(cat "$k.rc")" != "$soll_rc" ] || ! cmp -s "$k.out" "$base.expected" ||
         ! cmp -s "$k.err" "$soll_err"; then BAD[$z]=1; fi
    done
    local muster="${BAD[x86]}${BAD[arm64]}${BAD[riscv]}"
    [ $s = -O0 ] && o0_bad=$muster || o2_bad=$muster
    [ "$muster" = 000 ] && continue
    rot=1
    echo "FAIL $name $s"
    for z in x86 arm64 riscv; do
      [ ${BAD[$z]} = 1 ] || continue
      k="$TMP/$z$s"
      case "$(cat "$k.rc")" in
        bau) echo "    $z: uebersetzt nicht: $(grep -im1 'error\|kann\|Opcode\|lyxc_guard' "$k.log")" ;;
        124) echo "    $z: Zeitueberschreitung (rc 124)" ;;
        *)   echo "    $z: rc=$(cat "$k.rc") (Soll $soll_rc), stdout $(cmp -s "$k.out" "$base.expected" && echo gleich ||
               echo "weicht ab: $(diff -a "$base.expected" "$k.out" | grep -m2 '^[<>]' | cut -c1-80 | tr '\n' ' ')"), stderr $(
               cmp -s "$k.err" "$soll_err" && echo gleich || echo "weicht ab: $(head -c 80 "$k.err" | tr '\n' ' ')")" ;;
      esac
    done
    echo "  Zuordnung: $(zuordnung $s)"
  done
  if [ $rot = 0 ]; then echo "PASS $name"; PASS=$((PASS+1)); return; fi
  [ "$o0_bad" = 000 ] && echo "  Zuordnung: unter -O0 richtig, nur unter -O2 falsch -> zuerst die Optimierpaesse pruefen"
  FAIL=$((FAIL+1))
}

selbst=$#
[ $# -gt 0 ] || set -- "$ROOT/tests/differenz"
for arg in "$@"; do
  arg="$(realpath -m "$arg")"   # uebersetzt wird aus $ROOT
  if [ -d "$arg" ]; then
    for f in "$arg"/*.lyx; do [ -f "$f" ] && programm "$f"; done
  elif [ -f "$arg" ]; then programm "$arg"
  else echo "FAIL $arg: gibt es nicht"; FAIL=$((FAIL+1)); fi
done
# Ein leeres Korpus waere gruen, ohne etwas gemessen zu haben.
[ $((PASS+FAIL)) -gt 0 ] || { echo "FAIL kein Programm gefunden"; FAIL=1; }

# Gegenprobe im Vorgabelauf: ein falscher Sollwert MUSS rot werden.
if [ "$selbst" = 0 ]; then
  printf 'fn main(): int64 { PrintLn("a"c); return 0; }\n' > "$TMP/probe.lyx"
  printf 'b\n' > "$TMP/probe.expected"
  if out="$(bash "$0" "$TMP/probe.lyx")" || ! grep -q "falscher Sollwert" <<<"$out"; then
    echo "FAIL Gegenprobe: falscher Sollwert nicht gemeldet"; FAIL=$((FAIL+1))
  else echo "PASS Gegenprobe"; PASS=$((PASS+1)); fi
  # stderr zaehlt: richtiges stdout, aber eine fehlende Meldung MUSS rot werden.
  printf 'a\n' > "$TMP/probe.expected"; printf 'x\n' > "$TMP/probe.stderr"
  if out="$(bash "$0" "$TMP/probe.lyx")" || ! grep -q "stderr weicht ab" <<<"$out"; then
    echo "FAIL Gegenprobe stderr: Abweichung nicht gemeldet"; FAIL=$((FAIL+1))
  else echo "PASS Gegenprobe stderr"; PASS=$((PASS+1)); fi
  rm -f "$TMP/probe.stderr"
  # .flags muss beim Compiler ankommen: ein unbekannter Schalter darf nicht bauen.
  echo --gibt-es-nicht > "$TMP/probe.flags"; printf 'a\n' > "$TMP/probe.expected"
  if out="$(bash "$0" "$TMP/probe.lyx")" || ! grep -q "uebersetzt nicht" <<<"$out"; then
    echo "FAIL Gegenprobe .flags: Schalter kommt nicht an"; FAIL=$((FAIL+1))
  else echo "PASS Gegenprobe .flags"; PASS=$((PASS+1)); fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
