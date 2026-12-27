#!/usr/bin/env bash
# tests/cdc_capcheck_worker_4132_test.sh -- #4132: lyxc-capcheck kennt die
# Worker-Ausnahme (Elternprozess mit Proxy, dynamisch gebundener Worker).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v gcc >/dev/null 2>&1 || { echo "HINWEIS: gcc fehlt"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "HINWEIS: python3 fehlt"; exit 0; }
[ "$(uname -m)" = x86_64 ] || { echo "HINWEIS: nur x86-64"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
(cd "$ROOT" && ulimit -v 8000000 && timeout 600 "$LYXC" src/tools/capcheck/lyxc_capcheck.lyx -I . --std-path="$ROOT" -o "$TMP/capcheck" > "$TMP/log" 2>&1) \
  || { nok bau_pruefer "$(grep -a error "$TMP/log" | head -3)"; exit 1; }
cd "$TMP" || exit 1
ulimit -c 0
cat > foo.c <<'EOC'
long foo_add(long a, long b) { return a + b; }
EOC
gcc -shared -fPIC -o libfoo.so foo.c || exit 1
printf 'contract foo_add link=%s lib=libfoo.so sha256=%s abi=sysv64 params=2 owner=t effects=none\n' \
  "$TMP/libfoo.so" "$(sha256sum libfoo.so | cut -d' ' -f1)" > wtrust
cat > worker.lyx <<EOC
import std.worker;
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/libfoo.so";
@capabilities([fs.read])
fn main(): int64 {
  var buf: int64 := alloc(64);
  if (WorkerRecv(buf, 64) <= 0) { return 0; }
  poke64(buf, foo_add(40, 2)); WorkerSend(buf, 8);
  return 0;
}
EOC
cat > eltern.lyx <<EOC
import std.worker;
@capabilities([process.exec(path: "$TMP/worker"), io.fd, io.wait, process.signal, system.time, fs.read, fs.write])
fn main(): int64 {
  var h: int64 := WorkerStart("$TMP/worker"c);
  if (h <= 0) { return 1; }
  var a: int64 := alloc(8);
  if (WorkerCall(h, a, 1, a, 8, 5000) != 8) { return 2; }
  WorkerStop(h);
  if (peek64(a) != 42) { return 3; }
  return 0;
}
EOC
baue() { (ulimit -v 8000000; timeout 600 "$LYXC" "$1.lyx" --std-path="$ROOT" --capability-profile=strict --flow-trust="$2" --capability-report="$1.json" -o "$1" > "$1.log" 2>&1) || { nok "bau_$1" "$(grep -a 'error\|CDC' "$1.log" | head -3)"; exit 1; }; }
baue worker wtrust
H="$(sha256sum worker | cut -d' ' -f1)"
printf 'worker %s sha256=%s report=worker.json owner=w\n' "$TMP/worker" "$H" > etrust
baue eltern etrust
timeout 30 ./eltern > lauf.log 2>&1; RC=$?
if [ $RC = 0 ]; then ok lauf; else nok lauf "rc $RC $(head -3 lauf.log)"; fi

# pruefe NAME RC ERZEUGNIS BERICHT RICHTLINIE TEXT
pruefe() {
  printf '%b' "$5" > p.txt
  (ulimit -v 4000000; timeout 60 ./capcheck --artifact "$3" --report "$4" --policy p.txt --require-pass > aus 2>&1)
  local rc=$?
  if [ $rc = "$2" ] && grep -q -- "$6" aus; then ok "$1"; else nok "$1" "rc=$rc $(head -4 aus)"; fi
}
REST='io.fd\nio.wait\nprocess.signal\nsystem.time\nfs.read\nfs.write\n'
EX="process.exec $TMP/worker\n"
pruefe eltern_angenommen   0 eltern eltern.json "${EX}worker $TMP/worker sha256=$H\n$REST" ANGENOMMEN
pruefe eltern_ohne_worker  1 eltern eltern.json "$EX$REST" "vor der Installation des Filters"
pruefe worker_falscher_hash 1 eltern eltern.json "${EX}worker $TMP/worker sha256=$(sha256sum libfoo.so | cut -d' ' -f1)\n$REST" "Hash des Workers"
pruefe worker_ohne_exec    1 eltern eltern.json "worker $TMP/worker sha256=$H\n${EX}$REST" "ohne passende Zeile"
pruefe eltern_recht_fehlt  1 eltern eltern.json "${EX}worker $TMP/worker sha256=$H\nio.wait\nprocess.signal\nsystem.time\nfs.read\nfs.write\n" "der Filter erlaubt mehr"

W='fremdcode\nfs.read\nsystem.exit\nsystem.memory.heap\n'
pruefe worker_angenommen   0 worker worker.json "$W" ANGENOMMEN
pruefe worker_ohne_ausnahme 1 worker worker.json 'fs.read\nsystem.exit\nsystem.memory.heap\n' "dynamisch gebunden"
pruefe worker_recht_fehlt  1 worker worker.json 'fremdcode\nsystem.exit\nsystem.memory.heap\n' "der Filter erlaubt mehr"

# Faelschungen am Worker; der Hash im Bericht stimmt jeweils.
faelsche() {   # faelsche NAME python-Ausdruck
  python3 -I - "$1" "$2" <<'PY'
import sys, json, hashlib, struct
name, art = sys.argv[1], sys.argv[2]
d = bytearray(open("worker", "rb").read())
if art == "lader":
    alt = b"/lib64/ld-linux-x86-64.so.2"; d = d.replace(alt, b"/tmp64/ld-linux-x86-64.so.2", 1)
else:
    phoff = struct.unpack_from("<Q", d, 32)[0]; n = struct.unpack_from("<H", d, 56)[0]
    for i in range(n):
        t, _, off = struct.unpack_from("<IIQ", d, phoff + i * 56)
        if t == 2:
            while struct.unpack_from("<Q", d, off)[0]:
                tag = struct.unpack_from("<Q", d, off)[0]
                if art == "preinit" and tag == 32: struct.pack_into("<Q", d, off, 0x6000000d)
                if art == "init" and tag == 21: struct.pack_into("<Q", d, off, 25)
                off += 16
open(name, "wb").write(d)
b = json.load(open("worker.json")); b["subject"]["artifact_sha256"] = hashlib.sha256(d).hexdigest()
json.dump(b, open(name + ".json", "w"))
PY
}
faelsche ohnepre preinit; pruefe worker_ohne_preinit 1 ohnepre ohnepre.json "$W" "kein DT_PREINIT_ARRAY"
faelsche mitinit init;    pruefe worker_init_array   1 mitinit mitinit.json "$W" "unzulaessiger dynamischer Eintrag"
faelsche lader lader;     pruefe worker_fremder_lader 1 lader lader.json "$W" "fremder Programmlader"
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
