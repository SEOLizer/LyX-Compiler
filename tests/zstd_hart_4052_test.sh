#!/usr/bin/env bash
# #4052: ZstdDecompress verlangt, dass die Huffman- und der Sequenzenstrom genau
# verbraucht werden (RFC 8878), und liest einen FSE-Kopf nicht ueber den Block
# hinaus. Die Vektoren sind gekippte Bits in `zstd --no-check`-Frames, die der
# alte Dekoder mit Muell als Erfolg nahm und auch die zstd-CLI 1.5.7 ablehnt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP" <<'PY'
import sys
d = sys.argv[1]
def schreib(n, b): open(f"{d}/{n}", "wb").write(bytes(b))
for name, bit, h in [
  ("seq_text1", 612, "28b52ffd0048ad060032061011c015dac685dddd78b44424360060c1c101ac6208929977a78aa18a41c84c32937ee74ee93d3a99e9ce2b11101830b05782afb873af04c9cce01bac6208be173e202002829842dea40970ce709d018e700042e28464a581066d58a04085015933c8c3014da8cf404d02f872809c00917138ddc7182640287a0165068f0c6addc42a489e43c2804b3994cb35bde3ad02b033b87d3076e4dcc065a89ea1da803003221cc094b94a40261962c10b10ec116abd8167323603d43d286c1390410405361c161bd8171016191fd1af0ce2be202b63"),
  ("seq_text19", 735, "28b52ffd006825050062440c10c0a703c6639bc8159408e10f005801e375ef5ade796341dea5baf7cd6b440a8a63ae61415ea33a834575a9c6a840753335a8c1da71aedf012002821083ea0111cc6104d2404c8314140722e2f1335070497338164fb1568b551a0e7d7fa0c947a1a68880c865cdd27131e496f01ef5a207cd4a81c18649eeb80ae3a2100fc30f780d858408d35cade7a39657234a28908fd40d14d90201e3afc827ce90002855"),
  ("huff_big19", 214, "28b52ffd0068d5080092830a0ed0e7655397b66622b91f035081e36d7bdfef5ff7961413c7b8af33837389e73a621923710c8613cf017ba841e71486bd03204480102a3b0f112808c68044801151536ab81ba94d74bb70c85316aafbddf79940383d4696a6a6f6d8c744849f847c92d4075c8da4b26dfe96da00e52d0b5c9743231285a80924379b4d98affe3603094ea5775eb63f07c001eb1582e08decc352704325257a14f834ce3a6d818dbef824cda61b7b536d205bd92684ef3a13440820d13699d8bc9441271f0e502dc34967ae1dd9ce868f210ee8ecebf99428ceae6a4c09348244506dd35964c2563b00ca69aa2d015fa40373c464bc6b4c2b81758bb73b63b498a3532c5f4952960ee262cf1061cd8e486277310ece9bae4479b00256fe"),
  ("huff_skew19", 188, "28b52ffd00680d040006591f08e0190e7b37e850411a001d001c00ab0f06c81b9c530697d83f73622e14e71ae39e2718ddae2a2d1ba1128fd126ba5b3462f5a82d8a85c003609b353f9229852d224d701006a7c7b45fce179918205e48c49e59b0e244c4b5fd9024cc0f6854157070541ceda5a232f7241e1f070cab5c783a8ac262035e7c60492f0200"),
]:
    m = bytearray.fromhex(h)
    schreib(name + ".gut", m)
    m[bit // 8] ^= 1 << (bit % 8)
    schreib(name + ".kaputt", m)
    if name == "huff_skew19":   # Sequenzenzahl im letzten Byte 0 -> 0x80 (abgeschnitten)
        r = bytearray.fromhex(h); r[137] ^= 128; schreib("seqzahl.kaputt", r)
    if name == "seq_text1":   # reserviertes Bit im Modusbyte der Sequenzen
        r = bytearray.fromhex(h); r[77] ^= 2; schreib("modus.kaputt", r)
kopf = bytes.fromhex("28b52ffd0000")
def block(p): return kopf + (1 | 2 << 1 | len(p) << 3).to_bytes(3, "little") + bytes(p)
# keine Literale, 1 Sequenz, drei FSE-Tabellen -- und dann ist der Block zu Ende
schreib("fse_seq.kaputt", block([0x00, 0x01, 0xAA]))
# komprimierte Literale, FSE-Gewichtskopf nennt 127 Byte, der Block hat keines
schreib("fse_gew.kaputt", block([0x42, 0x40, 0x00, 0x7F]))
PY

cat > "$TMP/t.lyx" <<'LYXEOF'
import std.zstd;
import std.alloc;
import std.io;
// Die Eingabe endet genau am Seitenende, dahinter ist nichts abgebildet.
fn main(argc: int64, argv: pchar): int64 {
  var seite: int64 := mmap(0, 131072, 3, 34, -1, 0);
  mmap(seite + 65536, 65536, 0, 50, -1, 0);   // PROT_NONE; munmap liesse alloc die Luecke fuellen
  var tmp: int64 := alloc(65536);
  var fd: int64 := open(ArgvGet(argv, 1), 0, 0);
  var n: int64 := read(fd, tmp, 65536);
  close(fd);
  var ein: int64 := seite + 65536 - n;
  var i: int64 := 0;
  while (i < n) { poke8(ein + i, peek8(tmp + i)); i += 1; }
  var aus: int64 := alloc(262144);
  if (ZstdDecompress(ein, n, aus, 262144) < 0) { PrintLn("abgewiesen"); return 0; }
  PrintLn("angenommen");
  return 0;
}
LYXEOF
"$LYXC" "$TMP/t.lyx" --std-path="$ROOT" -o "$TMP/t" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
FEHLER=0
for f in "$TMP"/*.gut "$TMP"/*.kaputt; do
  soll=abgewiesen; case "$f" in *.gut) soll=angenommen ;; esac
  ist="$(ulimit -v 3000000; timeout 30 "$TMP/t" "$f")"; rc=$?
  if [ "$rc" = 0 ] && [ "$ist" = "$soll" ]; then echo "PASS $(basename "$f")"
  else echo "FAIL $(basename "$f"): rc=$rc '$ist' statt '$soll'"; FEHLER=1; fi
done
exit $FEHLER
