#!/usr/bin/env bash
# tests/align_var_3823_test.sh -- #3823: @align(N) an einer Modulvariablen (x86-64)
# legt den Slot auf eine N-Grenze (vorher still verworfen); @volatile, @redundant,
# @align und @must_use gelten im @if-Block (vorher abgewiesen), seit #3893 auch
# @dal, @stack_limit, @wcet, @integrity, @jni, @operation; @align auf arm64/riscv64. Gemessen wird die
# ADRESSE, nicht das Vorhandensein.
set -uo pipefail
. "$(dirname "$0")/lib/qemu.sh"
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/a.lyx" <<'LYX'
con K: int64 := 1;
var pad: int64;
@if (K == 1) {
  @align(256) var G: int64;
  @volatile var V: int64;
  @redundant var R: int64;
  @must_use fn f(): int64 { return 5; }
}
var pad2: int64;
@align(4096) var H: int64;
pub @align(64) var P: int64;
fn main(): int64 {
  var a: int64 := @G; var b: int64 := @H; var c: int64 := @P;
  G := 7; V := 3; R := 4; H := 1; P := 2;
  PrintInt(a % 256); PrintStr(" "c); PrintInt(b % 4096); PrintStr(" "c); PrintInt(c % 64); PrintStr(" "c);
  PrintInt(G + V + R + f() + H + P);
  return 0;
}
LYX
"$LYXC" "$TMP/a.lyx" -o "$TMP/a" >/dev/null 2>"$TMP/a.err" || { echo "FAIL a: uebersetzt nicht: $(grep -m1 -i error "$TMP/a.err")"; FAIL=1; }
got="$("$TMP/a" 2>&1)"
if [ "$got" = "0 0 0 22" ]; then echo "PASS Adressen und Werte"; else echo "FAIL Adressen/Werte: '$got' (erwartet '0 0 0 22')"; FAIL=1; fi
printf 'var X: int64;\n@align(48) var G: int64;\nfn main(): int64 { return 0; }\n' > "$TMP/b.lyx"
"$LYXC" "$TMP/b.lyx" -o "$TMP/b" >/dev/null 2>"$TMP/b.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "Zweierpotenz" "$TMP/b.err"; then echo "PASS krumme Ausrichtung abgewiesen"; else echo "FAIL krumme Ausrichtung: rc=$rc"; FAIL=1; fi
# #3823/#3893: @align auf arm64/riscv64 -- Adresse mod N, auch ueber Unitgrenze.
printf 'unit alu;\npub var pad9: int64;\n@align(512) pub var UA: int64;\n' > "$TMP/alu.lyx"
printf 'import alu;\nvar pad: int64;\n@align(256) var G: int64 := 5;\nvar pad2: int64;\n@align(4096) var H: int64;\nfn main(): int64 { H := 1; PrintInt(@G %% 256); PrintStr(" "c); PrintInt(@H %% 4096); PrintStr(" "c); PrintInt(@UA %% 512); PrintStr(" "c); PrintInt(G + H); return 0; }\n' > "$TMP/d.lyx"
for z in "arm64 ${QEMU_ARM64:-qemu-fehlt}" "riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  command -v $2 >/dev/null || { echo "SKIP @align $1"; continue; }
  "$LYXC" "$TMP/d.lyx" --std-path="$ROOT" -I "$TMP" --target=$1 -o "$TMP/d_$1" >/dev/null 2>"$TMP/d.err" || { echo "FAIL @align $1: $(grep -m1 -i error "$TMP/d.err")"; FAIL=1; continue; }
  got="$($2 "$TMP/d_$1" 2>&1)"
  if [ "$got" = "0 0 0 6" ]; then echo "PASS @align $1"; else echo "FAIL @align $1: '$got' (erwartet '0 0 0 6')"; FAIL=1; fi
done

printf 'var a: int64;\n@align(4096) var B: int64 := 3;\nvar c: int64 := 4;\nvar d: int64 := 5;\n@align(512) var E: int64 := 6;\nfn main(): int64 { PrintInt(@B %% 4096 + @E %% 512); PrintStr(" "c); PrintInt(B + c + d + E); return 0; }\n' > "$TMP/f.lyx"
if [ -n "$QEMU_ARM64" ]; then
  "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" --target=arm64 -o "$TMP/f" >/dev/null 2>&1
  got="$("$QEMU_ARM64" "$TMP/f" 2>&1)"; [ "$got" = "0 18" ] && echo "PASS viele Fuellplaetze" || { echo "FAIL Fuellplaetze: '$got'"; FAIL=1; }
fi
# .lyu: die Ausrichtung ginge beim Anhaengen verloren -- abgewiesen statt schief.
if "$LYXC" "$TMP/alu.lyx" --std-path="$ROOT" --target=arm64 --compile-unit -o "$TMP/alu.lyu" >"$TMP/l.err" 2>&1; then echo "FAIL .lyu mit @align angenommen"; FAIL=1
elif grep -q "in einer .lyu auf diesem Ziel nicht umgesetzt" "$TMP/l.err"; then echo "PASS .lyu mit @align abgewiesen"; else echo "FAIL .lyu @align: $(grep -m1 -i error "$TMP/l.err")"; FAIL=1; fi
rm -f "$TMP/alu.lyu"

