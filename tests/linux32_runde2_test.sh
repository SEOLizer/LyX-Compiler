#!/usr/bin/env bash
# tests/linux32_runde2_test.sh — #3284 (Rest #2555): Zeit-Syscalls (futex, mq) auf
# time64, Atomics per cmpxchg8b/ldrexd, Vektor-Gate, Arena-Chunk je Ziel, und die
# zwei Vorbefunde (negatives int32-Feld auf x86-64, untypisiertes Literal-Print).
#
# Gemessen wird der WERT gegen x86-64 unter qemu-i386 und qemu-arm. Der Arena-Chunk
# wird als Konstante ausgegeben (Groesse je Ziel). Die Syscall-Liste der 32-Bit-
# Erzeugnisse wird unter qemu -strace erhoben und gegen eine Ausnahmeliste geprueft.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; SRC="$TMP/src"; mkdir -p "$SRC"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
QEMU_I386="$(command -v qemu-i386 || true)"; QEMU_ARM="$(command -v qemu-arm || true)"
if [ -z "$QEMU_I386" ] || [ -z "$QEMU_ARM" ]; then nok "qemu-i386 und qemu-arm muessen installiert sein"; echo "$PASS PASS / $FAIL FAIL"; exit 1; fi

bau() {  # bau <quelle> <ausgabe> [ziel]; Meldungen in $TMP/err
  local src="$1" out="$2" tgt="${3:-}"
  if [ -n "$tgt" ]; then
    ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tgt" "$src" -o "$out" ) >"$TMP/err" 2>&1; return $?
  fi
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$src" -o "$out" ) >"$TMP/err" 2>&1; return $?
}

cat > "$SRC/zeit.lyx" <<'LYXEOF'
var gbuf: [8]int64;
fn main(): int64 {
  var wa: int64 := (@gbuf + 3) & (0 - 4);
  var r1: int64 := sys_futex(wa, 1, 1, 0, 0, 0);
  var r2: int64 := sys_futex(wa, 0, 5, 0, 0, 0);
  var r3: int64 := sys_mq_timedsend(0 - 1, 0, 0, 0, 0);
  var r4: int64 := sys_mq_timedreceive(0 - 1, 0, 0, 0, 0);
  PrintLn(r1); PrintLn(r2); PrintLn(r3); PrintLn(r4);
  return 0;
}
LYXEOF

cat > "$SRC/atom.lyx" <<'LYXEOF'
var cell: [2]int64;
fn main(): int64 {
  var p: int64 := (@cell + 7) & (0 - 8);
  poke64(p, 500);
  var a: int64 := atomic_fetch_add(p, 5);
  var b: int64 := atomic_load(p);
  var c: int64 := atomic_cas(p, 5, 9);
  var c2: int64 := atomic_cas(p, 505, 4294967296 + 9);
  var s: int64 := atomic_store(p, 11);
  var d: int64 := atomic_load(p);
  var e: int64 := atomic_fetch_add(p, 4294967296 * 3);
  var f: int64 := atomic_load(p);
  PrintLn(a); PrintLn(b); PrintLn(c); PrintLn(c2); PrintLn(s); PrintLn(d); PrintLn(e); PrintLn(f);
  return 0;
}
LYXEOF

# Vorbefund 1: inline [3]int32-Feld mit negativem Wert (x86-64 las 4294967219).
# Vorbefund 2: untypisiertes Array-Literal-Local, Print eines Elements (auf 32 Bit abgewiesen).
cat > "$SRC/vor.lyx" <<'LYXEOF'
import src.std.io;
pub type Huelle = class {
  p: [3]pchar;
  r: [3]int32;
  tag: int64;
}
fn main(): int64 {
  var h: Huelle := new Huelle();
  h.r[1] := 0 - 77;
  PrintLn(h.r[1]);
  var b := [100, 200, 300];
  PrintLn(b[2]);
  return 0;
}
LYXEOF

cat > "$SRC/arena.lyx" <<'LYXEOF'
fn main(): int64 { PrintLn(TARGET_ARENA_CHUNK); return 0; }
LYXEOF

# Vektor-Gate: parallel Array auf 32 Bit laut abweisen (ohne Binaerdatei).
cat > "$SRC/vec.lyx" <<'LYXEOF'
fn main(): int64 {
  var a: parallel Array<int32> = parallel Array<int32>(7);
  var b: parallel Array<int32> = parallel Array<int32>(7);
  var c: parallel Array<int32> = a + b;
  var r: int64 := c[0];
  PrintLn(r);
  return 0;
}
LYXEOF

