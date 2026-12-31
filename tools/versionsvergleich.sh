#!/usr/bin/env bash
# tools/versionsvergleich.sh — Versionsvergleich (#3500): jedes Programm mit dem
# Vorstand (src/lyxc_bootstrap samt std/ und src/ eines Commits) und mit dem
# neuen Compiler uebersetzen, ausfuehren, stdout (bytegenau) und rc vergleichen.
#
#   versionsvergleich.sh                 Korpus aus #3463 (tests/differenz)
#   VV_LANG=1 versionsvergleich.sh       dazu der Bestand (tests/differenz_bestand.txt)
#   versionsvergleich.sh DATEI.lyx...    nur diese
#
#   VORSTAND=<commit>  Vorgabe: Verzweigungspunkt zu origin/develop, sonst HEAD
#   LYXC=<pfad>        neuer Compiler (Vorgabe ./lyxc)
#   VV_ZIELE="x86 arm64 riscv"  VV_STUFEN="-O0 -O2"  VV_JOBS=2
#
# Gewollte Aenderungen: tests/versionsvergleich_gewollt.txt, je Zeile
# "<Pfad><Tab>#Issue Grund".
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
: "${VV_ZIELE:=x86 arm64 riscv}" "${VV_STUFEN:=-O0 -O2}"

# zelle COMPILER BAUM DATEI ZIEL STUFE -> "rc pruefsumme" oder "bau"
zelle() {
  local lyxc="$1" baum="$2" src="$3" tflag="" emu="" t
  case "$4" in
    arm64) tflag=--target=arm64; emu="$QEMU_ARM64" ;;
    riscv) tflag=--target=riscv; emu="$QEMU_RISCV64" ;;
  esac
  t="$(mktemp -d "$VV_TMP/z.XXXXXX")"
  if (cd "$baum" && ulimit -v 8000000 &&
      "$lyxc" --std-path="$baum" -I "$(dirname "$src")" $tflag $5 "$src" -o "$t/bin") >"$t/log" 2>&1; then
    mkdir "$t/d"; : > "$t/out"
    (cd "$t/d" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
      exec env -i HOME="$t/d" PATH=/usr/bin:/bin setsid -w timeout -s KILL 30 $emu "$t/bin" </dev/null >"$t/out" 2>/dev/null) 2>/dev/null
    echo "$? $(head -c 1000000 "$t/out" | cksum)"
  else echo bau; fi
  rm -rf "$t"
}

if [ "${1:-}" = --eins ]; then
  rel="$2"; src="$rel"; [ "${rel#/}" = "$rel" ] && src="$ROOT/$rel"
  ab=""; n_verglichen=0
  for z in $VV_ZIELE; do
    for s in $VV_STUFEN; do
      a="$(zelle "$VV_TMP/vorstand/src/lyxc_bootstrap" "$VV_TMP/vorstand" "$src" $z $s)"
      # Was der Vorstand nicht uebersetzt, ist neu und kein Rueckschritt.
      [ "$a" = bau ] && continue
      n_verglichen=$((n_verglichen+1))
      n="$(zelle "$LYXC" "$ROOT" "$src" $z $s)"
      [ "$a" = "$n" ] && continue
      if [ "$n" = bau ]; then ab+=" $z$s=uebersetzt-nicht-mehr"
      else ab+=" $z$s=rc${a%% *}->rc${n%% *}"; [ "${a#* }" = "${n#* }" ] || ab+="+stdout"; fi
    done
  done
  [ $n_verglichen -gt 0 ] || ab=neu
  printf '%s\t%s\n' "$rel" "${ab:-gleich}"
  exit 0
fi

case " $VV_ZIELE " in *" arm64 "*|*" riscv "*)
  [ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; } ;;
esac
[ -x "$LYXC" ] || { echo "FAIL $LYXC fehlt"; exit 1; }
C="${VORSTAND:-$(git -C "$ROOT" merge-base HEAD origin/develop 2>/dev/null || echo HEAD)}"
VV_TMP="$(mktemp -d)"; trap 'rm -rf "$VV_TMP"' EXIT
mkdir "$VV_TMP/vorstand"
git -C "$ROOT" archive "$C" std src | tar -x -C "$VV_TMP/vorstand" ||
  { echo "FAIL Vorstand $C: git archive"; exit 1; }
