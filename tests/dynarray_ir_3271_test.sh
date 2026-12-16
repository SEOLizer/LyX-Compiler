#!/bin/bash
# #3271 und #2838 (Rest): push/append/pop auf einem dynamischen Array und
# StrEndsWith liefen nur auf dem x86-Weg. arm64 und riscv64 brachen beim
# Uebersetzen ab ("unbekannter Name im Aufruf: push", "...StrEndsWith") oder
# -- die Methodenform `a.push(x)` -- mit "Methode nicht aufloesbar: Array.push".
# Die Senkung steht jetzt in ir_lower.lyx (lowerDynArrayPush/Pop, der Zweig
# fuer StrEndsWith und die Zeile fuer cap), und dieser Test misst die WIRKUNG:
# die Ausgabe der Programme unter qemu muss der erwarteten Ausgabe entsprechen,
# die von Hand aus der Aufgabe gerechnet ist. x86 laeuft dieselbe Erwartung,
# damit eine Abweichung der Senkung von der x86-Fassung sichtbar wird.
#
# Vor dem Fix ist der Test rot: arm64 und riscv64 brechen beim Uebersetzen ab.
# Ein reiner Uebersetzungstest waere gruen, wenn die Senkung zwar vorhanden,
# aber falsch rechnet -- darum wird jede Zeile der Ausgabe verglichen.
#
# Randfaelle: Anlage bei Nullzeiger (`var a: Array<int64>;` ohne Startwert);
# cap 0 aus dem Literal `[]` (Verdoppelung beginnt bei 1024); Wachstum ueber
# mehrere Stufen (2500 Elemente); pop auf leerem Array liefert 0 wie auf x86;
# globales Array; `append`; StrEndsWith mit leerem Suffix, laengerem Suffix,
# gleichem Wort und Abweichung im ersten Suffixzeichen.
#
# Qemu fehlt: rot, kein SKIP -- sonst waere das Ergebnis ohne Aussage.
cd "$(dirname "$0")/.." || exit 1
ulimit -c 0   # qemu legt sonst .core ins Arbeitsverzeichnis (Repo-Wurzel)
ROOT="$(pwd)"
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. tests/lib/qemu.sh
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/dyn.lyx" <<'LYX'
import std.io;
var gArr: Array<int64>;

fn main(): int64 {
  var a: Array<int64>;
  var i: int64 := 0;
  while (i < 2500) {
    a.push(i * 3);
    i := i + 1;
  }
  PrintLn(StrFromInt(len(a)));
  PrintLn(StrFromInt(a[2499]));
  var p: int64 := a.pop();
  PrintLn(StrFromInt(p));
  PrintLn(StrFromInt(len(a)));
  append(a, 5);
  PrintLn(StrFromInt(a[2499]));
  PrintLn(StrFromInt(len(a)));
  push(gArr, 11);
  push(gArr, 22);
  PrintLn(StrFromInt(len(gArr)));
  PrintLn(StrFromInt(pop(gArr)));
  var e: int64[] := [];
  push(e, 8);
  push(e, 9);
  PrintLn(StrFromInt(e[0] + e[1]));
  PrintLn(StrFromInt(len(e)));
  var emp: Array<int64>;
  PrintLn(StrFromInt(pop(emp)));
  PrintLn(StrFromInt(len(emp)));
  return 0;
}
LYX

cat > "$T/dyn.erw" <<'ERW'
2500
7497
7497
2499
5
2500
2
22
17
2
0
0
ERW

cat > "$T/se.lyx" <<'LYX'
import std.io;
fn t(s: pchar, x: pchar): int64 {
  if StrEndsWith(s, x) { return 1; }
  return 0;
}
fn main(): int64 {
  PrintLn(StrFromInt(t("foobar"c, "zar"c)));
  PrintLn(StrFromInt(t("foobar"c, "Bar"c)));
  PrintLn(StrFromInt(t("foobar"c, "foobar"c)));
  PrintLn(StrFromInt(t("foobar"c, "xfoobar"c)));
  PrintLn(StrFromInt(t("foobar"c, ""c)));
  PrintLn(StrFromInt(t("bar"c, "obar"c)));
  PrintLn(StrFromInt(t("aab"c, "ab"c)));
  return 0;
}
LYX

cat > "$T/se.erw" <<'ERW'
0
0
1
0
1
0
1
ERW

# Eine Zeile je Programm und Ziel: uebersetzt, laeuft, Ausgabe == Erwartung.
pruefe() {
  local name="$1" ziel="$2" emu="$3" lauf="$4"
  local bin="$T/$name.$ziel"
  if ! "$LYXC" --std-path="$ROOT" --target="$ziel" "$T/$name.lyx" -o "$bin" > "$T/$name.$ziel.log" 2>&1; then
    pr fail "$name --target=$ziel: uebersetzt nicht ($(grep -m1 lyxc: "$T/$name.$ziel.log"))"; return
  fi
  if [ -n "$emu" ]; then
    "$emu" "$bin" > "$T/$name.$ziel.out" 2>&1
  else
    "$bin" > "$T/$name.$ziel.out" 2>&1
  fi
  local rc=$?
  if [ "$rc" -eq 0 ] && diff -q "$T/$name.erw" "$T/$name.$ziel.out" > /dev/null; then
    pr ok "$name $ziel: Ausgabe == Erwartung"
  else
    pr fail "$name $ziel: rc=$rc, Ausgabe weicht ab: $(diff "$T/$name.erw" "$T/$name.$ziel.out" | head -4 | tr '\n' ' ')"
  fi
}

for prog in dyn se; do
  pruefe "$prog" x86_64 ""  ""
  pruefe "$prog" arm64 "$QEMU_ARM64" ""
  pruefe "$prog" riscv64 "$QEMU_RISCV64" ""
done

# Fehlender Emulator ist rot (nicht SKIP): sonst liefe die Pruefung nie.
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  pr fail "ein Emulator fehlt (QEMU_ARM64 oder QEMU_RISCV64 leer): Gegenmessung nicht gelaufen"
fi

echo "=== dynarray_ir_3271: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
