#!/usr/bin/env bash
# tests/tmr_ir_lokal_test.sh -- @redundant-Locals auf den IR-Zielen arm64 und
# riscv64 (Voter in ir_lower, IR-Voter). Lauf unter qemu-user. Geprueft wird die
# WIRKUNG: verfaelschte Kopie wird ueberstimmt UND im Speicher zurueckgeschrieben,
# 1/1/1 bricht mit Meldung ab. Die Kopien liegen auf IR-Zielen nicht bei +8/+16
# wie auf x86, sondern bei einem anderen Offset: die Lage wird vorab verifiziert
# (Vorprobe), nicht angenommen. Beide Seiten: x86 bleibt Referenz.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# ziel NAME TARGET QEMU
ziel() {
  local name="$1" tgt="$2" q="$3"
  if ! command -v "$q" >/dev/null 2>&1; then no "$name-qemu" "$q fehlt -- der Lauf waere nur ein Compilertest"; return; fi
  # Vorprobe: Kopie B = p-16, Kopie C = p-8 (aus dem Lauf gemessen, nicht geraten)
  printf 'import src.std.io;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  var p: int64 := @k;\n  poke64(p - 16, 5);\n  PrintLn(k);\n  PrintLn(peek64(p - 16));\n  return 0;\n}\n' > "$TMP/v.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target="$tgt" "$TMP/v.lyx" -o "$TMP/v.$name" >/dev/null 2>&1; then no "$name-vorprobe" "uebersetzt nicht"; return; fi
  got="$("$q" "$TMP/v.$name" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "11 11 " ]; then ok "$name-kopie-B-geheilt"; else no "$name-kopie-B-geheilt" "got='$got' (Vorprobe: Kopie B nicht bei p-16?)"; return; fi

  # lauf FALL BODY ERWARTET_AUSGABE RC_BEDINGUNG
  lauf() {
    printf 'import src.std.io;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  var p: int64 := @k;\n  %s\n  return 0;\n}\n' "$2" > "$TMP/c.lyx"
    if ! "$LYXC" --std-path="$ROOT" --target="$tgt" "$TMP/c.lyx" -o "$TMP/c.$name.$1" >/dev/null 2>&1; then no "$name-$1" "uebersetzt nicht"; return; fi
    out="$("$q" "$TMP/c.$name.$1" 2>"$TMP/err")"; rc=$?
    got="$(echo "$out" | tr '\n' ' ')"
    if [ "$got" = "$3 " ] && [ "$rc" -eq 0 ]; then ok "$name-$1"; else no "$name-$1" "rc=$rc got='$got' want='$3'"; fi
  }
  lauf gesund 'PrintLn(k); PrintLn(p - p);' "11 0"
  lauf a_verfaelscht 'poke64(p, 9); PrintLn(k); PrintLn(peek64(p));' "11 11"
  lauf c_verfaelscht 'poke64(p - 8, 5); PrintLn(k); PrintLn(peek64(p - 8));' "11 11"
  lauf zwei_gleich_falsch 'poke64(p, 9); poke64(p - 16, 9); PrintLn(k);' "9"
  # 1/1/1: keine Mehrheit -- Abbruch, rc != 0, Meldung auf stderr
  printf 'import src.std.io;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  var p: int64 := @k;\n  poke64(p, 1); poke64(p - 16, 2); poke64(p - 8, 3);\n  PrintLn(k);\n  return 0;\n}\n' > "$TMP/d.lyx"
  "$LYXC" --std-path="$ROOT" --target="$tgt" "$TMP/d.lyx" -o "$TMP/d.$name" >/dev/null 2>&1
  "$q" "$TMP/d.$name" >"$TMP/d.out" 2>"$TMP/d.err"; rc=$?
  if [ $rc -ne 0 ] && grep -q "TMR ohne Mehrheit" "$TMP/d.err" && ! grep -q "^" "$TMP/d.out"; then ok "$name-keine-mehrheit"; else no "$name-keine-mehrheit" "rc=$rc err='$(head -c 120 "$TMP/d.err")'"; fi
}

. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulator unter beiden Paketnamen suchen
ziel arm64 arm64 "$QEMU_ARM64"
ziel riscv riscv64 "$QEMU_RISCV64"

# Ablehnungen bleiben laut: globales @redundant und --verify-tmr auf IR-Zielen
printf 'import src.std.io;\n@redundant var g: int64 := 4;\nfn main(): int64 {\n  PrintLn(g);\n  return 0;\n}\n' > "$TMP/g.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/g.lyx" -o "$TMP/g.bin" >/dev/null 2>"$TMP/g.err"; then no "global-abgelehnt" "ohne Fehler uebersetzt"; else
  grep -q "globale @redundant" "$TMP/g.err" && ok "global-abgelehnt" || no "global-abgelehnt" "keine Meldung: $(head -c 120 "$TMP/g.err")"; fi
printf 'import src.std.io;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  PrintLn(k);\n  return 0;\n}\n' > "$TMP/vt.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 --verify-tmr "$TMP/vt.lyx" -o "$TMP/vt.bin" >/dev/null 2>"$TMP/vt.err"; then no "verify-tmr-abgelehnt" "ohne Fehler"; else
  grep -q "verify-tmr" "$TMP/vt.err" && ok "verify-tmr-abgelehnt" || no "verify-tmr-abgelehnt" "keine Meldung"; fi

# #2914 auf IR: std.safety wird auf arm64 uebersetzt und liest 0 ohne Heilung (Zaehlung: tmr_zaehler_ir_2914_test.sh)
printf 'import src.std.io;\nimport std.safety;\nfn main(): int64 {\n  PrintLn(tmr_korrigiert());\n  return 0;\n}\n' > "$TMP/sz.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/sz.lyx" -o "$TMP/sz.bin" >/dev/null 2>"$TMP/sz.err" && [ "$("$QEMU_ARM64" "$TMP/sz.bin" 2>/dev/null)" = "0" ]; then ok "zaehler-arm64-liest-0"; else no "zaehler-arm64-liest-0" "uebersetzt oder liest nicht 0: $(head -c 120 "$TMP/sz.err")"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
