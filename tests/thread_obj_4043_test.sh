#!/usr/bin/env bash
# #4043 -- std.thread im Objekt (--emit=obj).
#   * x86-64: `extern fn` bekam weder Symbol noch Relokation (SIGSEGV beim ersten
#     Aufruf); std.thread blieb beim clone-Weg neben der libc.
#   * arm64/x86-64: das Objekt definierte malloc/free/pthread_* global und fing
#     damit die Bindungen an die libc (und die libc selbst) ab.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. tests/lib/qemu.sh

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

# libc-Heap aus zwei Threads; TLS je Thread ueber errno der libc unnoetig
cat > "$TMP/churn.lyx" <<'LYX'
import std.thread;
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so.6";
var bad: int64 := 0;
fn churn(tag: int64): int64 {
  var i: int64 := 0;
  while (i < 200000) {
    var p: int64 := malloc(48);
    poke64(p + 16, tag);
    poke64(p + 24, i);
    if (peek64(p + 16) != tag || peek64(p + 24) != i) { var u: int64 := atomic_fetch_add(@bad, 1); }
    free(p);
    i := i + 1;
  }
  return 0;
}
pub fn lyx_lauf(): int64 {
  var t: Thread := ThreadCreate(churn as int64, 2);
  if (t.handle == 0) { return 1000000; }
  var r: int64 := churn(1);
  ThreadJoin(t);
  return bad;
}
fn main(): int64 { return 0; }
LYX
# Bindung gegen gleichnamige Lyx-Funktion einer Unit: es gilt die Bibliothek
mkdir -p "$TMP/q"
printf 'unit q.u;\npub fn labs(x: int64): int64 { return 1000 + x; }\n' > "$TMP/q/u.lyx"
printf 'import q.u;\n@cap(system.unsafe.format_string)\nextern fn labs(x: int64): int64 link "libc.so.6";\npub fn lyx_lauf(): int64 { return labs(0-7); }\nfn main(): int64 { return 0; }\n' > "$TMP/kol.lyx"
# Lyx-free (o.u) und libc-free (o.v) im selben Objekt, beide Importreihenfolgen
mkdir -p "$TMP/o"
printf 'unit o.u;\nimport std.alloc;\npub fn G(): int64 { var p: int64 := alloc(64); free(p, 64); var r: int64 := alloc(64); if (r != p) { return 7; } return 1; }\n' > "$TMP/o/u.lyx"
printf 'unit o.v;\n@cap(system.unsafe.format_string)\nextern fn free(p: int64): void link "libc.so.6";\n@cap(system.unsafe.format_string)\nextern fn malloc(n: int64): int64 link "libc.so.6";\npub fn H(): int64 { var p: int64 := malloc(32); free(p); var r: int64 := malloc(32); if (r != p) { return 9; } return 2; }\n' > "$TMP/o/v.lyx"
printf 'import o.u;\nimport o.v;\npub fn lyx_lauf(): int64 { return G() * 10 + H(); }\nfn main(): int64 { return 0; }\n' > "$TMP/ord_u.lyx"
printf 'import o.v;\nimport o.u;\npub fn lyx_lauf(): int64 { return G() * 10 + H(); }\nfn main(): int64 { return 0; }\n' > "$TMP/ord_v.lyx"
# Gegenseite: ohne Bindung bleibt das Objekt ohne libc bindbar (clone-Weg)
cat > "$TMP/frei.lyx" <<'LYX'
import std.thread;
var s: int64 := 0;
fn w(a: int64): int64 { var u: int64 := atomic_fetch_add(@s, a); return 0; }
fn main(): int64 {
  var t: Thread := ThreadCreate(w as int64, 7);
  if (t.handle == 0) { return 1; }
  ThreadJoin(t);
  PrintStr("s="); PrintInt(s); PrintLn("");
  return 0;
}
LYX
printf '#include <stdio.h>\nlong lyx_lauf(void);\nint main(){printf("corrupted=%%ld\\n",lyx_lauf());return 0;}\n' > "$TMP/h.c"