# #3618: neuere Staende tragen nur die .sha256. Passt der eigene Seed, ohne Netz.
if [ ! -e "$VV_TMP/vorstand/src/lyxc_bootstrap" ]; then
  (cd "$VV_TMP/vorstand" && cp -p "$ROOT/src/lyxc_bootstrap" src/ 2>/dev/null &&
     sha256sum -c src/lyxc_bootstrap.sha256 >/dev/null 2>&1) ||
    { rm -f "$VV_TMP/vorstand/src/lyxc_bootstrap"; bash "$ROOT/tools/seed_holen.sh" "$VV_TMP/vorstand"; }
fi
if [ ! -x "$VV_TMP/vorstand/src/lyxc_bootstrap" ]; then
  echo "FAIL Vorstand $C: kein src/lyxc_bootstrap"; exit 1
fi
echo "Vorstand: $(git -C "$ROOT" rev-parse --short "$C") ($("$VV_TMP/vorstand/src/lyxc_bootstrap" --version | head -1))"
export VV_TMP VV_ZIELE VV_STUFEN LYXC

GEWOLLT="${VV_GEWOLLT:-$ROOT/tests/versionsvergleich_gewollt.txt}"
declare -A OK=()
FAIL=0; GLEICH=0; BEK=0; NEU=0
if [ -f "$GEWOLLT" ]; then
  while IFS=$'\t' read -r p grund; do
    case "$p" in ''|\#*) continue ;; esac
    [[ $grund == \#[0-9]* ]] || { echo "FAIL $p: Eintrag ohne Issue-Nummer"; FAIL=$((FAIL+1)); continue; }
    OK[$p]="$grund"
  done < "$GEWOLLT"
fi

if [ $# -gt 0 ]; then
  for f in "$@"; do realpath -m "$f"; done | sed "s|^$ROOT/||" > "$VV_TMP/soll"
else
  { for f in "$ROOT"/tests/differenz/*.lyx; do
      # Programme mit eigenen Schaltern pruefen den Abbruch selbst (#3463).
      [ -f "${f%.lyx}.flags" ] || echo "${f#"$ROOT"/}"
    done
    [ "${VV_LANG:-0}" = 1 ] && awk -F'\t' '!/^#/ && NF==1' "$ROOT/tests/differenz_bestand.txt"
  } > "$VV_TMP/soll"
fi

xargs -r -d '\n' -n1 -P"${VV_JOBS:-2}" bash "$0" --eins < "$VV_TMP/soll" | sort > "$VV_TMP/erg"
while IFS=$'\t' read -r p urteil; do
  if [ "$urteil" = neu ]; then
    echo "NEU $p: der Vorstand uebersetzt es auf keinem Ziel, nichts verglichen"; NEU=$((NEU+1))
  elif [ "$urteil" = gleich ]; then
    GLEICH=$((GLEICH+1))
    [ -z "${OK[$p]:-}" ] || echo "HINWEIS $p: gleich — Eintrag in ${GEWOLLT##*/} ist veraltet"
  elif [ -n "${OK[$p]:-}" ]; then echo "GEWOLLT $p$urteil (${OK[$p]})"; BEK=$((BEK+1))
  else echo "ABWEICHUNG $p$urteil"; FAIL=$((FAIL+1)); fi
done < "$VV_TMP/erg"
[ -s "$VV_TMP/soll" ] && [ "$(wc -l < "$VV_TMP/erg")" = "$(wc -l < "$VV_TMP/soll")" ] ||
  { echo "FAIL nicht jede Datei hat ein Urteil"; FAIL=$((FAIL+1)); }
[ $((GLEICH+BEK+FAIL)) -gt 0 ] || { echo "FAIL nichts verglichen"; FAIL=1; }
echo "--- gleich: $GLEICH, gewollt: $BEK, nur neu uebersetzbar: $NEU, Abweichungen: $FAIL"
[ "$FAIL" -eq 0 ]
