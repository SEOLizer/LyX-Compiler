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

# Ziel lyxos: Gruppe und Liste tragen dieselben LBF-Bits.
for g in "network:network.tcp.bind,network.tcp.connect,network.udp.bind,network.udp.connect,network.unix,network.raw" \
         "fs.mutate:fs.write,fs.create,fs.delete,fs.perm,fs.xattr"; do
  name="${g%%:*}"
  for v in "g:system.exit,$name" "l:system.exit,${g#*:}"; do
    printf '@capabilities([%s])\nfn main(): int64 { return 0; }\n' "${v#*:}" > "$D/p.lyx"
    "$LYXC" "$D/p.lyx" --target=lyxos -o "$D/os_${v%%:*}" >"$D/os.log" 2>&1 || { echo "FAIL lyxos $name"; cat "$D/os.log"; FEHLER=1; }
  done
  # Der Kopf traegt den Quelltext-Hash (bis Byte 171); verglichen wird dahinter.
  cmp -s <(tail -c +257 "$D/os_g") <(tail -c +257 "$D/os_l") && echo "PASS lyxos $name == Liste" || { echo "FAIL lyxos $name != Liste"; FEHLER=1; }
done

# Bericht nennt Gruppe und Version.
bau "system.exit, network, fs.mutate" r; "$LYXC" "$D/p.lyx" --effects -o "$D/r" >"$D/r.log" 2>&1
for v in "network@1" "fs.mutate@1"; do
  grep -qF "Capability-Gruppe $v" "$D/r.log" && echo "PASS Bericht nennt $v" || { echo "FAIL Bericht ohne $v"; FEHLER=1; }
done

abweisen() { # quelle-liste meldung
  if bau "$1" x; then echo "FAIL $1 angenommen"; FEHLER=1
  elif grep -q -- "$2" "$D/x.log"; then echo "PASS $1 -> $2"
  else echo "FAIL $1: andere Meldung"; cat "$D/x.log"; FEHLER=1; fi
}
abweisen 'fs.mutate(path: "/tmp")' CDC005
abweisen 'network(port: 80)' CDC005
abweisen 'fs.write(path: "/tmp"), fs.mutate' CDC005
abweisen 'fs.mutate, fs.write(path: "/tmp")' CDC005
abweisen 'networks' "nbekannte"
abweisen 'network.tcp' "nbekannte"
abweisen 'fs' "nbekannte"

printf '@cap(network)\nextern fn getpid(): int64 link "libc.so.6";\nfn main(): int64 { return getpid() * 0; }\n' > "$D/c.lyx"
if "$LYXC" "$D/c.lyx" -o "$D/c" >"$D/c.log" 2>&1; then echo "FAIL @cap(network) angenommen"; FEHLER=1; else grep -q CDC005 "$D/c.log" && echo "PASS @cap(network) -> CDC005" || { echo "FAIL @cap"; FEHLER=1; }; fi

[ "$FEHLER" -eq 0 ] && echo "ALL PASS"
exit "$FEHLER"
