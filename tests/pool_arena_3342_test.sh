#!/usr/bin/env bash
# tests/pool_arena_3342_test.sh — #3342: `pool { }` ist eine echte Arena.
#
# Bis 1.3.5H war `pool { }` auf x86/lyxos ein Block ohne Wirkung und brach auf
# arm64/riscv64/wasm32 mit "kennt Opcode 115 nicht" ab. Jetzt ruft der Block
# AllocPoolBeginn()/AllocPoolEnde() (std.alloc): alles, was alloc() im Block
# vergibt, kommt aus einer Arena, die am Blockende zurueckgegeben wird.
#
# Gemessen wird die WIRKUNG am Speicherverbrauch: 20 000 Bloecke zu je 800 KB
# (16 GB insgesamt) laufen unter einer Deckelung von 400 MB (x86: ulimit -v,
# qemu: -R) -- und dasselbe Programm OHNE `pool` scheitert an diesem Deckel
# (alloc liefert 0, der Zugriff faultet). Beide Seiten, sonst bewiese der Deckel
# nichts. Dazu: Werte innerhalb des Blocks, Schachtelung, free() im Block,
# Austritte werden abgewiesen, Ziele ohne Freigabe weisen laut ab.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

# Schleife: 20 000 Durchlaeufe zu acht Stuecken von 100 000 Byte.
mk() {  # name, Kopf-der-Schleife, Fuss-der-Schleife
cat > "$TMP/$1.lyx" <<LYX
import std.alloc;
fn main(): int64 {
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 20000) {
    $2
      var j: int64 := 0;
      while (j < 8) {
        var p: int64 := alloc(100000);
        poke64(p, 5); poke64(p + 99992, 7);
        s := s + peek64(p) + peek64(p + 8) + peek64(p + 99992);
        j := j + 1;
      }
    $3
    i := i + 1;
  }
  PrintLn(s);
  return 0;
}
LYX
}
mk mit "pool {" "}"
mk ohne "{" "}"

lauf() {  # ziel, binary
  case "$1" in
    linux)  ( ulimit -v 400000; timeout 120 "$2" ) 2>&1 ;;
    arm64)  timeout 300 "$QEMU_ARM64" -R 400M "$2" 2>&1 ;;
    riscv)  timeout 300 "$QEMU_RISCV64" -R 400M "$2" 2>&1 ;;
  esac
}
bau() {  # quelle, ziel, aus
  rm -f "$3"
  "$LYXC" "$1" -o "$3" --std-path=. --target=$2 >"$TMP/bl.log" 2>&1
  [ -x "$3" ]
}

for t in linux arm64 riscv; do
  if bau "$TMP/mit.lyx" $t "$TMP/mit.bin"; then
    A="$(lauf $t "$TMP/mit.bin" | tr '\n' ' ')"
    # 20000 * 8 * (5 + 0 + 7) = 1 920 000
    case "$A" in "1920000 ") ok "#3342 [$t] 16 GB in Bloecken laufen unter dem 400-MB-Deckel" ;;
                 *) no "#3342 [$t] pool-Schleife unter Deckel" "Ausgabe: $A" ;; esac
  else no "#3342 [$t] pool-Programm uebersetzt" "$(grep -m1 -i error "$TMP/bl.log")"; fi
  if bau "$TMP/ohne.lyx" $t "$TMP/ohne.bin"; then
    A="$(lauf $t "$TMP/ohne.bin" | tr '\n' ' ')"
    case "$A" in "1920000 ") no "#3342 [$t] Gegenprobe ohne pool" "lief unter dem Deckel durch -- der Deckel beweist nichts" ;;
                 *) ok "#3342 [$t] Gegenprobe: dasselbe OHNE pool scheitert am Deckel" ;; esac
  else no "#3342 [$t] Gegenprobe uebersetzt" "$(grep -m1 -i error "$TMP/bl.log")"; fi
done

