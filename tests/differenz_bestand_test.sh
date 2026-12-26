#!/usr/bin/env bash
# tests/differenz_bestand_test.sh — Differenzlauf ueber den Bestand (#3464):
# jede Datei aus examples/ und tests/lyx/ fuer x86-64, arm64 und riscv, je -O0
# und -O2. Verglichen werden stdout, stderr (bytegenau) und Exit-Code der sechs
# Zellen untereinander; Sollwert ist das haeufigste Ergebnis. Dieselbe Zellen-Bauart
# wie tests/differenz_test.sh (Korpus mit festem Sollwert).
#
# Liste tests/differenz_bestand.txt: "<Pfad>" wird verglichen,
# "<Pfad><Tab>lang: Grund" nur im langen Lauf (DIFF_LANG=1),
# "<Pfad><Tab>Grund" ist ausgeschlossen. Jede .lyx braucht einen Eintrag.
# Bekannte Abweichungen: tests/known-red.txt, Zeilen "differenz:<Pfad>".
#
# Aufruf: differenz_bestand_test.sh [Datei.lyx]...   (Vorgabe: ganze Liste)
# DIFF_FLAGS (Schalter) und DIFF_EINGABE (stdin): fuer tools/verkleinern.sh.
# DIFF_ORAKEL (Pfad zu lyxref, #3468): der Referenzinterpreter setzt den
# Sollwert; jede Zelle, die davon abweicht, wird genannt. Ohne Urteil des
# Interpreters (nicht unterstuetzt, Zeitueberschreitung) gilt die Mehrheit, und
# die Datei zaehlt unter "Orakel ohne Urteil" -- nie als bestaetigt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
LISTE="${DIFF_LISTE:-$ROOT/tests/differenz_bestand.txt}"
BEKANNT="${DIFF_BEKANNT:-$ROOT/tests/known-red.txt}"
BAEUME="${DIFF_BAEUME:-examples tests/lyx}"

