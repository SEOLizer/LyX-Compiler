#!/usr/bin/env bash
# tests/abi_vorgabe_import_test.sh — #3556/#3557: Vorgabewerte IMPORTIERTER
# Funktionen (x86-64 und win64) landen an der richtigen Stelle.
#
# Gemessen wird der WERT in jedem Parameter, nicht das Vorhandensein einer
# Ausgabe. Drei Faelle, je mit eigenem Aufruf:
#   5 explizite + 2 Vorgaben  (7 Parameter: die Vorgabe liegt auf dem Stapel)
#   6 explizite + 2 Vorgaben  (8 Parameter)
#   7 explizite + 1 Vorgabe   (8 Parameter, Vorgabe = letzter Stapelplatz)
# Gegenprobe: dieselbe Funktion in DERSELBEN Unit mit denselben Aufrufen. Der
# eigene Pfad war schon richtig; der importierte muss ihn erreichen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/u"

cat > "$T/u/m.lyx" <<'EOF'
unit u.m;
pub fn v5(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64 = 0 - 10000000005, p6: int64 = 0 - 10000000006): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  return 0;
}
pub fn v6(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64, p6: int64 = 0 - 10000000006, p7: int64 = 0 - 10000000007): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  PrintInt(p7); PrintLn("");
  return 0;
}
pub fn v7(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64, p6: int64, p7: int64 = 0 - 10000000007): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  PrintInt(p7); PrintLn("");
  return 0;
}
EOF
cat > "$T/t.lyx" <<'EOF'
import u.m;
fn main(): int64 {
  var a: int64 := v5(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004);
  var b: int64 := v6(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004, 0 - 10000000005);
  var c: int64 := v7(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004, 0 - 10000000005, 0 - 10000000006);
  return 0;
}
EOF
# Gegenprobe: dieselben Aufrufe, Funktionen in derselben Unit
cat > "$T/s.lyx" <<'EOF'
fn v5(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64 = 0 - 10000000005, p6: int64 = 0 - 10000000006): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  return 0;
}
fn v6(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64, p6: int64 = 0 - 10000000006, p7: int64 = 0 - 10000000007): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  PrintInt(p7); PrintLn("");
  return 0;
}
fn v7(p0: int64, p1: int64, p2: int64, p3: int64, p4: int64, p5: int64, p6: int64, p7: int64 = 0 - 10000000007): int64 {
  PrintInt(p0); PrintLn(""); PrintInt(p1); PrintLn(""); PrintInt(p2); PrintLn("");
  PrintInt(p3); PrintLn(""); PrintInt(p4); PrintLn(""); PrintInt(p5); PrintLn(""); PrintInt(p6); PrintLn("");
  PrintInt(p7); PrintLn("");
  return 0;
}
fn main(): int64 {
  var a: int64 := v5(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004);
  var b: int64 := v6(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004, 0 - 10000000005);
  var c: int64 := v7(0 - 10000000000, 0 - 10000000001, 0 - 10000000002, 0 - 10000000003, 0 - 10000000004, 0 - 10000000005, 0 - 10000000006);
  return 0;
}
EOF

# Erwartete Ausgabe: v5 zeigt p0..p6, v6 und v7 zeigen p0..p7 — p_i ist
# -(10000000000 + i) (Aufrufwerte und Vorgaben folgen derselben Zaehlung).
reihe() { local n=$1 i; for ((i = 0; i < n; i++)); do echo "-$((10000000000 + i))"; done; }
soll="$({ reihe 7; reihe 8; reihe 8; })"

for fall in t s; do
  # Der Import sucht im Arbeitsverzeichnis zuerst (u/m.lyx liegt in $T).
  (cd "$T" && "$LYXC" "$fall.lyx" --std-path="$ROOT" -o "$fall.bin") >"$T/$fall.log" 2>&1; rc=$?
  if [ $rc != 0 ]; then nok "$fall: uebersetzt nicht (rc=$rc): $(grep -m1 -i error "$T/$fall.log")"; continue; fi
  got="$(timeout 20 "$T/$fall.bin" 2>&1)"
  if [ "$got" = "$soll" ]; then ok "$fall: alle drei Vorgabe-Faelle an der richtigen Stelle"
  else nok "$fall: falsche Werte:"; diff <(echo "$soll") <(echo "$got") | head -12; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
