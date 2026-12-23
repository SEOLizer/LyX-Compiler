#!/usr/bin/env bash
# tests/xtensa_vergleich_3831_test.sh — Rangvergleiche auf xtensa ueber die
# ganze Wortbreite (#3831). Vorher: SUB + Vorzeichentest, der ueberlaeuft
# (5 < MIN war wahr). Alle Paare aus einer Randwertliste, signed und
# vorzeichenlos, je 6 Operatoren; Sollwerte aus Python.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
. "$(dirname "$0")/lib/qemu.sh"

# Je Operator eine Funktion; die Parameter verhindern, dass gefaltet wird.
# Zweite Haelfte: dieselben Bitmuster als uint64 (BLTU/BGEU).
python3 - > "$TMP/c.lyx" <<'PY'
W = [-2**31, -2**31+1, -1431655766, -65536, -1, 0, 1, 5, 65535, 2**30, 2**31-1]
def lit(v):
    if v == -2**31: return "(0 - 2147483647 - 1)"
    return str(v) if v >= 0 else "(0 - %d)" % -v
ops = [("lt","<"),("le","<="),("gt",">"),("ge",">="),("eq","=="),("ne","!=")]
for typ, p in (("int64","s"),("uint64","u")):
    for n, o in ops:
        print("fn %s%s(a: %s, b: %s): int64 { if (a %s b) { return 1; } return 0; }" % (p, n, typ, typ, o))
paare = [(a, b) for a in W for b in W]
i = 0
aufrufe = []
for typ, p, mod in (("int64","s",0),("uint64","u",2**32)):
    for a, b in paare:
        x, y = (a % mod, b % mod) if mod else (a, b)
        body = " ".join("if (%s%s(a, b) != %d) { return 1; }" % (p, n, eval("x %s y" % o)) for n, o in ops)
        print("fn t%d(a: %s, b: %s): int64 { %s return 0; }" % (i, typ, typ, body))
        cast = " as uint64" if mod else ""
        aufrufe.append("  if (t%d(%s%s, %s%s) != 0) { return %d; }" % (i, lit(a), cast, lit(b), cast, 2 if mod else 1))
        i += 1
print("fn main(): int64 {")
print("\n".join(aufrufe))
print("  return 0;\n}")
PY
if ! (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" --target=esp32 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
  echo "FAIL uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/c.log")"; exit 1
fi
if [ -z "$QEMU_XTENSA" ]; then echo "HINWEIS: qemu-xtensa fehlt, nur uebersetzt"; exit 0; fi
python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/c.elf" "$TMP/c.run" >/dev/null || { echo "FAIL Huelle"; exit 1; }
timeout 60 "$QEMU_XTENSA" "$TMP/c.run" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then echo "PASS 121 Paare, 6 Operatoren, signed und vorzeichenlos"
else echo "FAIL rc=$rc (1 = signed, 2 = vorzeichenlos)"; exit 1; fi

# Kleines Programm: macht den Vergleichsfehler allein sichtbar (ohne die
# 1024er-Grenze der Sprungstellen), dazu ein Rumpf ueber 2 KB (BR_FALSE).
{
  echo 'fn lt(a: int64, b: int64): int64 { if (a < b) { return 1; } return 0; }'
  echo 'fn lang(c: int64): int64 { var s: int64 := 0; if (c > 0) {'
  for i in $(seq 1 300); do echo "  s := s + 1;"; done
  echo '} return s; }'
  echo 'fn main(): int64 { if (lt(5, 0 - 2147483647 - 1) != 0) { return 1; }'
  echo '  if (lang(1) != 300) { return 2; } if (lang(0) != 0) { return 3; } return 0; }'
} > "$TMP/k.lyx"
(cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/k.lyx" --target=esp32 -o "$TMP/k.elf" >"$TMP/k.log" 2>&1) || { echo "FAIL k uebersetzt nicht"; exit 1; }
python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/k.elf" "$TMP/k.run" >/dev/null || exit 1
timeout 60 "$QEMU_XTENSA" "$TMP/k.run" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then echo "PASS 5<MIN falsch, Rumpf ueber 2 KB"; else echo "FAIL klein rc=$rc"; exit 1; fi
