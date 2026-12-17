#!/usr/bin/env bash
# tests/import_generics_3390_test.sh — #3390: Reste aus #3273/#3249/#3256.
#
# (1) #3273: `T[]`-Feld in generischer Klasse (`new T[4]`, `self.items[i] := x`)
#     laeuft auf x86, arm64 und riscv64 (qemu) -- gemessen an den Werten, mit
#     drei Elementbreiten.
# (2) #3249: `extern fn` mit f32/f64 aus einer IMPORTIERTEN Unit auf arm64 und
#     riscv64 (libm unter qemu-Sysroot): fmaxf/pow liefern die richtigen Werte.
# (4) #3281/#3388: Einschraenkung ueber Unit-Grenzen im .lyu, Interface aus dritter Unit.
# (3) #3256: die Kollision lokal gegen importiert gilt auch in IMPORTIERTEN Units
#     (nur gegen Units, die sie selbst importiert) und fuer con/var/type.
#     Gemessen werden beide Seiten: die Kollision wird abgewiesen, ein Alias,
#     ein anderer Name und eine FREMDE Unit (nicht importiert) gehen durch.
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
cp "$ROOT/tests/data/ns/eins.lyx" "$TMP/"   # pub fn Wert(): 11, pub con MARKE := 1001
bau() { # datei ziel [target]
  rm -f "$TMP/$2"; ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" ${3:+--target=$3} "$1" -o "$2" ) >"$TMP/log" 2>&1
}

# ── (1) T[] in generischer Klasse ───────────────────────────────────────────
cat > "$TMP/ta.lyx" <<'LYXEOF'
import src.std.io;
type Q<T> = class {
  items: T[];
  pub fn Init() { self.items := new T[4]; }
  pub fn Set(i: int64, x: T) { self.items[i] := x; }
  pub fn Get(i: int64): T { return self.items[i]; }
};
fn main(): int64 {
  var q: Q<int64> := new Q<int64>();
  q.Init(); q.Set(1, 25); q.Set(3, 7);
  var r: Q<uint8> := new Q<uint8>();
  r.Init(); r.Set(0, 200); r.Set(1, 5);
  var f: Q<f64> := new Q<f64>();
  f.Init(); f.Set(2, 2.5);
  var a: int64 := q.Get(1) + q.Get(3); var b: int64 := q.Get(0);
  var c: int64 := r.Get(0) as int64 + r.Get(1) as int64;
  var d: int64 := (f.Get(2) * 2.0) as int64;
  PrintLn(a); PrintLn(b); PrintLn(c); PrintLn(d);
  return 0;
}
LYXEOF
for t in x86_64 arm64 riscv64; do
  case $t in arm64) em="$QEMU_ARM64";; riscv64) em="$QEMU_RISCV64";; *) em="";; esac
  if [ "$t" != x86_64 ] && [ -z "$em" ]; then nok "(1) $t: qemu fehlt -- NICHT gemessen"; continue; fi
  if ! bau ta.lyx ta.$t $t; then nok "(1) $t: uebersetzt nicht: $(grep -i error "$TMP/log" | head -2)"; continue; fi
  got="$(timeout 20 $em "$TMP/ta.$t" 2>&1 | tr '\n' ' ')"
  if [ "$got" = "32 0 205 5 " ]; then ok "(1) $t: T[]-Feld liest/schreibt (32 0 205 5)"; else nok "(1) $t: [$got] statt [32 0 205 5 ]"; fi
done