# Attribute im @if-Block: im genommenen Zweig wirken sie ...
wirkt() { # name, meldungsteil, deklaration
  printf '@if (1 == 1) {\n  %s\n}\nfn h(): int64 { return 1; }\nfn main(): int64 { return f(); }\n' "$3" > "$TMP/c.lyx"
  "$LYXC" "$TMP/c.lyx" --std-path="$ROOT" -o "$TMP/c" >"$TMP/c.err" 2>&1; rc=$?
  if [ $rc -ne 0 ] && grep -qF -- "$2" "$TMP/c.err"; then echo "PASS $1 wirkt im @if"; else echo "FAIL $1 im @if: rc=$rc $(grep -m1 -i error "$TMP/c.err")"; FAIL=1; fi
}
wirkt stack_limit "@stack_limit(64) verletzt" '@stack_limit(64) fn f(): int64 { var a: int64[64]; a[0] := 1; return a[0]; }'
wirkt wcet "@wcet(3) verletzt" '@wcet(3) fn f(): int64 { var s: int64 := 0; for i := 0 to 100 { s := s + i; } return s; }'
wirkt dal "ruft eine Funktion ohne Einstufung" '@dal(A) fn f(): int64 { return h(); }'
# ... und im toten Zweig bleiben sie wirkungslos.
printf '@if (1 == 0) {\n  @stack_limit(16) fn a(): int64 { var x: int64[64]; return x[0]; }\n  @dal(A) fn g(): int64 { return h(); }\n  @wcet(1) fn w(): int64 { for i := 0 to 9 { } return 0; }\n}\nfn h(): int64 { return 1; }\nfn main(): int64 { PrintInt(h()); return 0; }\n' > "$TMP/u.lyx"
if "$LYXC" "$TMP/u.lyx" --std-path="$ROOT" -o "$TMP/u" >"$TMP/u.err" 2>&1 && [ "$("$TMP/u")" = 1 ]; then echo "PASS toter Zweig ohne Wirkung"; else echo "FAIL toter Zweig: $(grep -m1 -i error "$TMP/u.err")"; FAIL=1; fi
# @integrity: der Vergleich steht nur im Erzeugnis mit Attribut (Groesse), Wert gleich.
for a in "" "@integrity(mode: software_lockstep)"; do
  printf '@if (1 == 1) {\n  %s fn f(x: int64): int64 { return x * 3; }\n}\nfn main(): int64 { PrintInt(f(4)); return 0; }\n' "$a" > "$TMP/i.lyx"
  "$LYXC" "$TMP/i.lyx" --std-path="$ROOT" -o "$TMP/i${a:+x}" >/dev/null 2>&1
done
if [ "$("$TMP/ix")" = 12 ] && ! cmp -s "$TMP/i" "$TMP/ix"; then echo "PASS integrity wirkt im @if"; else echo "FAIL integrity im @if"; FAIL=1; fi
# @jni und @operation: genommener Zweig erzeugt Export bzw. Eintrag, toter nicht.
for v in 1 0; do
  printf 'import std.android.jni;\n@if (1 == %s) {\n  @jni(class="t.K", method="inc")\n  fn JniInc(env: JNIEnv, thiz: jobject, x: jlong): jlong { return x + 1; }\n}\nfn main(): int64 { return 0; }\n' $v > "$TMP/j.lyx"
  "$LYXC" "$TMP/j.lyx" --std-path="$ROOT" --target=android-arm64 --shared -o "$TMP/j$v.so" >/dev/null 2>"$TMP/j.err"
  printf 'unit m.x;\n@if (1 == %s) {\n  @operation(id: "a.b", version: "1.2.3") pub fn Op(x: int64): int64 { return x; }\n}\nfn main(): int64 { return 0; }\n' $v > "$TMP/s.lyx"
  "$LYXC" "$TMP/s.lyx" --std-path="$ROOT" --emit-semarti="$TMP/s$v.sem" -o "$TMP/s" >/dev/null 2>&1
done
if grep -aq Java_t_K_inc "$TMP/j1.so" && [ -f "$TMP/j0.so" ] && ! grep -aq Java_t_K_inc "$TMP/j0.so"; then echo "PASS jni je Zweig"; else echo "FAIL jni im @if: $(grep -m1 -i error "$TMP/j.err")"; FAIL=1; fi
if grep -q 'RegistryHinzufuegen("a.b"' "$TMP/s1.sem" && [ -f "$TMP/s0.sem" ] && ! grep -q 'RegistryHinzufuegen("a.b"' "$TMP/s0.sem"; then echo "PASS operation je Zweig"; else echo "FAIL operation im @if"; FAIL=1; fi
exit $FAIL
