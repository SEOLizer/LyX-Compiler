#!/usr/bin/env bash
# lintprobe.sh — Sonden gegen den Lyx-Linter fahren (Clang--verify-Prinzip).
#
# Erwartung steht IN der Sonde, auf der Zeile der Diagnose:
#     var u: int64 := 1;   // EXPECT W001
# Mehrere Codes: `// EXPECT W001 W008`. Eine Sonde OHNE EXPECT ist eine
# Negativprobe: jede Diagnose ist ein FAIL (False Positive).
# Optionen je Sonde in der ersten Zeile:  // FLAGS: --warn-all
# (Standard: --lint-only; Stilregeln W003/4/5/9/17/18 brauchen --warn-all.)
#
# Aufruf: lintprobe.sh [-o ergebnis.tsv] sonde.lyx...
# Zeile 1-3 `// KNOWN: #Issue ZEILE:Wnnn ... [text]` = bekannter Befund: NUR die
# genannten Abweichungen (fehlend oder unerwartet) zaehlen nicht rot (KNOWN_RED).
# Jede weitere ist FAIL; weicht ein genanntes Paar nicht mehr ab -> STALE_KNOWN.
# Status: PASS FAIL KNOWN_RED STALE_KNOWN UNSUPPORTED(Datei fehlt, Compilerfehler
# oder rc != 0: kein gueltiger Linterlauf) TIMEOUT CRASH
# Exit 2: keine Sonde angegeben oder LYXC ist kein lyxc.
# Umgebung: LYXC (Default <repo>/lyxc), PROBE_TIMEOUT (s, 20), PROBE_VMEM (KiB, 4 GiB)
# Jeder Lauf: ulimit -v + timeout (CLAUDE.md: neuer Code unter Deckel).
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
TMO="${PROBE_TIMEOUT:-20}"; VMEM="${PROBE_VMEM:-4194304}"
OUT=""; [ "${1:-}" = "-o" ] && { OUT="$2"; shift 2; }
[ -x "$LYXC" ] || { echo "kein Compiler: $LYXC (make bootstrap)" >&2; exit 2; }
[ $# -gt 0 ] || { echo "keine Sonde angegeben" >&2; exit 2; }
VER="$("$LYXC" --version 2>&1 | head -1)";
case "$VER" in "lyxc "*) ;; *) echo "kein lyxc: $LYXC (--version: '$VER')" >&2; exit 2;; esac
 REV="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
[ -n "$OUT" ] && printf 'probe\tstatus\trc\tms\tcompiler\trev\tdetail\n' > "$OUT"
n=0; bad=0
for f in "$@"; do
  n=$((n+1))
  if [ ! -f "$f" ]; then
    bad=$((bad+1)); printf '%-8s %s %s\n' UNSUPPORTED "$f" "Datei fehlt"
    [ -n "$OUT" ] && printf '%s\tUNSUPPORTED\t-\t0\t%s\t%s\tDatei fehlt\n' "$f" "$VER" "$REV" >> "$OUT"
    continue
  fi
  flags="$(sed -n '1,3s|^// FLAGS:[[:space:]]*||p' "$f" | head -1)"; : "${flags:=}"
  # erwartet: "zeile code" je Code, sortiert
  awk '/\/\/ EXPECT /{ sub(/.*\/\/ EXPECT /,""); for(i=1;i<=NF;i++) print NR, $i }' "$f" | sort > "$TMP/exp"
  t0=$(date +%s%N)
  ( ulimit -v "$VMEM"; ulimit -c 0
    cd "$(dirname "$f")" && timeout "$TMO" "$LYXC" --std-path="$ROOT" --lint-only $flags "$(basename "$f")" >"$TMP/so" 2>"$TMP/se" )
  rc=$?; ms=$(( ($(date +%s%N)-t0)/1000000 ))
  # Diagnose-Zeilen: datei:ZEILE: Wnnn text
  grep -E '^[^:]+:[0-9]+: W[0-9]{3} ' "$TMP/se" | sed -E 's/^[^:]+:([0-9]+): (W[0-9]{3}).*/\1 \2/' | sort > "$TMP/act"
  if   [ $rc -eq 124 ]; then st=TIMEOUT; det="Zeitlimit ${TMO}s"
  elif [ $rc -ge 128 ]; then st=CRASH;   det="rc=$rc $(head -c 200 "$TMP/se" | tr '\n' ' ')"
  # shortcut: eine Sonde mit --lint-deny (rc != 0) gilt als UNSUPPORTED; erst
  # unterscheiden, wenn es eine solche Sonde gibt.
  elif [ $rc -ne 0 ] || grep -vE '^[^:]+:[0-9]+: W[0-9]{3} ' "$TMP/se" | grep -qiE '(^|: |sema |parse )error'; then
       st=UNSUPPORTED; det="rc=$rc $(grep -m1 -iE 'error' "$TMP/se")"   # kein gueltiger Linterlauf
  elif diff -q "$TMP/exp" "$TMP/act" >/dev/null; then st=PASS; det=""
  else st=FAIL; det="fehlt:[$(comm -23 "$TMP/exp" "$TMP/act" | tr '\n' ',')] unerwartet:[$(comm -13 "$TMP/exp" "$TMP/act" | tr '\n' ',')]"
  fi
  known="$(sed -n '1,3s|^// KNOWN:[[:space:]]*||p' "$f" | head -1)"
  # KNOWN deckt nur die genannten Paare (CLAUDE.md "known-red"), nicht die ganze Datei.
  if [ -n "$known" ] && { [ "$st" = FAIL ] || [ "$st" = PASS ]; }; then
    printf '%s\n' $known | sed -nE 's/^([0-9]+):(W[0-9]{3})$/\1 \2/p' | sort -u > "$TMP/kn"
    { comm -23 "$TMP/exp" "$TMP/act"; comm -13 "$TMP/exp" "$TMP/act"; } | sort -u > "$TMP/dev"
    if [ ! -s "$TMP/kn" ]; then st=FAIL; det="KNOWN ohne ZEILE:Wnnn: $known | $det"
    elif [ -n "$(comm -13 "$TMP/kn" "$TMP/dev")" ]; then st=FAIL; det="ausserhalb von KNOWN: $det"
    elif [ -n "$(comm -23 "$TMP/kn" "$TMP/dev")" ]; then st=STALE_KNOWN; det="nicht mehr rot: [$(comm -23 "$TMP/kn" "$TMP/dev" | tr '\n' ',')] $known"
    else st=KNOWN_RED; det="$known | $det"; fi
  fi
  case "$st" in PASS|KNOWN_RED) ;; *) bad=$((bad+1));; esac
  printf '%-8s %s %s\n' "$st" "$f" "$det"
  [ -n "$OUT" ] && printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$f" "$st" "$rc" "$ms" "$VER" "$REV" "$det" >> "$OUT"
done
echo "== $n Sonden, $((n-bad)) PASS, $bad nicht PASS ($VER @ $REV)"
[ $bad -eq 0 ]
