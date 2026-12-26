#!/usr/bin/env bash
# extern fn aus dem vertrauten Baum gilt als ASSUMED, fremde bleibt unbekannt
# (docs/cdc-spezifikation.md Abschnitt 9, #3663).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
D="$(mktemp -d "${TMPDIR:-/tmp}/efxffi.XXXXXX")"
trap 'rm -r "$D"' EXIT
FEHLER=0
mkdir "$D/baum" "$D/baum/std" "$D/fremd" "$D/fremd/std"

unit() { # ziel kopf attr
  printf '%s\nunit std.vtr;\n\n%s\npub extern fn vtr_ruf(x: int64): int64 link "libc.so.6";\n\npub fn VtrRuf(): int64 { return vtr_ruf(1); }\n' "$2" "$3" > "$1/std/vtr.lyx"
}
printf 'import std.vtr;\nfn main(): int64 { VtrRuf(); return 0; }\n' > "$D/a.lyx"

pruefe() { # name erwartet_zeile std-path
  aus="$(cd "$D/$4" && "$LYXC" "$D/a.lyx" --std-path="$3" --effects -o "$D/a.bin" 2>&1)"
  if grep -qF -- "$2" <<<"$aus"; then echo "PASS $1"; else echo "FAIL $1: '$2' fehlt"; echo "$aus"; FEHLER=1; fi
}

unit "$D/baum" "" ""
pruefe "ohne Angabe: ASSUMED" "ASSUMED extern 'vtr_ruf' Effekt nicht angegeben: main (" "$D/baum" baum
pruefe "ohne Angabe: nie PASS" "Effektergebnis: UNPROVEN" "$D/baum" baum
unit "$D/baum" "" "@capabilities([fs.read])"
pruefe "eigene Angabe" "Effektmenge: {fs.read}" "$D/baum" baum
pruefe "eigene Angabe: ASSUMED" "Effektergebnis: PASS (ASSUMED)" "$D/baum" baum
unit "$D/baum" "@capabilities([fs.meta])" ""
pruefe "Angabe der Unit" "Effektmenge: {fs.meta}" "$D/baum" baum
# Fremd: std/ neben der Quelle, ausserhalb des massgeblichen Baums.
unit "$D/fremd" "@capabilities([fs.read])" ""
cp "$D/fremd/std/vtr.lyx" "$D/baum/std/vtr.lyx.alt"
pruefe "fremd bleibt unbekannt" "UNPROVEN extern-Aufruf (FFI) 'vtr_ruf'" "$D/baum" fremd

# Gleicher Name vertraut und fremd: der schlechtere Fall gilt.
unit "$D/baum" "" "@capabilities([fs.read])"
printf 'import std.vtr;\n@cap(network.tcp.connect)\nextern fn vtr_ruf(x: int64): int64 link "libc.so.6";\nfn main(): int64 { VtrRuf(); return 0; }\n' > "$D/a.lyx"
pruefe "gleicher Name fremd und vertraut" "UNPROVEN extern-Aufruf (FFI) 'vtr_ruf'" "$D/baum" baum

# #3731: angenommen ist nicht bekannt -- die Huelle einer Vertragsfunktion bleibt offen.
unit "$D/baum" "" "@capabilities([fs.read])"
printf 'import std.vtr;\n@performance(max_stack: 4096)\nfn f(): int64 { return VtrRuf(); }\nfn main(): int64 { return f(); }\n' > "$D/a.lyx"
pruefe "angenommen schliesst keine Huelle" "erste offene Kante: extern-Aufruf (FFI) 'vtr_ruf' in VtrRuf" "$D/baum" baum
[ "$FEHLER" -eq 0 ] && echo "ALL PASS"
exit "$FEHLER"
