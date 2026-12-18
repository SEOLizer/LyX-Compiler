#!/usr/bin/env bash
# tests/pool_reste_3477_test.sh — #3477: Reste von `pool { }`.
# (1) Chunk-Cache: 100 000 Bloecke mit je einem StrNew machen keine 100 000 mmap
#     (gemessen an strace), und der wiederverwendete Chunk ist wieder genullt.
# (2) Faeden: pool in vier Faeden und in main gleichzeitig; jeder liest nur seine
#     Werte zurueck. Vorher brach AllocPoolBeginn mit Meldung ab.
# (3) `new` mit Konstruktor und virtueller Methode im pool: Werte stimmen, und
#     640 MB ueber 20 000 Bloecke laufen unter 300 MB.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

# (1) Jeder Block prueft, dass seine Stuecke genullt ankommen, und beschmutzt sie dann.
# Block mit zweitem Chunk (300 000 Byte) alle 1000 Runden: deckt das Nullen des ersten ab.
cat > "$TMP/cache.lyx" <<'EOF2'
import std.alloc;
fn main(): int64 {
  var i: int64 := 0; var dreck: int64 := 0; var s: int64 := 0;
  while (i < 100000) {
    pool {
      var p: int64 := alloc(200);
      dreck := dreck + peek64(p) + peek64(p + 192);
      poke64(p, 111); poke64(p + 192, 222);
      if (i % 1000 == 0) {
        var q: int64 := alloc(300000);
        dreck := dreck + peek64(q) + peek64(q + 299992);
        poke64(q, 1);
      }
      s := s + 1;
    }
    i := i + 1;
  }
  PrintLn(s); PrintLn(dreck);
  return 0;
}
EOF2
# (2) ThreadCreate mit Arbeiter: je Faden 2000 Bloecke, Muster = Fadennummer.
cat > "$TMP/faden.lyx" <<'EOF2'
import std.alloc;
import std.thread;
var g_fehler: int64 := 0;
var g_fertig: int64 := 0;
fn runde(id: int64) {
  var i: int64 := 0;
  while (i < 2000) {
    pool {
      var p: int64 := alloc(4096);
      var j: int64 := 0;
      while (j < 512) { if (peek64(p + j * 8) != 0) { atomic_fetch_add(@g_fehler, 1); } poke64(p + j * 8, id); j := j + 1; }
      pool { var q: int64 := alloc(300000); poke64(q, id); free(q, 300000); }
      var r: int64 := alloc(64);
      poke64(r, id);
      j := 0;
      while (j < 512) { if (peek64(p + j * 8) != id) { atomic_fetch_add(@g_fehler, 1); } j := j + 1; }
      free(p, 4096);
    }
    // ausserhalb des eigenen Blocks, waehrend andere Faeden Pools offen haben
    var h: int64 := alloc(64);
    poke64(h, id);
    if (peek64(h) != id) { atomic_fetch_add(@g_fehler, 1); }
    free(h, 64);
    i := i + 1;
  }
}
fn arbeiter(id: int64): int64 { runde(id); atomic_fetch_add(@g_fertig, 1); return 0; }
fn main(): int64 {
  pool {
    var o: int64 := alloc(64);
    poke64(o, 77);
    var t1: Thread := ThreadCreate(arbeiter as int64, 1);
    var t2: Thread := ThreadCreate(arbeiter as int64, 2);
    var t3: Thread := ThreadCreate(arbeiter as int64, 3);
    var t4: Thread := ThreadCreate(arbeiter as int64, 4);
    runde(9);
    ThreadJoin(t1); ThreadJoin(t2); ThreadJoin(t3); ThreadJoin(t4);
    if (peek64(o) != 77) { atomic_fetch_add(@g_fehler, 1); }
    // der vor dem ersten Faden geoeffnete Pool gehoert main auch danach noch
    if (AllocPoolStand() == 0) { atomic_fetch_add(@g_fehler, 1); }
  }
  if (AllocPoolStand() != 0) { atomic_fetch_add(@g_fehler, 1); }
  PrintLn(g_fertig); PrintLn(g_fehler);
  return 0;
}
EOF2
cat > "$TMP/ctor.lyx" <<'EOF2'
import std.alloc;
type B = class { v: int64; virtual fn W(): int64 { return 1; } };
type C = class extends B { x: int64; fn Create(v: int64) { self.x := v; self.v := v * 2; } override fn W(): int64 { return self.x + self.v; } };
fn main(): int64 {
  var i: int64 := 0; var s: int64 := 0;
  while (i < 20000) {
    pool { var j: int64 := 0; while (j < 1000) { var c: C := new C(j); var b: B := c; s := s + b.W(); j := j + 1; } }
    i := i + 1;
  }
  PrintLn(s);
  return 0;
}
EOF2

for t in x86 arm64 riscv64; do
  tg=""; w=""
  [ $t = arm64 ] && { tg=--target=arm64; w="$QEMU_ARM64"; }
  [ $t = riscv64 ] && { tg=--target=riscv64; w="$QEMU_RISCV64"; }
  for f in "cache|100000|0|" "faden|4|0|" "ctor|29970000000|"; do
    n="${f%%|*}"; soll="${f#*|}"
    if ! timeout 300 "$LYXC" --std-path="$ROOT" $tg "$TMP/$n.lyx" -o "$TMP/${n}_$t" >"$TMP/$n.log" 2>&1; then
      nok "$n [$t] uebersetzt nicht: $(tail -3 "$TMP/$n.log")"; continue
    fi
    # Threadstacks brauchen Adressraum; die Grenze gilt dem Konstruktorfall
    cap=unlimited; [ $n = ctor ] && [ $t = x86 ] && cap=300000
    aus="$( (ulimit -v $cap; timeout 300 $w "$TMP/${n}_$t") 2>&1 | tr '\n' '|')"
    [ "$aus" = "$soll" ] && ok "$n [$t]: [$aus]" || nok "$n [$t]: [$aus] statt [$soll]"
  done
done

if command -v strace >/dev/null 2>&1; then
  strace -f -e trace=mmap -o "$TMP/st" "$TMP/cache_x86" >/dev/null 2>&1
  n=$(grep -c 'mmap(' "$TMP/st")
  # 100 grosse Chunks plus Grundbedarf; ohne Cache waren es > 100 000
  [ "$n" -gt 0 ] && [ "$n" -lt 400 ] && ok "cache: $n mmap fuer 100 000 Bloecke" || nok "cache: $n mmap fuer 100 000 Bloecke (erwartet < 400)"
else
  nok "strace fehlt — Cache NICHT gemessen"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
