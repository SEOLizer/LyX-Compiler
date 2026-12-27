#!/usr/bin/env bash
# tests/fdc_matrix_test.sh — #3767: FDC-Bestandsmatrix. Faehrt jede Zeile von
# tests/fdc/matrix.tsv und bricht bei jeder Abweichung ab, ebenso bei einer
# Sonde ohne Zeile.
#
# Spalte optionen (";"-getrennt):  units=a,b   Quell-Units daneben legen
#                                  lyu=a       Unit als .lyu (mit Objektcode), ohne Quelle
#                                  flags=X     Compilerschalter
#                                  patch=HEX:n[:NEU]  n-tes Vorkommen im Erzeugnis
#                                              aendern (ohne NEU: erstes Byte + 1)
# Spalte erwartet:  lauf:rc:text    uebersetzt, Programm endet mit rc, Ausgabe enthaelt text
#                   fehler:text     Uebersetzung scheitert mit text
#                   meldung:text    uebersetzt, Compilerausgabe enthaelt text
#                   beleg:rc:hex    Programm endet mit rc, Datei "beleg" beginnt mit hex
#                   gleich:sonde / ungleich:sonde   Erzeugnis mit der Vergleichssonde
#
# FDC_BERICHT=<datei> schreibt je Sonde Commit, Ziel, Werkzeugversion, Befehl,
# Rueckgabecode, Ausgabe und erwartete Eigenschaft (Stand: tests/fdc/stand.tsv).
set -u
export LC_ALL=C
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
MATRIX="${FDC_MATRIX:-$ROOT/tests/fdc/matrix.tsv}"
FDC="$ROOT/tests/fdc"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0; OFFEN=0

if [ -n "${FDC_BERICHT:-}" ]; then
  VER="$("$LYXC" --version 2>/dev/null | head -1)"
  {
    echo "# commit $(git -C "$ROOT" rev-parse HEAD 2>/dev/null) | $VER | lyxc $(sha256sum "$LYXC" | cut -c1-16) | seed $(sha256sum "$ROOT/src/lyxc_bootstrap" | cut -c1-16) | $(uname -sm)"
    printf 'id\tziel\tbefehl\trc_bau\trc_lauf\tausgabe\terwartet\tergebnis\n'
  } > "$FDC_BERICHT"
fi

emulator() { # ziel
  case "$1" in
    arm64) echo "$QEMU_ARM64" ;;
    riscv) echo "$QEMU_RISCV64" ;;
    *) echo "" ;;
  esac
}

# baue <sonde> <ziel> <optionen> <dir>: setzt BRC, BAUS, BEFEHL
baue() {
  local sonde="$1" ziel="$2" opt="$3" d="$4" o u flags="" inc=""
  mkdir -p "$d/u"; cp "$FDC/$sonde" "$d/p.lyx"
  local IFS=';'
  for o in $opt; do
    case "$o" in
      units=*) for u in $(echo "${o#units=}" | tr ',' ';'); do cp "$(find "$FDC" -name "$u.lyx")" "$d/"; done ;;
      lyu=*) u="${o#lyu=}"; cp "$(find "$FDC" -name "$u.lyx")" "$d/"
             (cd "$d" && "$LYXC" "$u.lyx" --with-objcode --compile-unit -o "u/$u.lyu" >/dev/null 2>&1); rm -f "$d/$u.lyx"; inc="-I u" ;;
      flags=*) flags="${o#flags=}" ;;
    esac
  done
  unset IFS
  BEFEHL="lyxc p.lyx --target=$ziel $flags $inc -o p"
  # shellcheck disable=SC2086
  BAUS="$(cd "$d" && timeout 300 "$LYXC" p.lyx --std-path="$ROOT" --target="$ziel" $flags $inc -o p 2>&1)"; BRC=$?
}

# patch <datei> <HEX:n[:NEU]>
patche() {
  local datei="$1" hex n neu pos
  IFS=: read -r hex n neu <<< "$2"
  if [ -z "$neu" ]; then neu="$(printf '%02x' $(( (16#${hex:0:2} + 1) & 255 )))${hex:2}"; fi
  pos="$(od -An -v -tx1 "$datei" | tr -d ' \n' | awk -v h="$hex" -v n="$n" '{ s = $0; base = 0
          while ((i = index(s, h)) > 0) { at = base + i - 1; if (at % 2 == 0 && ++c == n) { print at / 2; exit }
            base += i; s = substr(s, i + 1) } }')"
  [ -n "$pos" ] || return 1
  printf '%b' "$(echo "$neu" | sed 's/../\\x&/g')" | dd of="$datei" bs=1 seek="$pos" conv=notrunc status=none
}

