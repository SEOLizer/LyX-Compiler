#!/usr/bin/env bash
# tests/compare_ast_4136_test.sh -- #4136: behaviour_compare.py liest
# Modulvariablen und Funktionen aus dem Syntaxbaum des Compilers.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
LYXC="$LYXC" ROOT="$ROOT" timeout 600 python3 - <<'PY'
import os, sys, tempfile
root = os.environ["ROOT"]; sys.path.insert(0, root + "/tools")
import behaviour_compare as bc
# g steht in einem @if-Block: die Textanalyse sah sie nicht und verglich sie nicht.
def quelle(wert):
    return ("@if (TARGET_LINUX) {\nvar g: int64 := 0;\n}\n"
            "fn f(a: bool): int64 { g := %d; return 0; }\nfn main(): int64 { return 0; }\n" % wert)
rc = 0
with tempfile.TemporaryDirectory() as d:
    a = bc.Seite(os.environ["LYXC"], root, quelle(1), d, [])
    b = bc.Seite(os.environ["LYXC"], root, quelle(2), d, [])
    try:
        e = bc.vergleiche(a, b, "f", {})
        st = e["status"]
    except bc.Offen as x:
        st = "OFFEN %s" % x
    print(("PASS" if st == "FAIL" else "FAIL"), "modulvariable_in_atif:", st)
    rc |= st != "FAIL"
    # Gegenprobe: gleiches Verhalten bleibt PASS.
    c = bc.Seite(os.environ["LYXC"], root, quelle(1), d, [])
    st = bc.vergleiche(a, c, "f", {})["status"]
    print(("PASS" if st != "FAIL" else "FAIL"), "gleich:", st)
    rc |= st == "FAIL"
    # Funktionsname nur in Kommentar/Zeichenkette zaehlt nicht als Aufruf.
    q = 'fn f(a: bool): int64 { // getpid(\n  PrintLn("Random("c); return 1; }\nfn main(): int64 { return 0; }\n'
    s = bc.Seite(os.environ["LYXC"], root, q, d, [])
    n = bc.huelle_namen(s, "f")
    ok = "getpid" not in n and "Random" not in n and "PrintLn" in n
    print(("PASS" if ok else "FAIL"), "namen:", sorted(x for x in n if x))
    rc |= not ok
sys.exit(rc)
PY