# Ausgabe gleich x86-64 auf beiden 32-Bit-Zielen.
pruef_gleich() {  # pruef_gleich <name> <quelle>
  local n="$1" f="$2"
  if ! bau "$f" "$TMP/$n.64"; then nok "$n: x86-64 uebersetzt nicht: $(head -1 "$TMP/err")"; return; fi
  "$TMP/$n.64" > "$TMP/$n.64.out" 2>/dev/null; local rc64=$?
  for paar in "i386:linux-i386:$QEMU_I386" "arm32:linux-arm32:$QEMU_ARM"; do
    IFS=: read -r tag tgt run <<<"$paar"
    if ! bau "$f" "$TMP/$n.$tag" "$tgt"; then nok "$n $tag: uebersetzt nicht: $(head -1 "$TMP/err")"; continue; fi
    "$run" "$TMP/$n.$tag" > "$TMP/$n.$tag.out" 2>/dev/null; local rc=$?
    if cmp -s "$TMP/$n.64.out" "$TMP/$n.$tag.out" && [ "$rc" = "$rc64" ]; then
      ok "$n $tag: Ausgabe und rc gleich x86-64 ($(wc -l < "$TMP/$n.64.out") Zeilen)"
    else
      nok "$n $tag: Abweichung (rc $rc gegen $rc64)"; diff "$TMP/$n.64.out" "$TMP/$n.$tag.out" | head -10
    fi
  done
}

pruef_gleich zeit "$SRC/zeit.lyx"
pruef_gleich atom "$SRC/atom.lyx"
pruef_gleich vor "$SRC/vor.lyx"

# Arena-Chunk: der Wert je Ziel (Ausgabe von arena.lyx).
for paar in "x86-64::" "i386:linux-i386:$QEMU_I386" "arm32:linux-arm32:$QEMU_ARM"; do
  IFS=: read -r tag tgt run <<<"$paar"
  bau "$SRC/arena.lyx" "$TMP/ch.$tag" "$tgt" >/dev/null 2>&1
  if [ -n "${run:-}" ]; then got="$("$run" "$TMP/ch.$tag" 2>/dev/null | tail -1)"; else got="$("$TMP/ch.$tag" 2>/dev/null | tail -1)"; fi
  want=16777216; [ "$tag" = "x86-64" ] && want=268435456
  if [ "$got" = "$want" ]; then ok "Arena-Chunk $tag = $want"; else nok "Arena-Chunk $tag: $got statt $want"; fi
done

# Vektor-Gate laut und benannt auf 32 Bit; keine Binaerdatei.
for tgt in linux-i386 linux-arm32; do
  rm -f "$TMP/vec.$tgt"
  if bau "$SRC/vec.lyx" "$TMP/vec.$tgt" "$tgt"; then nok "$tgt: parallel Array uebersetzt (Gate offen)";
  elif grep -q "parallel Array (SIMD) ist auf 32-Bit-Linux" "$TMP/err" && [ ! -e "$TMP/vec.$tgt" ]; then ok "$tgt: parallel Array laut abgewiesen";
  else nok "$tgt: Gate-Meldung fehlt: $(head -1 "$TMP/err")"; fi
done

# Syscall-Erhebung der 32-Bit-Erzeugnisse unter qemu -strace, gegen Ausnahmeliste.
# Erlaubt: exit (Programmende), write (Ausgabe), getrandom (Canary), mmap2 (Arena),
# futex_time64 (sys_futex), mq_timedsend/receive (Zeit-Builtins), clock_gettime64.
# Nicht erlaubt: alles andere -- ein neues Ziel-Syscall muss hier begruendet werden.
ERLAUBT="exit exit_group write getrandom mmap2 futex_time64 mq_timedsend_time64 mq_timedreceive_time64 clock_gettime64"
for paar in "i386:linux-i386:$QEMU_I386" "arm32:linux-arm32:$QEMU_ARM"; do
  IFS=: read -r tag tgt run <<<"$paar"
  bau "$SRC/atom.lyx" "$TMP/sc.$tag" "$tgt" >/dev/null 2>&1
  names="$("$run" -strace "$TMP/sc.$tag" 2>&1 | sed 's/^[0-9]* //' | grep -o '^[a-z_0-9]*(' | tr -d '(' | sort -u)"
  bad=""
  for n in $names; do case " $ERLAUBT " in *" $n "*) ;; *) bad="$bad $n";; esac; done
  if [ -z "$bad" ] && [ -n "$names" ]; then ok "Syscalls $tag: $(echo $names | tr '\n' ' ')im Rahmen der Ausnahmeliste"; else nok "Syscalls $tag: nicht erlaubt:$bad (erhoben: $names)"; fi
done

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
