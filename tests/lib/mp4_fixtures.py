#!/usr/bin/env python3
"""Fixtures fuer tests/mp4_samples_4179_test.sh: Formen, die ffmpeg nicht oder
erst bei sehr grossen Dateien schreibt (co64, stz2, ctts Version 1, 64-Bit-Box).
Aufruf: mp4_fixtures.py <verzeichnis>. Schreibt *.mp4 und die Sollausgabe
*.expected, die hier aus denselben Zahlen gerechnet wird."""
import struct, sys

def box(t, *p):
    b = b"".join(p)
    return struct.pack(">I4s", 8 + len(b), t) + b

def full(t, ver, *p):
    return box(t, struct.pack(">B3x", ver), *p)

def table(t, rows, fmt, ver=0):
    return full(t, ver, struct.pack(">I", len(rows)),
                b"".join(struct.pack(">" + fmt, *r) for r in rows))

def descr(tag, b):
    return bytes([tag, 0x80, 0x80, len(b)]) + b          # Laenge in 3 Byte

ASC = bytes([0x12, 0x10])
AVCC = bytes([1, 66, 192, 30, 255, 225, 0, 0, 0])

def entry(kind):
    if kind == "vide":
        e = bytes(6) + struct.pack(">H", 1) + bytes(16) + struct.pack(">HH", 64, 48) + bytes(50)
        return box(b"avc1", e, box(b"avcC", AVCC))
    esds = descr(3, struct.pack(">HB", 1, 0) +
                 descr(4, bytes([0x40, 0x15]) + bytes(11) + descr(5, ASC)) + descr(6, b"\x02"))
    e = bytes(6) + struct.pack(">H", 1) + bytes(8) + struct.pack(">HHHHI", 2, 16, 0, 0, 44100 << 16)
    return box(b"mp4a", e, full(b"esds", 0, esds))

def rle(values):
    out = []
    for v in values:
        if out and out[-1][1] == v:
            out[-1][0] += 1
        else:
            out.append([1, v])
    return out

