#!/usr/bin/env bash
# tests/f64_nan_builtins_3209_test.sh — fEq/fLt/fLe sind bei NaN falsch (#3209), auf x86 und lyxos.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { rm -f "$TMP/c"; (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" "$@") >"$TMP/c.log" 2>&1; }
gleich() { # name, erwartet (Zeilen durch Leerzeichen); Quelle steht in $TMP/c.lyx
  baue || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?; got="$(echo "$got" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$2 " ]; then ok "$1"; else no "$1" "rc=$rc '$got' statt '$2'"; fi
}
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  var z: f64 := 0.0; var n: f64 := z / z; var p: f64 := 1.0; var q: f64 := 2.0;
  var t: int64 := 0;
  t := fEq(n, n); PrintLn(t); t := fEq(n, p); PrintLn(t); t := fLt(n, p); PrintLn(t); t := fLe(n, p); PrintLn(t);
  t := fGt(n, p); PrintLn(t); t := fGe(n, p); PrintLn(t); t := fLt(p, n); PrintLn(t); t := fLe(p, n); PrintLn(t);
  t := fEq(p, p); PrintLn(t); t := fEq(p, q); PrintLn(t); t := fLt(p, q); PrintLn(t); t := fLt(q, p); PrintLn(t);
  t := fLt(p, p); PrintLn(t); t := fLe(p, p); PrintLn(t); t := fLe(q, p); PrintLn(t);
  return 0;
}
EOF
gleich nan_und_zahlen "0 0 0 0 0 0 0 0 1 0 1 0 0 1 0"
# lyxos laeuft hier nicht (Kernel noetig): am ERZEUGNIS pruefen. Geordnete Form
# (ucomisd vertauscht + seta) vorhanden, `ucomisd; setb/setbe` nirgends.
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/c.lyx" -o "$TMP/c.lbf") >"$TMP/l.log" 2>&1; then
  hex="$(od -An -v -tx1 "$TMP/c.lbf" | tr -d ' \n')"
  if echo "$hex" | grep -q '660f2ec80f97c0' && echo "$hex" | grep -q '660f2ec10f94c00f9bc120c8' \
     && ! echo "$hex" | grep -qE '660f2ec10f9[26]c0'; then ok lyxos_bytes
  else no lyxos_bytes "ungeordneter Vergleich im Erzeugnis"; fi
else no lyxos_bytes "compile: $(grep -i error "$TMP/l.log" | head -1)"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