nr=0
declare -A GENANNT
while IFS=$'\t' read -r id attr fall ziel sonde opt erw stand notiz <&3; do
  case "$id" in ''|\#*) continue ;; esac
  nr=$((nr+1)); d="$TMP/$nr"; ergebnis=""; rrc="-"; aus=""
  GENANNT["$sonde"]=1
  for u in $(echo "$opt" | tr ';' '\n' | sed -n 's/^\(units\|lyu\)=//p' | tr ',' ' '); do
    GENANNT["$(cd "$FDC" && find . -name "$u.lyx" | sed 's|^\./||')"]=1
  done
  case "$erw" in gleich:*|ungleich:*) GENANNT["${erw#*:}"]=1 ;; esac
  if [ ! -f "$FDC/$sonde" ]; then echo "FAIL $id: Sonde $sonde fehlt"; FAIL=$((FAIL+1)); continue; fi
  emu="$(emulator "$ziel")"
  # Uebersetzen geht ohne Emulator; nur Ausfuehren (lauf, beleg) braucht ihn.
  case "$erw" in lauf:*|beleg:*) if [ "$ziel" != linux ] && [ -z "$emu" ]; then echo "OFFEN $id: kein qemu fuer $ziel"; OFFEN=$((OFFEN+1)); continue; fi ;; esac
  baue "$sonde" "$ziel" "$opt" "$d"
  art="${erw%%:*}"; rest="${erw#*:}"
  case "$art" in
    fehler)
      aus="$BAUS"
      { [ "$BRC" -ne 0 ] && [ "$BRC" -lt 124 ] && [ ! -e "$d/p" ] && grep -qF -- "$rest" <<< "$BAUS"; } || ergebnis="rc=$BRC, erwartet Meldung '$rest'" ;;
    meldung)
      aus="$BAUS"
      { [ "$BRC" -eq 0 ] && grep -qF -- "$rest" <<< "$BAUS"; } || ergebnis="rc=$BRC, erwartet Meldung '$rest'" ;;
    gleich|ungleich)
      baue "$rest" "$ziel" "-" "$d/v"
      if [ ! -x "$d/p" ] || [ ! -x "$d/v/p" ]; then ergebnis="eine der beiden Fassungen uebersetzt nicht"
      elif cmp -s "$d/p" "$d/v/p"; then aus=gleich; [ "$art" = gleich ] || ergebnis="Erzeugnisse gleich"
      else aus=ungleich; [ "$art" = ungleich ] || ergebnis="Erzeugnisse verschieden"; fi
      BEFEHL="$BEFEHL; cmp mit $rest" ;;
    lauf|beleg)
      want="${rest%%:*}"; text="${rest#*:}"; text="$(printf '%b' "$text")"
      if [ "$BRC" -ne 0 ] || [ ! -x "$d/p" ]; then ergebnis="uebersetzt nicht: $(grep -iE 'error' <<< "$BAUS" | head -1)"; aus="$BAUS"
      else
        for o in $(echo "$opt" | tr ';' ' '); do
          case "$o" in patch=*) patche "$d/p" "${o#patch=}" || ergebnis="Patchmuster ${o#patch=} nicht gefunden"; BEFEHL="$BEFEHL; $o" ;; esac
        done
        aus="$(cd "$d" && timeout 30 $emu ./p 2>&1)"; rrc=$?
        if [ "$art" = beleg ]; then aus="$aus beleg=$(od -An -v -tx1 -N8 "$d/beleg" 2>/dev/null | tr -d ' \n')"; fi
        if [ -z "$ergebnis" ]; then
          { [ "$rrc" -eq "$want" ] && [[ "$aus" == *"$text"* ]]; } || ergebnis="rc=$rrc '$aus', erwartet rc=$want '$text'"
        fi
      fi ;;
    *) ergebnis="unbekannte Erwartung '$erw'" ;;
  esac
  if [ -z "$ergebnis" ]; then PASS=$((PASS+1)); echo "PASS $id [$stand] $attr $fall $ziel"
  else FAIL=$((FAIL+1)); echo "FAIL $id [$stand] $attr $fall $ziel: $ergebnis"; fi
  if [ -n "${FDC_BERICHT:-}" ]; then
    kurz="$(grep -vE '^[[:space:]]|^===|^$|^Programm|^Capability|^Implizite|^---' <<< "$aus" | head -4 | tr '\n\t' '| ' | sed "s|$TMP/[0-9]*/||g" | cut -c1-200)"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$ziel" "$BEFEHL" "$BRC" "$rrc" "$kurz" "$erw [$stand]" "${ergebnis:+FAIL}${ergebnis:-PASS}" >> "$FDC_BERICHT"
  fi
  rm -rf "$d"
done 3< "$MATRIX"

# Jede Sonde hat eine Zeile.
if [ -z "${FDC_MATRIX:-}" ]; then
  while read -r q; do
    [ -n "${GENANNT[$q]:-}" ] || { echo "FAIL Sonde ohne Zeile in der Matrix: $q"; FAIL=$((FAIL+1)); }
  # pilot/ und stoerung/ gehoeren tests/fdc_pilot_3775 bzw. fdc_stoerung_3780.
  done < <(cd "$FDC" && find . -name '*.lyx' -not -path './pilot/*' -not -path './stoerung/*' | sed 's|^\./||' | sort)
  # Gegenprobe: eine verfaelschte Erwartung muss das Ziel rot machen.
  printf 'X1\tstack_limit\tfehlerhaft\tlinux\tressourcen/sl_rahmen_zu_klein.lyx\t-\tlauf:0:\tx\t-\nX2\twcet\tgut\tlinux\tzeit/wc_schleife_gut.lyx\t-\tfehler:gibt es nicht\tx\t-\n' > "$TMP/falsch.tsv"
  if FDC_MATRIX="$TMP/falsch.tsv" FDC_BERICHT= bash "$0" > "$TMP/falsch.log" 2>&1 || [ "$(grep -c '^FAIL X' "$TMP/falsch.log")" -ne 2 ]; then
    echo "FAIL Gegenprobe blind: $(cat "$TMP/falsch.log")"; FAIL=$((FAIL+1))
  else echo "PASS Gegenprobe: verfaelschte Matrix wird gemeldet"; PASS=$((PASS+1)); fi
fi

echo "== $PASS PASS, $FAIL FAIL, $OFFEN OFFEN"
[ "$FAIL" -eq 0 ]
