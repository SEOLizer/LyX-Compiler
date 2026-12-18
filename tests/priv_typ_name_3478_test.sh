#!/usr/bin/env bash
# tests/priv_typ_name_3478_test.sh -- #3478: ein privates Struct einer Unit verdraengt
# nicht das gleichnamige (abweichende) Struct des Verbrauchers oder einer zweiten Unit.
# x86 meldete "Feld nicht aufloesbar: a", auch ohne Vorlage.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}; LYXC=$(readlink -f "$LYXC"); ROOT=$PWD
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/ut.lyx" <<'EOL'
type Knoten = struct { wert: int64; };
var g: Knoten;
pub fn Hole(v: int64): int64 { var k: Knoten; k.wert := v; return k.wert; }
pub fn Kopie<T>(v: T): int64 { var k: Knoten; k.wert := 40; var q: Knoten := k; return q.wert + 1; }
pub fn Global(v: int64): int64 { g.wert := v; return g.wert; }
EOL
cat > "$T/ut2.lyx" <<'EOL'
struct Knoten { x: int64; y: int64; z: int64; }
pub fn Drei(): int64 { var k: Knoten; k.x := 1; k.y := 2; k.z := 3; return k.x * 100 + k.y * 10 + k.z; }
EOL
cat > "$T/m.lyx" <<'EOL'
import ut;
import ut2;
struct Knoten { a: int64; b: int64; }
fn main(): int64 {
  var k: Knoten; k.a := 5; k.b := 3;
  PrintLn(k.a); PrintLn(k.b); PrintLn(Hole(7)); PrintLn(Drei()); PrintLn(Kopie<int64>(1)); PrintLn(Global(9));
  return 0;
}
EOL
soll=$'5\n3\n7\n123\n41\n9'
for z in x86_64: arm64:${QEMU_ARM64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -z "$q" ] && [ "$(uname -m)" != x86_64 ] && continue
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; [ -n "$q" ] && opt=--target=$ziel
    (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $opt m.lyx -o m.$ziel) > "$T/log" 2>&1 || { nok "$ziel Bau" "$(grep -i error "$T/log")"; continue; }
    aus="$($q "$T/m.$ziel" 2>&1)"
    [ "$aus" = "$soll" ] && ok "$ziel: eigenes Knoten {a,b}, private Knoten der Units unveraendert" || nok "$ziel" "'$aus'"
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
