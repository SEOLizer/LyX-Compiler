#!/usr/bin/env bash
# tests/mcdc_frei32_4028_test.sh -- --mcdc-laufzeit auf arm-cm (#4028): Zaehler, .mcdc per
# Semihosting (qemu-system-arm) und derselbe Bericht wie auf x86-64. Die lyxos-Haelfte wurde
# unter dem Kernel gemessen; hier werden Warnung und Erzeugnis geprueft.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > m.lyx <<'LYX'
fn f(a: int64, b: int64): int64 { if (a == 1 && b == 1) { return 1; } return 0; }
fn g(a: int64, b: int64, c: int64): int64 { if (a == 1 || b == 1 && c == 1) { return 1; } return 0; }
fn main(): int64 {
  var s: int64 := f(1, 1) + f(0, 1) + f(1, 0) + g(0, 1, 1) + g(0, 0, 1);
  PrintInt(McdcAuswertungen(0)); PrintLn("");
  PrintInt(McdcWahr(0)); PrintLn("");
  PrintInt(McdcAuswertungen(1)); PrintLn("");
  return 0;
}
LYX
"$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit m.lyx -o x86 >cc 2>&1 || no x86-bau "$(tail -2 cc)"
./x86 >/dev/null
"$LYXC" --mcdc-bericht=x86.txt x86.mcdc >/dev/null 2>&1

if command -v qemu-system-arm >/dev/null 2>&1; then
  if "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit m.lyx -o m.elf >cc 2>&1; then
    got="$( (timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel m.elf 2>&1) 2>/dev/null | grep -v "^qemu" | tr -d '\r' | paste -sd,)"
    [ "$got" = "3,1,2" ] && ok arm-cm-zaehler || no arm-cm-zaehler "Ausgabe '$got'"
    if "$LYXC" --mcdc-bericht=cm.txt m.elf.mcdc >r 2>&1; then
      cmp -s cm.txt x86.txt && ok arm-cm-bericht-wie-x86 || no arm-cm-bericht "$(diff x86.txt cm.txt | head -4)"
    else no arm-cm-bericht "$(head -3 r)"; fi
  else no arm-cm-bau "$(grep -i -A2 error cc | head -3)"; fi
  # Mehr Entscheidungen als Zaehlerplaetze: laut.
  { echo 'fn main(): int64 {'; echo '  var k: int64 := 0;'
    for i in $(seq 1 33); do echo "  if (k == $i) { k := 1; }"; done
    echo '  return k;'; echo '}'; } > v.lyx
  if "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit v.lyx -o v.elf >cc 2>&1; then no voll "uebersetzt"
  else grep -q "Platz reicht nicht" cc && ok arm-cm-voll-laut || no voll "$(head -c 160 cc)"; fi
  # Ab 9 Bedingungen: Zeilenliste (32 Plaetze). Derselbe Bericht wie auf x86-64, fuer
  # 9 und 31 Bedingungen.
  for k in 9 31; do
    python3 - "$k" > n$k.lyx <<'PY'
import sys
k = int(sys.argv[1])
print("fn f(a: int64): int64 { if (%s) { return 1; } return 0; }" % " && ".join("a != %d" % i for i in range(k)))
print("fn main(): int64 {\n  var s: int64 := f(100) + f(0) + f(3) + f(%d) + f(100);\n  return 0;\n}" % (k - 1))
PY
    "$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit n$k.lyx -o x$k >cc 2>&1 && ./x$k && "$LYXC" --mcdc-bericht=x$k.txt x$k.mcdc >/dev/null 2>&1
    "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit n$k.lyx -o c$k.elf >cc 2>&1
    (timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel c$k.elf >/dev/null 2>&1) 2>/dev/null
    "$LYXC" --mcdc-bericht=c$k.txt c$k.elf.mcdc >r 2>&1
    grep -q ": abgedeckt" x$k.txt && cmp -s x$k.txt c$k.txt && ok arm-cm-$k-bedingungen-wie-x86 || no arm-cm-$k "$(diff x$k.txt c$k.txt 2>&1 | head -4) $(head -3 cc r)"
  done
  # Mehr als 32 verschiedene Zeilen: laut im Bericht, keine falsche Vollstaendigkeit.
  python3 > v2.lyx <<'PY'
print("fn f(a: int64): int64 { if (%s) { return 1; } return 0; }" % " && ".join("((a & %d) != 0 || (a & %d) != 0)" % (1 << i, 2 << i) for i in range(0, 12, 2)))
print("fn main(): int64 {\n  var i: int64 := 4095;\n  while (i > 0) { var s: int64 := f(i); i := i - 37; }\n  return 0;\n}")
PY
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit v2.lyx -o v2.elf >cc 2>&1
  (timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel v2.elf >/dev/null 2>&1) 2>/dev/null
  "$LYXC" --mcdc-bericht=v2.txt v2.elf.mcdc >r 2>&1
  grep -q "32 verschiedene Zeilen" v2.txt && grep -q "Zeilenliste voll" v2.txt && ok arm-cm-zeilenliste-voll || no arm-cm-liste "$(head -3 v2.txt r cc)"
  # Zwei Bloecke zu je rund 19 KiB: der zweite passt nicht mehr in die 32-KiB-Arena (#4125).
  python3 > g.lyx <<'PY'