# eins DATEI — vergleicht die sechs Zellen; Ausgabe: "gleich" oder "weicht ab: …".
eins() {
  local src="$1" t z s k tflag emu
  t="$(mktemp -d)"
  local -a namen=() erg=()
  for z in x86 arm64 riscv; do
    tflag=""; emu=""
    case $z in
      arm64) tflag=--target=arm64; emu="$QEMU_ARM64" ;;
      riscv) tflag=--target=riscv; emu="$QEMU_RISCV64" ;;
    esac
    for s in -O0 -O2; do
      k="$t/$z$s"; : > "$k.out"; : > "$k.err"
      if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" -I "$(cd "$ROOT" && realpath "$(dirname "$src")")" $tflag $s ${DIFF_FLAGS:-} "$src" -o "$k.bin") >"$k.log" 2>&1; then
        # Leeres Arbeitsverzeichnis je Zelle: Dateien, die ein Programm anlegt,
        # sieht die naechste Zelle nicht. setsid: ein Signal trifft nur sie.
        mkdir "$k.d"
        (cd "$k.d" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
          exec env -i HOME="$k.d" PATH=/usr/bin:/bin setsid -w timeout -s KILL "${DIFF_FRIST:-$([ "${DIFF_LANG:-0}" = 1 ] && echo 120 || echo 30)}" \
            $emu "$k.bin" <"${DIFF_EINGABE:-/dev/null}" >"$k.out" 2>"$k.err") 2>/dev/null
        local rc=$?
        erg+=("$rc $(cksum < <(head -c 1000000 "$k.out") | tr ' ' -) $(grep -av '^qemu: uncaught target signal' "$k.err" | head -c 1000000 | cksum | tr ' ' -)")
      else
        erg+=(bau)
      fi
      namen+=("$z$s")
    done
  done
  # Haeufigstes Ergebnis = Sollwert; "bau" zaehlt nie als Sollwert.
  local soll="" best=0 i j n
  for i in "${!erg[@]}"; do
    [ "${erg[i]}" = bau ] && continue
    n=0; for j in "${erg[@]}"; do [ "$j" = "${erg[i]}" ] && n=$((n+1)); done
    [ $n -gt $best ] && { best=$n; soll="${erg[i]}"; }
  done
  local orakel=""
  if [ -n "${DIFF_ORAKEL:-}" ]; then
    local oq orc="" abs
    abs="$(cd "$ROOT" && realpath "$src")"
    [[ " ${DIFF_FLAGS:-} " == *" --runtime-checks "* ]] && orc=--runtime-checks
    mkdir "$t/o.d"
    (cd "$t/o.d" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
      exec env -i HOME="$t/o.d" PATH=/usr/bin:/bin setsid -w timeout -s KILL "${DIFF_FRIST:-$([ "${DIFF_LANG:-0}" = 1 ] && echo 120 || echo 30)}" \
        "$DIFF_ORAKEL" $orc "$abs" <"${DIFF_EINGABE:-/dev/null}" >"$t/o.out" 2>"$t/o.err") 2>/dev/null
    oq=$?
    # 124: uutils-timeout meldet so auch den KILL (GNU: 137) -- Frist, kein Urteil.
    if [ $oq = 137 ] || [ $oq = 124 ] || { { [ $oq = 120 ] || [ $oq = 2 ]; } && grep -q '^lyxref: ' "$t/o.err"; }; then
      orakel=ohne
    else
      orakel=ja   # stderr ueber dasselbe grep wie die Zellen (es ergaenzt das letzte \n)
      soll="$oq $(cksum < <(head -c 1000000 "$t/o.out") | tr ' ' -) $(grep -av '^qemu: uncaught target signal' "$t/o.err" | head -c 1000000 | cksum | tr ' ' -)"
      best=0
      for j in "${erg[@]}"; do [ "$j" = "$soll" ] && best=$((best+1)); done
    fi
  fi
  local ab=""
  for i in "${!erg[@]}"; do
    [ "${erg[i]}" = "$soll" ] && continue
    if [ "${erg[i]}" = bau ]; then
      ab+=" ${namen[i]}=uebersetzt-nicht[$(grep -ahm1 -i 'error\|kann\|Opcode\|lyxc_guard' "$t/${namen[i]}.log" | cut -c1-90)]"
    else
      ab+=" ${namen[i]}=rc${erg[i]%% *}"
      local r o e sr so se
      read -r r o e <<<"${erg[i]}"; read -r sr so se <<<"$soll"
      [ "$o" = "$so" ] || ab+="+stdout"
      [ "$e" = "$se" ] || ab+="+stderr"
    fi
  done
  rm -rf "$t"
  local u
  if [ "$orakel" = ja ] && [ -n "$ab" ]; then u="weicht vom Interpreter ab (rc${soll%% *}, $best von 6 stimmen):$ab"
  elif [ -z "$soll" ]; then u="weicht ab: uebersetzt auf keinem Ziel:$ab"
  # arm64 und riscv stellen 4 der 6 Zellen: stimmt nur x86 nicht ein, kann
  # ebenso gut ir_lower falsch liegen und x86 richtig.
  elif [ -n "$ab" ] && [ "${erg[2]}${erg[3]}${erg[4]}${erg[5]}" = "$soll$soll$soll$soll" ]; then
    u="weicht ab (x86 oder gemeinsamer IR-Weg):$ab"
  elif [ -n "$ab" ]; then u="weicht ab (Sollwert rc${soll%% *}, $best von 6):$ab"
  else u="gleich"; fi
  if [ -n "$orakel" ]; then printf '%s\torakel-%s\n' "$u" "$orakel"; else echo "$u"; fi
}

if [ "${1:-}" = --eins ]; then echo "$2"$'\t'"$(eins "$2")"; exit 0; fi

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1
fi