# ── (2) extern f32/f64 aus importierter Unit auf den IR-Zielen ──────────────
cat > "$TMP/fx.lyx" <<'LYXEOF'
unit fx;
@cap(ui.display)
pub extern fn fmaxf(a: f32, b: f32): f32 link "libm.so.6";
@cap(ui.display)
pub extern fn pow(a: f64, b: f64): f64 link "libm.so.6";
LYXEOF
cat > "$TMP/fm.lyx" <<'LYXEOF'
import src.std.io;
import fx;
fn main(): int64 {
  var r: f32 := fmaxf(1.5, 2.5);
  var p: f64 := pow(2.0, 10.0);
  PrintLn((r * 100.0) as int64);
  PrintLn(p as int64);
  return 0;
}
LYXEOF
for t in arm64 riscv64; do
  case $t in arm64) em="$QEMU_ARM64"; sr=/usr/aarch64-linux-gnu;; riscv64) em="$QEMU_RISCV64"; sr=/usr/riscv64-linux-gnu;; esac
  if [ -z "$em" ]; then nok "(2) $t: qemu fehlt -- NICHT gemessen"; continue; fi
  if [ ! -e "$sr/lib/libm.so.6" ]; then echo "HINWEIS (2) $t: kein Sysroot $sr mit libm.so.6 -- nicht gemessen"; continue; fi
  if ! bau fm.lyx fm.$t $t; then nok "(2) $t: uebersetzt nicht: $(grep -i error "$TMP/log" | head -2)"; continue; fi
  # Der Prozess-Exitcode zaehlt nicht (riscv: Absturz beim Austritt, benannter Rest); die Ausgabe schon.
  got="$(timeout 20 $em -L "$sr" "$TMP/fm.$t" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "250 1024 " ]; then ok "(2) $t: fmaxf(f32)/pow(f64) aus importierter Unit (250 1024)"; else nok "(2) $t: [$got] statt [250 1024 ]"; fi
done

# ── (3) lokal gegen importiert, auch in importierten Units und fuer con/var/type
abgewiesen() { # name, datei, teilmeldung (grep -E)
  if bau "$2" p; then nok "$1: uebersetzt, haette abgewiesen werden muessen"
  elif grep -Eq "$3" "$TMP/log"; then ok "$1"
  else nok "$1: abgewiesen, aber ohne '$3': $(grep -i error "$TMP/log" | head -1)"; fi
}
laeuft() { # name, datei, erwartet
  if ! bau "$2" p; then nok "$1: uebersetzt nicht: $(grep -i error "$TMP/log" | head -1)"; return; fi
  got="$(cd "$TMP" && timeout 10 ./p 2>&1 | tr '\n' ' ')"
  if [ "$got" = "$3 " ]; then ok "$1"; else nok "$1: [$got] statt [$3]"; fi
}
printf 'import src.std.io;\nimport u2;\nfn main(): int64 { PrintIntLn(Zwei()); return 0; }\n' > "$TMP/m1.lyx"
printf 'unit u2;\nimport eins;\npub fn Zwei(): int64 { return Wert() + 1; }\nfn Wert(): int64 { return 99; }\n' > "$TMP/u2.lyx"
abgewiesen "Unit mit lokaler fn gegen importierte pub fn" m1.lyx "importierten pub-Funktion 'Wert'"
printf 'unit u2;\nimport eins;\npub fn Zwei(): int64 { return Wert() + 1; }\nvar MARKE: int64 := 5;\n' > "$TMP/u2.lyx"
abgewiesen "Unit mit lokaler var gegen importierte pub con" m1.lyx "importierten pub-Symbols.*'MARKE'"
printf 'unit u2;\nimport eins as e;\npub fn Zwei(): int64 { return Wert() + e.Wert(); }\nfn Wert(): int64 { return 99; }\n' > "$TMP/u2.lyx"
laeuft "Unit mit Alias-Import: lokale gewinnt, e.Wert() bindet die Unit" m1.lyx 110
# Fremde Unit: u2 importiert eins NICHT, main schon -- der Name Wert in u2 ist ihr eigener.
printf 'unit u2;\npub fn Zwei(): int64 { return Wert() + 1; }\nfn Wert(): int64 { return 99; }\n' > "$TMP/u2.lyx"
printf 'import src.std.io;\nimport eins;\nimport u2;\nfn main(): int64 { PrintIntLn(Zwei()); return 0; }\n' > "$TMP/m1.lyx"
laeuft "Unit ohne Import von eins darf Wert tragen" m1.lyx 100
for d in 'var MARKE: int64 := 5;' 'type MARKE = struct { a: int64; };' 'type Wert = struct { a: int64; };'; do
  printf 'import src.std.io;\nimport eins;\n%s\nfn main(): int64 { PrintIntLn(1); return 0; }\n' "$d" > "$TMP/m2.lyx"
  abgewiesen "Wurzel: '$d' gegen importierte pub" m2.lyx "importierten pub-Symbols"
