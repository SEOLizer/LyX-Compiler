#!/usr/bin/env bash
# tests/zlib_dekompression_test.sh — std.zlib gegen einen FREMDEN Kodierer.
#
# Gueltige Stroeme: bytegenau. Kaputte Stroeme: was python3-zlib ablehnt, muss
# std.zlib ablehnen -- ohne Absturz und ohne Haenger. Zu kleiner Puffer: -2.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
python3 -c "import zlib" 2>/dev/null || { echo "SKIP: python3 zlib nicht vorhanden"; exit 0; }
"$LYXC" --std-path="$ROOT" "$ROOT/tests/lib/zlib_treiber.lyx" -o "$TMP/treiber" >"$TMP/bau.log" 2>&1 || {
  cat "$TMP/bau.log"; echo "FAIL: Treiber uebersetzt nicht"; exit 1; }
ulimit -v 2000000; ulimit -c 0

# Speicher: jeder Aufruf gibt seine Tabellen zurueck (vorher ~10 KB je Aufruf).
"$LYXC" --std-path="$ROOT" "$ROOT/tests/lib/zlib_leck.lyx" -o "$TMP/leck" >"$TMP/bau.log" 2>&1 || {
  cat "$TMP/bau.log"; echo "FAIL: Speicherprobe uebersetzt nicht"; exit 1; }
seiten="$(timeout 120 "$TMP/leck" | awk '{print $1}' | tr '\n' ' ')" || { echo "FAIL: Speicherprobe bricht ab"; exit 1; }
read -r s1 s2 s3 <<<"$seiten"
if [ -z "$s3" ] || [ "$s3" -gt "$s1" ]; then echo "FAIL leck: Seiten je 1000 Aufrufe: $seiten"; exit 1; fi

python3 -I - "$TMP" <<'PY'
import os, random, subprocess, sys, zlib
tmp = sys.argv[1]; random.seed(1951)
bad = {}; faelle = 0

def lauf(fmt, strom, groesse):
    if frei: fmt = fmt.capitalize()
    p = f"{tmp}/s"; open(p, "wb").write(strom)
    if os.path.exists(p + ".out"): os.remove(p + ".out")
    try:
        r = subprocess.run([f"{tmp}/treiber", fmt, "1", str(groesse), p], capture_output=True, timeout=20)
    except subprocess.TimeoutExpired:
        return "haengt", b""
    if r.returncode != 0: return f"rc={r.returncode}", b""
    n = int(r.stdout.split()[1])
    return n, open(p + ".out", "rb").read() if n >= 0 else b""

def melde(art, text):
    bad.setdefault(art, []).append(text)

def kodiere(daten, stufe, strategie, fmt):
    c = zlib.compressobj(stufe, zlib.DEFLATED, 15 if fmt == "zlib" else -15, 8, strategie)
    return c.compress(daten) + c.flush()

frei = False
wort = b"Lyx ist eine Systemsprache. "
daten = {"leer": b"", "eins": b"x", "kurz": wort, "lauf": b"a" * 70000,
         "text": wort * 6000, "zufall": random.randbytes(70000),
         "gemischt": b"".join(random.choice([wort, random.randbytes(40), b"\0" * 300]) for _ in range(900))}