for ziel in x86_64 arm64; do
  if [ "$ziel" = x86_64 ]; then z=""; pre=""; q=""
  else
    z="--target=arm64"; pre="aarch64-linux-gnu-"
    [ -n "$QEMU_ARM64" ] && command -v ${pre}gcc >/dev/null || { echo "SKIP $ziel"; continue; }
    q="$QEMU_ARM64 -L /usr/aarch64-linux-gnu"
  fi
  command -v ${pre}gcc >/dev/null || { echo "SKIP $ziel (gcc fehlt)"; continue; }
  if "$LYXC" --std-path=. $z --emit=obj "$TMP/churn.lyx" -o "$TMP/c.o" > "$TMP/c.log" 2>&1; then
    u=$(${pre}nm -u "$TMP/c.o" | awk '{print $2}' | sort | tr '\n' ' ')
    case "$u" in *"free malloc"*pthread_create*) ok "$ziel: malloc/free/pthread_create offen" ;;
      *) nok "$ziel: offene Symbole: $u" ;; esac
    # main/_start bringt der C-Wirt mit
    ${pre}objcopy --localize-symbol=_start --localize-symbol=main "$TMP/c.o" "$TMP/l.o"
    for s in "" -static; do
      if ${pre}gcc $s "$TMP/h.c" "$TMP/l.o" -o "$TMP/c$s" > "$TMP/ld.log" 2>&1; then
        ist=$(timeout 200 $q "$TMP/c$s" 2>&1)
        [ "$ist" = corrupted=0 ] && ok "$ziel gcc $s: corrupted=0" || nok "$ziel gcc $s: rc/Ausgabe '$ist'"
      else nok "$ziel gcc $s bindet nicht: $(grep -m2 . "$TMP/ld.log")"; fi
    done
  else nok "$ziel churn uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; fi
  if "$LYXC" --std-path=. -I"$TMP" $z --emit=obj "$TMP/kol.lyx" -o "$TMP/k.o" > "$TMP/k.log" 2>&1; then
    ${pre}objcopy --localize-symbol=_start --localize-symbol=main "$TMP/k.o" "$TMP/kl.o"
    ${pre}gcc "$TMP/h.c" "$TMP/kl.o" -o "$TMP/k" > "$TMP/ld.log" 2>&1
    ist=$(timeout 60 $q "$TMP/k" 2>&1)
    [ "$ist" = corrupted=7 ] && ok "$ziel: Bindung vor gleichnamiger Unit-Funktion" || nok "$ziel Kollision: '$ist'"
  else nok "$ziel kol uebersetzt nicht: $(grep -im1 error "$TMP/k.log")"; fi
  for n in ord_u ord_v; do
    if "$LYXC" --std-path=. -I"$TMP" $z --emit=obj "$TMP/$n.lyx" -o "$TMP/$n.o" > "$TMP/$n.log" 2>&1; then
      ${pre}objcopy --localize-symbol=_start --localize-symbol=main "$TMP/$n.o" "$TMP/$n.l.o"
      ${pre}gcc "$TMP/h.c" "$TMP/$n.l.o" -o "$TMP/$n" > "$TMP/ld.log" 2>&1
      ist=$(timeout 60 $q "$TMP/$n" 2>&1)
      [ "$ist" = corrupted=12 ] && ok "$ziel $n: Lyx-free und libc-free" || nok "$ziel $n: '$ist' $(head -1 "$TMP/ld.log")"
    else nok "$ziel $n uebersetzt nicht: $(grep -im1 error "$TMP/$n.log")"; fi
  done
  if "$LYXC" --std-path=. $z --emit=obj "$TMP/frei.lyx" -o "$TMP/f.o" > "$TMP/f.log" 2>&1; then
    u=$(${pre}nm -u "$TMP/f.o" | tr -d '\n')
    [ -z "$u" ] && ok "$ziel: ohne Bindung nichts offen" || nok "$ziel: ohne Bindung offen: $u"
    if ${pre}ld "$TMP/f.o" -o "$TMP/f" > "$TMP/ld.log" 2>&1; then
      ist=$(timeout 60 $q "$TMP/f" 2>&1)
      [ "$ist" = s=7 ] && ok "$ziel ld ohne libc: s=7" || nok "$ziel ld ohne libc: '$ist'"
    else nok "$ziel ld: $(head -1 "$TMP/ld.log")"; fi
  else nok "$ziel frei uebersetzt nicht: $(grep -im1 error "$TMP/f.log")"; fi
done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
