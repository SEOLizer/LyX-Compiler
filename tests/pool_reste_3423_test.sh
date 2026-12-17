#!/usr/bin/env bash
# tests/pool_reste_3423_test.sh — #3423: Reste von `pool { }` (#3342).
#
# (1) Ausnahme ueber einen Zwischenrahmen: f() hat einen pool-Block, ruft g(), g
#     wirft, main faengt. Vorher blieb der Pool von f offen (kein AllocPoolEnde),
#     alles danach kam weiter aus seiner Arena, und 20 000 Wuerfe liefen unter
#     400 MB in "kein Speicher fuer die Arena" / SIGSEGV. Jetzt gibt das try am
#     Landepunkt zurueck, was nach seinem Eintritt angelegt wurde (AllocPoolStand/
#     AllocPoolZurueck). Gegenseite: ein AEUSSERER Pool, in dem gefangen wird,
#     bleibt bestehen (Daten dort lesbar, weiterer alloc geht).
#     x86_64, arm64 und riscv64 (qemu).
# (4) throw im pool-Block, den eine typisierte Klausel NICHT faengt, verlaesst den
#     Block: sema weist ab. Gefangene Faelle (passender Typ, catch ohne Typ,
#     aeusseres try im Block) bleiben zugelassen und liefern ihren Wert.
# (5) break direkt in switch im pool-Block: bleibt im switch (Wert 1153), und die
#     Arena wird je Durchlauf zurueckgegeben (20 000 x 800 KB unter 400 MB).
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

lauf() {  # ziel, binary
  case "$1" in
    linux)  ( ulimit -v 400000; timeout 120 "$2" ) 2>&1 ;;
    arm64)  timeout 300 "$QEMU_ARM64" -R 400M "$2" 2>&1 ;;
    riscv)  timeout 300 "$QEMU_RISCV64" -R 400M "$2" 2>&1 ;;
  esac
}
bau() {  # ziel, quelle, ausgabe  (Rueckgabe 0 = uebersetzt)
  case "$1" in linux) tg="";; arm64) tg="--target=arm64";; riscv) tg="--target=riscv64";; esac
  ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" $tg "$2" -o "$3" ) >"$3.log" 2>&1
}

# ── (1) Ausnahme ueber einen Zwischenrahmen ─────────────────────────────────
cat > "$TMP/zw.lyx" <<'EOF'
import std.alloc;
fn g(i: int64) {
  var p: int64 := alloc(100000);
  poke64(p, i);
  if (i >= 0) { throw i; }
}
fn f(i: int64) {
  pool {
    var p: int64 := alloc(100000);
    poke64(p, i);
    g(i);
  }
}
fn main(): int64 {
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 20000) {
    try { f(i); } catch (e: int64) { s := s + 1; }
    var q: int64 := alloc(100000);
    poke64(q, 1);
    s := s + peek64(q);
    free(q, 100000);
    i := i + 1;
  }
  PrintLn(s);
  return 0;
}
EOF
# Gegenseite: aeusserer Pool bleibt; der innere (in f) wird beim Fang abgeraeumt.
cat > "$TMP/aussen.lyx" <<'EOF'
import std.alloc;
fn g(i: int64) { var p: int64 := alloc(4096); poke64(p, i); throw i; }
fn f(i: int64) { pool { var p: int64 := alloc(4096); poke64(p, i); g(i); } }
fn main(): int64 {
  var s: int64 := 0;
  pool {
    var o: int64 := alloc(64);
    poke64(o, 77);
    var i: int64 := 0;
    while (i < 3) {
      try { f(i); } catch (e: int64) { s := s + 1; }
      var n: int64 := alloc(64);
      poke64(n, 5);
      s := s + peek64(n);
      i := i + 1;
    }
    s := s + peek64(o);
  }
  PrintLn(s);
  return 0;
}
EOF
for t in linux arm64 riscv; do
  if bau $t zw.lyx "$TMP/zw_$t"; then
    aus="$(lauf $t "$TMP/zw_$t" | tr '\n' '|')"
    if [ "$aus" = "40000|" ]; then ok "(1) [$t] 20000 Wuerfe ueber einen pool-Zwischenrahmen unter 400 MB: [$aus]"
    else nok "(1) [$t] [$aus] statt [40000|]"; fi
  else nok "(1) [$t] uebersetzt nicht: $(head -c 200 "$TMP/zw_$t.log")"; fi
  if bau $t aussen.lyx "$TMP/au_$t"; then
    aus="$(lauf $t "$TMP/au_$t" | tr '\n' '|')"
    # je Durchlauf 1 (Fang) + 5; dazu 77 aus dem aeusseren Pool: 3 * 6 + 77
    if [ "$aus" = "95|" ]; then ok "(1) [$t] aeusserer Pool bleibt beim Fang bestehen: [$aus]"
    else nok "(1) [$t] aeusserer Pool: [$aus] statt [95|]"; fi
  else nok "(1) [$t] aussen uebersetzt nicht: $(head -c 200 "$TMP/au_$t.log")"; fi
