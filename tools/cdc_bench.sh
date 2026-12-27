#!/usr/bin/env bash
# tools/cdc_bench.sh -- #3683: Baseline der Capability-Driven Compilation am Pilot std.fs.
#
#   tools/cdc_bench.sh [-n LAEUFE] [-c COMPILER]
#
# Drei Builds derselben Quelle: legacy, legacy+gc, strict+gc. Je Build: Groesse des
# ausfuehrbaren Segments, Uebersetzungszeit, Spitzen-RAM, Laufzeit (je Median),
# dazu Rechteumfang und Abdeckung aus dem Bericht. Nur Werte eines Laufs vergleichen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
N=10; LYXC="$ROOT/lyxc"
while getopts "n:c:" o; do
  case $o in n) N=$OPTARG ;; c) LYXC=$(readlink -f "$OPTARG") ;; *) exit 2 ;; esac
done
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/in"; head -c 4096 /dev/zero | tr '\0' x > "$TMP/in/a"
cat > "$TMP/pilot.lyx" <<LYX
@capabilities([fs.read(path: "$TMP/in")])
import std.fs;
import std.io;
fn unbenutzt() { var b: int64 := alloc(8); WriteFile("neu"c, b as pchar, 1); }
fn main(): int64 {
  var b: int64 := alloc(4100);
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 20000) { s := s + ReadFile("$TMP/in/a"c, b as pchar, 4096); i := i + 1; }
  PrintInt(s);
  return 0;
}
LYX
echo "Compiler: $("$LYXC" --version 2>&1 | head -1)"
echo "Kernel: $(uname -r) $(uname -m)"
echo "CPU: $(LC_ALL=C lscpu | sed -n 's/^Model name: *//p'), $(nproc) Threads"
echo "Laeufe: $N"
python3 -I - "$TMP" "$LYXC" "$ROOT" "$N" <<'PY'
import json, os, re, statistics, struct, subprocess, sys, time
tmp, lyxc, root, n = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])

def lauf(argv):
    """(Millisekunden, Spitzen-RSS in KiB, Ausgabe)"""
    r, w = os.pipe()
    t = time.perf_counter()
    pid = os.fork()
    if pid == 0:
        os.dup2(w, 1); os.dup2(w, 2); os.close(r); os.chdir(tmp)
        os.execv(argv[0], argv)
    os.close(w)
    aus = os.fdopen(r, "rb").read()
    _, st, ru = os.wait4(pid, 0)
    ms = (time.perf_counter() - t) * 1000
    if st != 0:
        sys.exit("FEHLER: %s: %s" % (argv, aus[-500:]))
    return ms, ru.ru_maxrss, aus.decode(errors="replace")

def exec_bytes(f):
    d = open(f, "rb").read()
    off, = struct.unpack_from("<Q", d, 32)
    size, num = struct.unpack_from("<HH", d, 54)
    ph = [struct.unpack_from("<IIQQQQ", d, off + i * size) for i in range(num)]
    return sum(p[5] for p in ph if p[0] == 1 and p[1] & 1), len(d)

strict = ["--capability-profile=strict", "--gc-functions", "--capability-report=caps.json"]
for name, opt in (("legacy", []), ("legacy+gc", ["--gc-functions"]), ("strict+gc", strict)):
    argv = [lyxc, "pilot.lyx", "-I", ".", "--std-path=" + root, "-o", "p"] + opt
    bau = [lauf(argv) for _ in range(n)]
    run = [lauf([tmp + "/p"])[0] for _ in range(n)]
    code, datei = exec_bytes(tmp + "/p")
    print("\n[%s]" % name)
    print("ausfuehrbares Segment: %d Byte (Datei %d Byte)" % (code, datei))
    print("Uebersetzungszeit: %.0f ms" % statistics.median(b[0] for b in bau))
    print("Spitzen-RAM Compiler: %d KiB" % statistics.median(b[1] for b in bau))
    print("Laufzeit: %.1f ms" % statistics.median(run))
    m = re.search(r"gc-functions: (\d+) Funktionen erfasst, (\d+)", bau[-1][2])
    if m:
        print("Funktionen: %s erfasst, %s unerreichbar" % m.groups())
    if name.startswith("strict"):
        c = [o for o in json.load(open(tmp + "/caps.json"))["obligations"] if o["kind"] == "capability"][0]["capability"]
        print("Rechte: deklariert %s, benoetigt %s" % (c["declared"], c["required"]))
        print("Abdeckung: unbekannte Ziele %d, angenommene extern %d, unlesbare Aufrufstellen %d, Ergebnis %s"
              % (len(c["unknown_targets"]), len(c["assumed"]), c["static_check"]["finished_code"]["unreadable"], c["result"]))
PY