done
printf 'import src.std.io;\nimport eins;\ncon ANDERS: int64 := 5;\ntype T2 = struct { a: int64; };\nfn main(): int64 { PrintIntLn(ANDERS + MARKE); return 0; }\n' > "$TMP/m2.lyx"
laeuft "Wurzel: andere Namen laufen" m2.lyx 1006
# con gegen con bleibt zugelassen (der Compiler spiegelt so Konstanten seiner Importe):
# die lokale gewinnt vorhersagbar. Offen im Rest: ungleiche Werte melden.
printf 'import src.std.io;\nimport eins;\ncon MARKE: int64 := 5;\nfn main(): int64 { PrintIntLn(MARKE); return 0; }\n' > "$TMP/m2.lyx"
laeuft "Wurzel: lokale con gegen importierte con bleibt zugelassen, lokale gewinnt" m2.lyx 5

# ── (4) Einschraenkung (#3161) ueber Unit-Grenzen im .lyu, auch mit dem Interface
#     aus einer DRITTEN Unit (#3388): beide Seiten, ohne die Quelle der Units. ──
mkdir -p "$TMP/q" "$TMP/l"
cat > "$TMP/q/gi.lyx" <<'LYXEOF'
unit gi;
pub type Zahl = interface { fn Wert(): int64; };
LYXEOF
cat > "$TMP/q/ga.lyx" <<'LYXEOF'
unit ga;
import gi;
pub type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
LYXEOF
ok_ly=1
for u in gi ga; do
  ( cd "$TMP/q" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --with-objcode --compile-unit $u.lyx -o "$TMP/l/$u.lyu" ) >"$TMP/q/b_$u.log" 2>&1 || ok_ly=0
done
if [ "$ok_ly" = 1 ]; then
  for fall in "Punkt:Wert:1" "Leer:Anders:laut"; do
    IFS=: read -r kl me soll <<EOF2
$fall
EOF2
    printf 'import src.std.io;\nimport ga;\ntype %s = class { x: int64; fn %s(): int64 { return self.x; } };\nfn main(): int64 {\n  var b: Box<%s> := new Box<%s>();\n  PrintLn(b.Hole());\n  return 0;\n}\n' "$kl" "$me" "$kl" "$kl" > "$TMP/l/m.lyx"
    rm -f "$TMP/l/m"
    if [ "$soll" = laut ]; then
      if ( cd "$TMP/l" && timeout 240 "$LYXC" --std-path="$ROOT" -I . m.lyx -o m ) >"$TMP/l/m.log" 2>&1; then nok "(4) .lyu, Interface aus dritter Unit, $kl ohne Wert(): uebersetzt, haette abgewiesen werden muessen"
      elif grep -q "Methode fehlt" "$TMP/l/m.log"; then ok "(4) .lyu, Interface aus dritter Unit: $kl ohne Wert() laut abgewiesen"
      else nok "(4) .lyu: abgewiesen, aber ohne 'Methode fehlt': $(grep -m1 -i error "$TMP/l/m.log")"; fi
    else
      if ( cd "$TMP/l" && timeout 240 "$LYXC" --std-path="$ROOT" -I . m.lyx -o m ) >"$TMP/l/m.log" 2>&1 && [ "$("$TMP/l/m")" = "1" ]; then ok "(4) .lyu, Interface aus dritter Unit: $kl mit Wert() angenommen (1)"
      else nok "(4) .lyu, $kl mit Wert(): $(grep -m1 -i error "$TMP/l/m.log")"; fi
    fi
  done
else nok "(4) .lyu-Bau scheitert: $(grep -h -m1 -i error "$TMP"/q/b_*.log)"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
