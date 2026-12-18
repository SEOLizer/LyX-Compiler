#!/usr/bin/env bash
# tests/pdf_grossbild_3440_test.sh — grosses Bild ueber 4 MB im PDF (#3440).
#
# 1200x1200 RGB Zufall: unkomprimierbar, die Ausgabe liegt ueber 4 MB. Vor dem Fix
# brach der Lauf mit rc 139 ab (Zlib-Schranke zu klein, Heap-Ueberlauf) bzw. schrieb
# ueber den festen 4-MB-Puffer. Geprueft wird die Wirkung: PdfSave meldet 0, der
# Bildstrom entpackt sich zu exakt den erzeugten Pixeln, die Xref zeigt auf Objekte.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/g.lyx" <<'EOL'
unit tests.pdf_grossbild_3440;
import std.alloc;
import std.io;
import std.pdf;

fn arg(argv: int64, i: int64): pchar { return peek64(argv + i * 8) as pchar; }

fn main(argc: int64, argv: int64): int64 {
  var w: int64 := 1200;
  var h: int64 := 1200;
  var n: int64 := w * h * 3;
  var raw: int64 := alloc(n);
  var i: int64 := 0;
  var s: int64 := 12345;
  while (i < n) {
    s := (s * 1103515245 + 12345) & 0x7FFFFFFF;
    poke8(raw + i, (s >> 8) & 0xFF);
    i := i + 1;
  }
  var doc: int64 := PdfNew();
  var page: int64 := PdfAddPage(doc, PDF_A4_W, PDF_A4_H);
  var idx: int64 := PdfAddImage(doc, raw, w, h, 3);
  PdfDrawImage(doc, page, idx, 10.0, 10.0, 500.0, 500.0);
  var rc: int64 := PdfSave(doc, arg(argv, 1));
  PrintStr("save="c); PrintInt(rc); PrintStrLn(""c);
  return 0;
}
EOL

PR="$TMP/pruef.py"
cat > "$PR" <<'EOP'
import re, sys, zlib
data = open(sys.argv[1], 'rb').read()
n = 1200 * 1200 * 3
s = 12345
raw = bytearray(n)
for i in range(n):
    s = (s * 1103515245 + 12345) & 0x7FFFFFFF
    raw[i] = (s >> 8) & 0xFF
m = re.search(rb'/Subtype /Image[^>]*?/Length (\d+)[^>]*>>\nstream\n', data, re.S)
if not m:
    print('KEIN Bildstrom'); sys.exit(1)
body = data[m.end():m.end() + int(m.group(1))]
print('BILD', 'gleich' if zlib.decompress(body) == bytes(raw) else 'ANDERS')
xr = int(re.search(rb'startxref\n(\d+)', data).group(1))
print('XREF', 'ok' if data[xr:xr + 4] == b'xref' else 'falsch')
offs = [int(x) for x in re.findall(rb'(\d{10}) \d{5} n', data)]
print('OBJ', 'ok' if offs and all(re.match(rb'\d+ 0 obj', data[o:o + 12]) for o in offs) else 'falsch')
EOP

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/g.lyx" -o "$TMP/g") >"$TMP/g.log" 2>&1; then
  ulimit -v 4000000
  timeout 120 "$TMP/g" "$TMP/gross.pdf" > "$TMP/out" 2>&1; lrc=$?
  if [ $lrc -ge 128 ]; then
    no "Lauf" "Absturz rc $lrc"
  else
    grep -qx "save=0" "$TMP/out" && ok "PdfSave meldet 0 bei 4,3 MB Bildstrom" || no "PdfSave" "$(tail -1 "$TMP/out")"
    py="$(python3 -I "$PR" "$TMP/gross.pdf" 2>&1)"
    echo "$py" | grep -qx "BILD gleich" && ok "Bildstrom entpackt sich zu den erzeugten 4320000 Byte" || no "Bildinhalt" "$py"
    echo "$py" | grep -qx "XREF ok" && echo "$py" | grep -qx "OBJ ok" && ok "Xref zeigt auf Objekte, startxref stimmt" || no "Xref" "$py"
  fi
else
  no "Uebersetzung" "$(grep -i error "$TMP/g.log" | head -1)"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
