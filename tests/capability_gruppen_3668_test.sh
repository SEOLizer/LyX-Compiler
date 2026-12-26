#!/usr/bin/env bash
# #3668: Gruppen network@1 und fs.mutate@1 expandieren auf genau ihre Mitglieder.
# Nachweis am Erzeugnis: dieselben Bytes wie die ausgeschriebene Liste, andere
# Bytes, sobald ein Mitglied fehlt oder eines dazukommt.
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
D="$(mktemp -d "${TMPDIR:-/tmp}/capgr.XXXXXX")"
trap 'rm -r "$D"' EXIT
FEHLER=0

bau() { # liste ziel
  printf '@capabilities([%s])\nfn main(): int64 { return 0; }\n' "$1" > "$D/p.lyx"
  "$LYXC" "$D/p.lyx" -o "$D/$2" >"$D/$2.log" 2>&1
}

pruefe() { # gruppe mitglieder... ; "fremd" ist ein Recht ausserhalb der Gruppe
  g="$1"; fremd="$2"; shift 2
  alle="$(IFS=,; echo "$*")"
  bau "system.exit, $g" g || { echo "FAIL $g uebersetzt nicht"; cat "$D/g.log"; FEHLER=1; return; }
  bau "system.exit, $alle" l || { echo "FAIL $g: Liste uebersetzt nicht"; FEHLER=1; return; }
  if cmp -s "$D/g" "$D/l"; then echo "PASS $g == Liste"; else echo "FAIL $g != Liste"; FEHLER=1; fi
  for weg in "$@"; do
    rest=(); for m in "$@"; do [ "$m" = "$weg" ] || rest+=("$m"); done
    bau "system.exit, $(IFS=,; echo "${rest[*]}")" o
    if cmp -s "$D/g" "$D/o"; then echo "FAIL $g: ohne $weg bytegleich, Mitglied nicht belegt"; FEHLER=1; else echo "PASS $g enthaelt $weg"; fi
  done
  bau "system.exit, $alle, $fremd" f
  if cmp -s "$D/g" "$D/f"; then echo "FAIL $g enthaelt $fremd (oder $fremd ist wirkungslos)"; FEHLER=1; else echo "PASS $g ohne $fremd"; fi
}

pruefe network fs.read network.tcp.bind network.tcp.connect network.udp.bind network.udp.connect network.unix network.raw
pruefe fs.mutate fs.meta fs.write fs.create fs.delete fs.perm fs.xattr

abweisen() { # quelle-liste meldung
  if bau "$1" x; then echo "FAIL $1 angenommen"; FEHLER=1
  elif grep -q -- "$2" "$D/x.log"; then echo "PASS $1 -> $2"
  else echo "FAIL $1: andere Meldung"; cat "$D/x.log"; FEHLER=1; fi
}
abweisen 'fs.mutate(path: "/tmp")' CDC005
abweisen 'network(port: 80)' CDC005
abweisen 'networks' "nbekannte"
abweisen 'network.tcp' "nbekannte"
abweisen 'fs' "nbekannte"

[ "$FEHLER" -eq 0 ] && echo "ALL PASS"
exit "$FEHLER"