def build(tracks, wide=False, largemdat=False):
    """tracks: dict(kind, sizes, deltas, cts, keys, per_chunk, z2bits)"""
    ftyp = box(b"ftyp", b"isom", bytes(4), b"isom")
    total = sum(sum(t["sizes"]) for t in tracks)
    payload = bytes(i % 251 for i in range(total))
    if largemdat:
        mdat = struct.pack(">I4sQ", 1, b"mdat", 16 + total) + payload
    else:
        mdat = box(b"mdat", payload)
    pos = len(ftyp) + len(mdat) - total
    traks, lines = [], []
    for ti, t in enumerate(tracks):
        sizes, per = t["sizes"], t["per_chunk"]      # per: Proben je Chunk
        offs, chunks, smp, i = [], [], [], 0
        for n in per:
            chunks.append(pos)
            for _ in range(n):
                smp.append(pos)
                pos += sizes[i]
                i += 1
        assert i == len(sizes)
        stsc = []
        for c, n in enumerate(per):
            if not stsc or stsc[-1][1] != n:
                stsc.append((c + 1, n, 1))
        stbl = [full(b"stsd", 0, struct.pack(">I", 1), entry(t["kind"])),
                table(b"stts", rle(t["deltas"]), "II"),
                table(b"stsc", stsc, "III"),
                table(b"co64" if wide else b"stco", [(c,) for c in chunks], "Q" if wide else "I")]
        if t.get("cts"):
            stbl.append(table(b"ctts", rle(t["cts"]), "Ii", 1))
        if t.get("keys") is not None:
            stbl.append(table(b"stss", [(k,) for k in t["keys"]], "I"))
        bits = t.get("z2bits")
        if bits:
            if bits == 4:
                z = sizes + [0] * (len(sizes) % 2)
                raw = bytes(z[j] << 4 | z[j + 1] for j in range(0, len(z), 2))
            else:
                raw = b"".join(s.to_bytes(bits // 8, "big") for s in sizes)
            stbl.append(full(b"stz2", 0, struct.pack(">II", bits, len(sizes)), raw))
        elif len(set(sizes)) == 1:
            stbl.append(full(b"stsz", 0, struct.pack(">II", sizes[0], len(sizes))))
        else:
            stbl.append(full(b"stsz", 0, struct.pack(">II", 0, len(sizes)),
                             b"".join(struct.pack(">I", s) for s in sizes)))
        hdlr = t["kind"].encode()
        scale = 600 + ti
        traks.append(box(b"trak", box(b"mdia",
            full(b"mdhd", 0, struct.pack(">IIII", 0, 0, scale, sum(t["deltas"])), bytes(4)),
            full(b"hdlr", 0, bytes(4), hdlr, bytes(13)),
            box(b"minf", box(b"stbl", *stbl)))))
        cfg = AVCC if t["kind"] == "vide" else ASC
        h = 0
        for b in cfg:
            h = (h * 31 + b) & 0xFFFFFFFF
        meta = [64, 48, 0, 0, 0] if t["kind"] == "vide" else [0, 0, 2, 44100, 64]
        code = lambda s: int.from_bytes(s.encode(), "big")
        lines.append(" ".join(map(str, ["track", ti, code(t["kind"]),
                     code("avc1" if t["kind"] == "vide" else "mp4a"), scale] + meta + [len(cfg), h, len(sizes)])))
        dts, check = 0, 0
        for i, s in enumerate(sizes):
            pts = dts + (t["cts"][i] if t.get("cts") else 0)
            key = 1 if t.get("keys") is None or i + 1 in t["keys"] else 0
            lines.append(f"{ti} {smp[i]} {s} {dts} {pts} {key}")
            check = (check + smp[i] + pts) & 0xFFFFFFFF
            dts += t["deltas"][i]
        for word in ("end", "rewind"):
            lines.append(f"{word} {ti} 0 {len(sizes)} {check}")
    lines.append(f"open {len(tracks)} -3")
    moov = box(b"moov", *traks)
    return ftyp + mdat + moov, "\n".join(lines) + "\n"

video = dict(kind="vide", sizes=[9, 3, 4, 15, 1, 7, 2], deltas=[20, 20, 20, 25, 25, 20, 20],
             cts=[20, 40, -10, 0, 30, 0, 0], keys=[1, 5], per_chunk=[3, 3, 1])
audio = dict(kind="soun", sizes=[6, 6, 6, 6, 6], deltas=[1024] * 5, per_chunk=[2, 2, 1])
cases = {
    "plain": build([video, audio]),
    "co64": build([video, audio], wide=True, largemdat=True),
    "stz2_4": build([dict(video, z2bits=4)]),
    "stz2_8": build([dict(video, z2bits=8)]),
    "stz2_16": build([dict(video, z2bits=16, sizes=[300, 3, 4, 15, 1, 7, 2])]),
}
for name, (data, want) in cases.items():
    open(f"{sys.argv[1]}/{name}.mp4", "wb").write(data)
    open(f"{sys.argv[1]}/{name}.expected", "w").write(want)

# Ablehnungen: fragmentiert, verschluesselt, zweiter stsd-Eintrag
base = build([video])[0]
moov = base.index(b"moov") - 4
def grow(data, extra):
    n = struct.unpack(">I", data[moov:moov + 4])[0]
    return data[:moov] + struct.pack(">I", n + len(extra)) + data[moov + 4:] + extra
open(f"{sys.argv[1]}/frag.mp4", "wb").write(grow(base, box(b"mvex")))
open(f"{sys.argv[1]}/moof.mp4", "wb").write(base + box(b"moof"))
open(f"{sys.argv[1]}/encv.mp4", "wb").write(base.replace(b"avc1", b"encv"))
i = base.index(b"stsc") + 4 + 8 + 8
open(f"{sys.argv[1]}/desc2.mp4", "wb").write(base[:i] + struct.pack(">I", 2) + base[i + 4:])