done

# ── (4) throw im Block, den keine Klausel faengt ────────────────────────────
mk4() {  # name, Rumpf
cat > "$TMP/$1.lyx" <<EOF
import std.alloc;
type A = struct { x: int64; };
type B = struct { y: int64; };
fn main(): int64 {
  var a: A; a.x := 1;
  var b: B; b.y := 2;
  var r: int64 := 0;
  try {
    try {
      pool {
        $2
      }
    } catch (q: B) { r := r + 10; } catch (w: A) { r := r + 100; }
  } catch (zz: int64) { r := r + 1000; }
  PrintLn(r);
  return 0;
}
EOF
}
mk4 n_ungefangen 'try { throw a; } catch (e: B) { r := 5; }'
rm -f "$TMP/n_ungefangen"
if bau linux n_ungefangen.lyx "$TMP/n_ungefangen"; then nok "(4) throw, den die typisierte Klausel nicht faengt, wird zugelassen"
elif grep -q 'pool { }' "$TMP/n_ungefangen.log" && [ ! -e "$TMP/n_ungefangen" ]; then ok "(4) nicht gefangener throw im pool-Block laut abgewiesen"
else nok "(4) abgewiesen, aber ohne Pool-Meldung: $(head -c 200 "$TMP/n_ungefangen.log")"; fi
for fall in "n_passt|try { throw a; } catch (e: A) { r := 5; }|5" \
            "n_ohnetyp|try { throw a; } catch (e: B) { r := 5; } catch (f) { r := 7; }|7" \
            "n_aussen|try { try { throw a; } catch (e: B) { r := 5; } } catch (g: A) { r := 6; }|6"; do
  IFS='|' read -r nm rumpf soll <<<"$fall"
  mk4 "$nm" "$rumpf"
  if bau linux "$nm.lyx" "$TMP/$nm"; then
    aus="$("$TMP/$nm" 2>&1 | tr '\n' '|')"
    [ "$aus" = "$soll|" ] && ok "(4) $nm: gefangen, zugelassen, Wert [$aus]" || nok "(4) $nm: [$aus] statt [$soll|]"
  else nok "(4) $nm: wird abgewiesen, obwohl gefangen: $(head -c 200 "$TMP/$nm.log")"; fi
done

# ── (5) break in switch im pool-Block ───────────────────────────────────────
cat > "$TMP/sw.lyx" <<'EOF'
import std.alloc;
fn main(): int64 {
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 5) {
    i := i + 1;
    pool {
      var p: int64 := alloc(64);
      switch (i) {
        case 2: { s := s + 100; break; }
        case 3: { s := s + 1000; break; }
        default: { s := s + 1; break; }
      }
      s := s + 10;
    }
  }
  PrintLn(s);
  return 0;
}
EOF
cat > "$TMP/sw2.lyx" <<'EOF'
import std.alloc;
fn main(): int64 {
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 20000) {
    pool {
      var j: int64 := 0;
      while (j < 8) {
        var p: int64 := alloc(100000);
        poke64(p, 5); poke64(p + 99992, 7);
        s := s + peek64(p) + peek64(p + 99992);
        j := j + 1;
      }
      switch (i % 2) {
        case 0: { s := s + 1; break; }
        default: { s := s + 2; break; }
      }
    }
    i := i + 1;
  }
  PrintLn(s);
  return 0;
}
EOF
# 20000 * 8 * (5 + 7) + 10000 * 1 + 10000 * 2 = 1950000
for t in linux arm64 riscv; do
  if bau $t sw.lyx "$TMP/sw_$t"; then
    aus="$(lauf $t "$TMP/sw_$t" | tr '\n' '|')"
    [ "$aus" = "1153|" ] && ok "(5) [$t] break im switch im pool bleibt im switch: [$aus]" || nok "(5) [$t] [$aus] statt [1153|]"
  else nok "(5) [$t] uebersetzt nicht: $(head -c 200 "$TMP/sw_$t.log")"; fi
  if bau $t sw2.lyx "$TMP/sw2_$t"; then
    aus="$(lauf $t "$TMP/sw2_$t" | tr '\n' '|')"
    [ "$aus" = "1950000|" ] && ok "(5) [$t] 16 GB ueber 20000 Bloecke mit switch/break unter 400 MB: [$aus]" || nok "(5) [$t] [$aus] statt [1950000|]"
  else nok "(5) [$t] sw2 uebersetzt nicht: $(head -c 200 "$TMP/sw2_$t.log")"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
