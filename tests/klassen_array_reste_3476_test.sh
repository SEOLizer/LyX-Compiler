#!/usr/bin/env bash
# tests/klassen_array_reste_3476_test.sh -- Nebenbefunde zu #3476:
#  * x86 `array<K>`-Local/-Parameter: `a[0].w` las die Slot-ADRESSE als Objekt (still 0)
#  * x86 `new K()` vor der Deklaration von K lief ohne Create
#  * Array-Local mit dem Namen eines Feldes wurde nie freigegeben (x86 1,2 GB, IR 40 MB)
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/k.lyx" <<'EOL'
fn erst(p: array<K>): int64 { return p[0].w; }
fn main(): int64 {
    var o: K := new K(); PrintLn(o.w);
    var a: array<K>; push(a, o); push(a, o); PrintLn(a[0].w); o.w := 7; PrintLn(a[1].w); PrintLn(erst(a));
    var x: K := a[0]; PrintLn(x.w);
    return 0;
}
type K = class { w: int64; fn Create() { self.w := 1; } };
EOL
cat > "$T/n.lyx" <<'EOL'
type K = class { w: int64; fn Create() { self.w := 1; } };
type H = struct { a: int64; };
fn f(i: int64): int64 { var h: H; h.a := i; var a: [4]K; a[1].w := h.a; return a[1].w; }
fn main(): int64 { var s: int64 := 0; for i := 1 to 300000 { s += f(i); } PrintLn(s); return 0; }
EOL
for z in x86_64: arm64:${QEMU_ARM64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -z "$q" ] && [ "$(uname -m)" != x86_64 ] && continue
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; grenze=4000; [ -n "$q" ] && { opt=--target=$ziel; grenze=11000; }
    for f in k:$'1\n1\n7\n7\n7' n:45000150000; do
        n=${f%%:*}; soll=${f#*:}
        "$LYXC" --std-path=. $opt "$T/$n.lyx" -o "$T/$n.$ziel" > "$T/log" 2>&1 || { nok "$ziel $n Bau" "$(grep -i error "$T/log")"; continue; }
        aus="$(/usr/bin/time -o "$T/rss" -f %M $q "$T/$n.$ziel" 2>&1)"; rss=$(tail -1 "$T/rss")
        [ "$aus" = "$soll" ] && [ "$rss" -lt $grenze ] && ok "$ziel $n (${rss} KB)" || nok "$ziel $n" "'$aus' ${rss} KB"
    done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
