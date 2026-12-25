#!/usr/bin/env bash
# tests/x86_elem_kopf_4029_test.sh -- #4029: der {cap,len}-Kopf steht in der
# Adressverschiebung des Elementzugriffs, kein eigener Befehl je Zugriff.
# Werte fuer jede Breite, lokal und global, und die Befehlsform am Erzeugnis.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

python3 -I - "$T/k.lyx" "$T/soll" <<'PY'
import sys
typen = [("int8",8,1),("uint8",8,0),("int16",16,1),("uint16",16,0),("int32",32,1),("uint32",32,0),("int64",64,1),("uint64",64,1),("f32",0,0),("f64",0,0)]
src = "import std.io;\n"; main = []; soll = []
for t, bits, sg in typen:
    for ort in ("lokal", "global"):
        n = "%s_%s" % (ort, t)
        decl = "var g_%s: [8]%s;\n" % (n, t)
        arr = "a" if ort == "lokal" else "g_" + n
        if ort == "global": src += decl
        src += "fn %s(k: int64) {\n%s" % (n, "  var a: [8]%s;\n" % t if ort == "lokal" else "")
        src += "  var i: int64 := 0; while (i < 8) { %s[i] := (i * k) as %s; i := i + 1; }\n" % (arr, t)
        src += "  i := 0; while (i < 8) { PrintInt(%s[i] as int64); PrintStr(\" \"c); i := i + 1; }\n  PrintLn();\n}\n" % arr
        k = -37 if bits != 0 else 3
        main.append("  %s(0 - %d);" % (n, -k) if k < 0 else "  %s(%d);" % (n, k))
        werte = []
        for i in range(8):
            v = i * k
            if 0 < bits < 64:
                v &= (1 << bits) - 1
                if sg and v >= 1 << (bits - 1): v -= 1 << bits
            werte.append(str(v))
        soll.append(" ".join(werte) + " ")
src += "fn main(): int64 {\n%s\n  return 0;\n}\n" % "\n".join(main)
open(sys.argv[1], "w").write(src); open(sys.argv[2], "w").write("\n".join(soll) + "\n")
PY
if "$LYXC" --std-path="$ROOT" -O2 "$T/k.lyx" -o "$T/k" > "$T/log" 2>&1; then
  "$T/k" > "$T/ist" 2>&1
  cmp -s "$T/ist" "$T/soll" && ok "Werte: 10 Elementarten, lokal und global" || no "Werte" "$(diff "$T/ist" "$T/soll" | head -4 | tr '\n' ';')"
else no "k.lyx" "$(head -3 "$T/log")"; fi
if "$LYXC" --std-path="$ROOT" -O2 --emit=obj "$T/k.lyx" -o "$T/k.o" > /dev/null 2>&1; then
  objdump -d --no-show-raw-insn "$T/k.o" > "$T/dis"
  gefaltet=$(grep -cE '0x10\(%rax,%rbx,[1248]\)' "$T/dis")
  extra=$(grep -cE 'lea +0x10\(%rax\),%rcx' "$T/dis")
  [ "$gefaltet" -ge 40 ] && [ "$extra" = 0 ] && ok "Befehlsform: $gefaltet Zugriffe mit +16 in der Adresse, kein lea" || no "Befehlsform" "gefaltet=$gefaltet lea=$extra"
else no "obj" "uebersetzt nicht"; fi

echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