# Semantik im Block (x86 und beide IR-Ziele)
cat > "$TMP/sem.lyx" <<'LYX'
import std.alloc;
fn fuelle(n: int64, v: int64): int64 {
  var p: int64 := alloc(n);
  poke64(p, v);
  return p;
}
fn main(): int64 {
  var aussen: int64 := alloc(64);
  poke64(aussen, 111);
  var a: int64 := 0; var c: int64 := 0; var b: int64 := 0;
  pool {
    a := fuelle(5000, 21);                 // auch in gerufenen Funktionen
    pool {
      b := fuelle(70000, 22);              // groesser als ein Chunk-Rest
      free(b, 70000);                      // free auf Arenastueck: No-op
    }
    c := fuelle(100, 23);
    free(aussen, 64);                      // Stueck von AUSSEN: normales free
    var k: int64 := 0;
    while (k < 5) { k := k + 1; if (k == 3) { break; } }   // break in eigener Schleife
    PrintStr("a="c); PrintLn(peek64(a));
    PrintStr("c="c); PrintLn(peek64(c));
    PrintStr("k="c); PrintLn(k);
  }
  var d: int64 := alloc(32);               // nach dem Block normal
  poke64(d, 9);
  PrintStr("d="c); PrintLn(peek64(d));
  return 0;
}
LYX
for t in linux arm64 riscv; do
  if bau "$TMP/sem.lyx" $t "$TMP/sem.bin"; then
    case $t in linux) A="$(timeout 30 "$TMP/sem.bin" 2>&1)";; arm64) A="$(timeout 60 "$QEMU_ARM64" "$TMP/sem.bin" 2>&1)";; riscv) A="$(timeout 60 "$QEMU_RISCV64" "$TMP/sem.bin" 2>&1)";; esac
    A="$(printf %s "$A" | tr "\n" " ")"
    [ "$A" = "a=21 c=23 k=3 d=9" ] && ok "#3342 [$t] Werte, Schachtelung, free, break in eigener Schleife" \
                                    || no "#3342 [$t] Semantik im Block" "Ausgabe: $A"
  else no "#3342 [$t] Semantik uebersetzt" "$(grep -m1 -i error "$TMP/bl.log")"; fi
done

# Austritte und fehlender Import: laut abweisen, rc != 0 und Meldung benennt die Ursache.
abw() {  # name, Quelltext, Muster
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  OUT="$("$LYXC" "$TMP/$1.lyx" -o "$TMP/$1.bin" --std-path=. 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && grep -q "$3" <<<"$OUT" && [ ! -x "$TMP/$1.bin" ]; then ok "#3342 weist ab: $1"
  else no "#3342 weist ab: $1" "rc=$rc, Meldung: $(grep -m1 -iE 'error' <<<"$OUT")"; fi
}
abw ret   'import std.alloc;
fn f(): int64 { pool { return 1; } return 0; }
fn main(): int64 { return f(); }' 'nicht verlassen'
abw brk   'import std.alloc;
fn main(): int64 { var i: int64 := 0; while (i < 3) { pool { i := i + 1; if (i == 2) { break; } } } return 0; }' 'nicht verlassen'
abw cont  'import std.alloc;
fn main(): int64 { var i: int64 := 0; while (i < 3) { i := i + 1; pool { if (i == 2) { continue; } } } return 0; }' 'nicht verlassen'
abw thr   'import std.alloc;
fn main(): int64 { pool { throw 1; } return 0; }' 'nicht verlassen'
abw noimp 'fn main(): int64 { pool { var x: int64 := 1; } return 0; }' 'import std.alloc'

# Ziele ohne Freigabe: verstaendliche Meldung statt "kennt Opcode".
for t in wasm32 lyxos i386 arm32; do
  OUT="$("$LYXC" "$TMP/mit.lyx" -o "$TMP/z.bin" --std-path=. --target=$t 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && grep -q "pool { } wird auf" <<<"$OUT" && ! grep -qi "Opcode" <<<"$OUT"; then ok "#3342 [$t] weist pool laut ab"
  else no "#3342 [$t] weist pool laut ab" "rc=$rc, $(grep -m1 -i error <<<"$OUT")"; fi
done

# Doku
grep -q 'AllocPoolBeginn' docs/ebnf.md && ok "#3342 docs/ebnf.md nennt die Arena" || no "#3342 docs/ebnf.md nennt die Arena" "fehlt"
echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