c = " && ".join(["a == 1"] * 255)
print("fn main(): int64 {\n  var a: int64 := 1;\n  if (%s) { a := 2; }\n  if (%s) { a := 3; }\n  return a;\n}" % (c, c))
PY
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit g.lyx -o g.elf >cc 2>&1
  grep -q "ohne Platz in der Arena" cc && ok arm-cm-arena-voll-warnt || no arm-cm-arena "$(head -c 160 cc)"
else echo "HINWEIS: qemu-system-arm fehlt"; fi

"$LYXC" --std-path="$ROOT" --target=lyxos --mcdc-laufzeit m.lyx -o m.lbf >cc 2>&1
grep -q "fs.write" cc && ok lyxos-ohne-recht-warnt || no lyxos-warnung "$(head -c 160 cc)"
{ echo '@capabilities([fs.write])'; cat m.lyx; } > w.lyx
"$LYXC" --std-path="$ROOT" --target=lyxos --mcdc-laufzeit w.lyx -o w.lbf >cc 2>&1 && ! grep -q "fs.write" cc && ok lyxos-mit-recht-still || no lyxos-recht "$(head -c 160 cc)"
python3 -c 'import sys; d=open("w.lbf","rb").read(); sys.exit(not (b"w.lbf.mcdc" in d and bytes.fromhex("48b80100000000000000") in d and bytes.fromhex("48b85f00000000000000") not in d))' && ok lyxos-dump-ueber-nr-1 || no lyxos-dump "Pfad oder Syscall-Nummer"

if command -v qemu-system-arm >/dev/null 2>&1; then
  printf 'fn f(a: int64): int64 { if (a == 1) { return 1; } return 0; }\nfn main(): int64 { var x: int64 := f(1); PrintInt(McdcWahr(99)); PrintLn(""); return 0; }\n' > o.lyx
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit o.lyx -o o.elf >cc 2>&1
  (timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel o.elf >o.txt 2>&1) 2>/dev/null
  grep -q "ausserhalb der Tabelle" o.txt && ok arm-cm-nummer-laut || no arm-cm-nummer "$(head -3 o.txt)"
  # Kein stiller Ueberlapp mit dem Stapel: zwei @redundant-Regionen ueber 8 KB SRAM.
  printf 'region A size=16384\nregion B size=16384\n' > p.txt
  printf '@redundant var a: int64 region A := 1;\n@redundant var b: int64 region B := 2;\nfn main(): int64 { return a + b; }\n' > t.lyx
  "$LYXC" --std-path="$ROOT" --speicherprofil=p.txt --target=arm-cm4 t.lyx -o t.elf >cc 2>&1 && no sram "uebersetzt" || { grep -q "7168" cc && ok arm-cm-sram-voll-laut || no sram "$(head -c 160 cc)"; }
fi

# #4026 (Nachtrag 4de9d9567), beide Teile.
if command -v qemu-system-arm >/dev/null 2>&1; then
  lauf() { (timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$1" 2>&1) 2>/dev/null | grep -v "^qemu" | tr -d '\r' | paste -sd,; }
  # SYS_OPEN scheitert (Zielpfad ist ein Verzeichnis): die -1 muss als negativ ankommen.
  mkdir sf.elf.mcdc
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit m.lyx -o sf.elf >cc 2>&1
  got="$(lauf sf.elf)"
  case "$got" in *"nicht geschrieben (SYS_OPEN)"*) ok semihosting-fehler-negativ ;; *) no semihosting-vorzeichen "Ausgabe '$got'" ;; esac
  # Die PrintFloat-Laufzeit wird nicht vermessen: der Bericht zaehlt nur die eigene Entscheidung.
  printf 'fn main(): int64 { var a: int64 := 1; if (a == 1 && a < 2) { PrintFloat(2.5); PrintLn(""c); } exit(0); return 0; }\n' > pf.lyx
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit pf.lyx -o pf.elf >cc 2>&1
  got="$(lauf pf.elf)"
  "$LYXC" --mcdc-bericht=pf.txt pf.elf.mcdc >r 2>&1
  [ "$got" = "2.500000" ] && [ "$(grep -c '^Entscheidung #' pf.txt)" = 1 ] && grep -q '(main)' pf.txt && ok printfloat-nicht-vermessen || no printfloat-vermessen "'$got' $(cat pf.txt | head -8 | paste -sd' ')"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
