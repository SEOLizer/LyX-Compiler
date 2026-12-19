#!/usr/bin/env bash
# tests/break_im_match_3513_test.sh -- #3513: `break` im `match` verlaesst nur
# den match (x86-64 tat das, arm64/riscv verliessen die Schleife).
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/p.lyx" <<'EOL'
unit main;
fn mitDefer(j: int64): int64 {
    var s: int64 := 0;
    match j { case 4 => { defer PrintStr("d "); s := 1; break; s := 100; } case _ => { s := 2; } }
    PrintStr("nach ");
    return s;
}
fn main(): int64 {
    var j: int64 := 0; var s: int64 := 0;
    while (j < 5) { j := j + 1; match j { case 4 => { break; } case _ => { s := s + j; } } }
    PrintInt(s); PrintStr(" "); PrintInt(j); PrintStr(" ");
    j := 0; s := 0;
    // break NACH dem match gilt wieder der Schleife; continue im match auch.
    while (j < 9) { j := j + 1; match j { case 2 => { continue; } case _ => { s := s + j; } } if (j == 4) { break; } }
    PrintInt(s); PrintStr(" ");
    // switch im match: innerstes Ziel zuerst, dann der match.
    j := 0;
    while (j < 3) { j := j + 1; match j { case _ => { switch (j) { case 1: { break; } default: { break; } } PrintStr("s"); break; PrintStr("X"); } } }
    PrintStr(" ");
    PrintInt(mitDefer(4)); PrintStr("\n");
    return 0;
}
EOL
soll="11 5 8 sss d nach 1"
for z in "x86_64:" "arm64:${QEMU_ARM64:-fehlt}" "riscv:${QEMU_RISCV64:-fehlt}"; do
    ziel=${z%%:*}; q=${z#*:}
    if ! "$LYXC" "$T/p.lyx" --target=$ziel -o "$T/$ziel" >"$T/$ziel.log" 2>&1; then nok "$ziel" "uebersetzt nicht"; continue; fi
    if [ -n "$q" ] && ! command -v "$q" >/dev/null; then ok "$ziel (nur uebersetzt)"; continue; fi
    ist=$($q "$T/$ziel")
    if [ "$ist" = "$soll" ]; then ok "$ziel"; else nok "$ziel" "$ist"; fi
done
# Die Rueckgabeflusspruefung (#3415) zaehlt wie der Codegen.
printf 'unit main;\nfn f(j: int64): int64 { if (j == 7) { return 7; } match j { case 1 => { break; } case _ => { break; } } }\nfn main(): int64 { return f(1); }\n' > "$T/offen.lyx"
printf 'unit main;\nfn f(): int64 { var j: int64 := 0; while (true) { match j { case 1 => { break; } case _ => { return 0; } } j := j + 1; } }\nfn main(): int64 { return f(); }\n' > "$T/endlos.lyx"
out=$("$LYXC" "$T/offen.lyx" -o "$T/offen" 2>&1)
if echo "$out" | grep -q "#3415"; then ok "break im match: Ende erreichbar"; else nok "break im match: Ende erreichbar" "$out"; fi
out=$("$LYXC" "$T/endlos.lyx" -o "$T/endlos" 2>&1) && ok "break im match verlaesst die Schleife nicht" || nok "break im match verlaesst die Schleife nicht" "$out"

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