def alles():
    global faelle
    for name, d in daten.items():
        for stufe in (0, 1, 6, 9):
            for strat in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FIXED, zlib.Z_HUFFMAN_ONLY, zlib.Z_RLE):
                for fmt in ("zlib", "raw"):
                    faelle += 1
                    n, aus = lauf(fmt, kodiere(d, stufe, strat, fmt), len(d))
                    if n != len(d) or aus != d: melde("gueltig", f"{name} {fmt} stufe={stufe} strat={strat}: {n}")

    # Zu kleiner Puffer -> -2, auch bei Platz 0.
    for name in ("kurz", "text", "zufall"):
        d = daten[name]
        for platz in (0, 1, len(d) - 1):
            for fmt in ("zlib", "raw"):
                faelle += 1
                n, _ = lauf(fmt, kodiere(d, 6, 0, fmt), platz)
                if n != -2: melde("puffer", f"{name} {fmt} platz={platz}: {n}")

    def pruefe_kaputt(art, fmt, strom):
        global faelle
        faelle += 1
        o = zlib.decompressobj(15 if fmt == "zlib" else -15)
        try:
            soll = o.decompress(strom, 1 << 20); gilt = o.eof
        except zlib.error:
            soll, gilt = b"", False
        n, aus = lauf(fmt, strom, 1 << 20)
        if isinstance(n, str): melde(art + "-absturz", f"{fmt} {n} {strom[:24].hex()}")
        elif not gilt and n >= 0:
            try: zlib.decompress(strom, 15 if fmt == "zlib" else -15); grund = "?"
            except zlib.error as e: grund = str(e)
            melde(art + "-angenommen", f"{fmt} n={n} len={len(strom)} {grund}")
        elif gilt and (n < 0 or aus != soll): melde(art + "-abgelehnt", f"{fmt} n={n} {strom[:24].hex()}")

    basis = {f: [kodiere(daten[k], s, t, f) for k, s, t in
                 (("kurz", 6, 0), ("text", 9, 0), ("zufall", 0, 0), ("gemischt", 6, 0), ("text", 6, zlib.Z_FIXED))]
             for f in ("zlib", "raw")}
    for fmt, stroeme in basis.items():
        for s in stroeme:
            for ende in sorted({0, 1, 2, 3, len(s) // 2} | {len(s) - k for k in (1, 2, 4, 5, 8)}):
                if ende == 0 and fmt == "zlib": continue   # leere Eingabe: Vertrag der API ist 0
                pruefe_kaputt("gekuerzt", fmt, s[:ende])
            for _ in range(120):
                k = bytearray(s); i = random.randrange(min(len(k), 200))
                k[i] ^= 1 << random.randrange(8)
                pruefe_kaputt("bitfehler", fmt, bytes(k))
        s = stroeme[0]
        if fmt == "zlib":
            pruefe_kaputt("adler", fmt, s[:-1] + bytes([s[-1] ^ 1]))
    for _ in range(300):
        pruefe_kaputt("muell", "raw", random.randbytes(random.randrange(1, 200)))
    # dynamischer Blockkopf mit Extremwerten (HLIT=288, HDIST=32)
    for _ in range(200):
        pruefe_kaputt("kopf", "raw", bytes([0b11111101, random.choice([0x1f, 0xff])]) + random.randbytes(120))

def fest():
    # NLEN: ein gekipptes Bit im Laengen-Komplement eines stored-Blocks
    k = bytearray(kodiere(b"abc", 0, 0, "raw")); k[3] ^= 1
    # HLIT=287 bzw. HDIST=31: sonst gueltiger dynamischer Block (RFC 1951: max. 286/30)
    def kopf(hlit, hdist):
        bits = []
        def feld(v, n): bits.extend((v >> i) & 1 for i in range(n))        # LSB zuerst
        def code(v, n): bits.extend((v >> i) & 1 for i in reversed(range(n)))  # MSB zuerst
        feld(1, 1); feld(2, 2); feld(hlit - 257, 5); feld(hdist - 1, 5); feld(15, 4)
        for sym in (16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15): feld(0 if sym > 15 else 4, 3)
        for i in range(hlit): code(1 if i in (97, 256) else 0, 4)
        for i in range(hdist): code(0, 4)
        code(0, 1); code(1, 1)                                             # "a", Blockende
        return bytes(sum(b << j for j, b in enumerate(bits[i:i+8])) for i in range(0, len(bits), 8))
    for name, strom, soll in (("nlen", bytes(k), -1), ("hlit", kopf(287, 1), -1),
                              ("hdist", kopf(257, 31), -1), ("kopf-gueltig", kopf(286, 30), 1)):
        global faelle
        faelle += 1
        n, _ = lauf("raw", strom, 100)
        if n != soll: melde(name, f"n={n} soll={soll}")

alles(); fest()
# Derselbe Satz ueber std.inflate -- die beiden muessen uebereinstimmen.
frei = True; random.seed(1954)
bad_zlib, bad = bad, {}
alles(); fest()
bad = {**bad_zlib, **{"std.inflate " + k: v for k, v in bad.items()}}
for g in sorted({t.split("len=")[1].split(" ",1)[1] for a,l in bad.items() if a.endswith("angenommen") for t in l}): print("Grund:", g)
for art, l in sorted(bad.items()):
    print(f"FAIL {art}: {len(l)} Faelle, z. B. {l[0]}")
print(f"Ergebnis: {faelle - sum(map(len, bad.values()))} PASS, {sum(map(len, bad.values()))} FAIL")
sys.exit(1 if bad else 0)
PY