export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ -z "${DIFF_ORAKEL+x}" ]; then
  . "$ROOT/tests/lib/lyxref.sh"
  lyxref_seed "$TMP/lyxref" || exit 1
  export DIFF_ORAKEL="$TMP/lyxref"
fi
ORA_JA=0; ORA_OHNE=0
FAIL=0; GLEICH=0; BEK=0; AUS=0; LANG_N=0
rot() { echo "FAIL $*"; FAIL=$((FAIL+1)); }

declare -A EINTRAG=() ROT=() ZURUECK=()
: > "$TMP/soll"
while IFS=$'\t' read -r pfad grund; do
  case "$pfad" in ''|\#*) continue ;; esac
  EINTRAG[$pfad]=1
  [ -f "$ROOT/$pfad" ] || { rot "$pfad: steht in der Liste, gibt es nicht"; continue; }
  case "$grund" in
    '') echo "$pfad" >> "$TMP/soll" ;;
    lang:*) if [ "${DIFF_LANG:-0}" = 1 ]; then echo "$pfad" >> "$TMP/soll"; else LANG_N=$((LANG_N+1)); ZURUECK[$pfad]=1; fi ;;
    *) AUS=$((AUS+1)) ;;
  esac
done < "$LISTE"
[ -f "$BEKANNT" ] && while read -r z _; do
  case "$z" in differenz:*) ROT[${z#differenz:}]=1 ;; esac
done < "$BEKANNT"

if [ $# -gt 0 ]; then
  printf '%s\n' "$@" > "$TMP/soll"
else
  while IFS= read -r f; do
    f="${f#"$ROOT"/}"
    [ -n "${EINTRAG[$f]:-}" ] || rot "$f: kein Eintrag in ${LISTE#"$ROOT"/} (vergleichen oder mit Grund ausschliessen)"
  done < <(for b in $BAEUME; do find "$ROOT/$b" -name '*.lyx'; done | sort)
  for f in "${!ROT[@]}"; do
    [ -n "${ZURUECK[$f]:-}" ] || grep -qxF "$f" "$TMP/soll" || rot "$f: in known-red.txt, wird aber nicht verglichen"
  done
fi

# Lange Dateien teilen sich feste /tmp-Pfade und Zeit: DIFF_JOBS=1 im langen Lauf.
xargs -r -d '\n' -n1 -P"${DIFF_JOBS:-$([ "${DIFF_LANG:-0}" = 1 ] && echo 1 || echo 4)}" bash "$0" --eins < "$TMP/soll" | sort > "$TMP/erg"
while IFS=$'\t' read -r f urteil orakel; do
  case "$orakel" in orakel-ja) ORA_JA=$((ORA_JA+1)) ;; orakel-ohne) ORA_OHNE=$((ORA_OHNE+1)) ;; esac
  if [ "$urteil" = gleich ]; then
    if [ -n "${ROT[$f]:-}" ]; then rot "$f: wieder gleich — Eintrag aus known-red.txt streichen"
    else GLEICH=$((GLEICH+1)); fi
  elif [ -n "${ROT[$f]:-}" ]; then echo "ROT  $f $urteil (bekannt)"; BEK=$((BEK+1))
  else rot "$f $urteil"; fi
done < "$TMP/erg"
# Eine Zelle ohne Urteil (Worker gestorben) darf nicht als gruen zaehlen.
[ "$(wc -l < "$TMP/erg")" = "$(wc -l < "$TMP/soll")" ] || rot "nicht jede Datei hat ein Urteil"
[ -s "$TMP/soll" ] || rot "nichts verglichen"

echo "--- Orakel (Referenzinterpreter): $ORA_JA mit Urteil, $ORA_OHNE ohne Urteil (nicht unterstuetzt)"
echo "--- verglichen: $((GLEICH+BEK)) (davon bekannt abweichend: $BEK), ausgeschlossen: $AUS, nur im langen Lauf: $LANG_N, FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
