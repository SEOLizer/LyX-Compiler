#!/usr/bin/env bash
# tests/linux32_arrays_test.sh — #2555 (Punkt 5, Array-Elementbreite ILP32) sowie
# F3 (Zeit-Builtins) und F8 (Zielname in Meldungen ab Ziel 15).
#
# Elementbreite: auf linux-i386 (16) und linux-arm32 (15) sind int32/uint32/
# pchar/Zeiger-Elemente vier Byte, int64 bleibt acht. Gemessen wird der WERT:
# dieselben Programme laufen unter qemu-i386/qemu-arm und liefern byte-gleiche
# Ausgabe wie x86-64. Abgedeckt: Elementtypen gemischt, Index schreiben und
# lesen, Laenge, Weitergabe an Funktion (lokal und als Literal), Array im Struct,
# Vorzeichen bei int32 (-2) und Null-Erweiterung bei uint32 (4294967295).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
SRC="$TMP/src"; mkdir -p "$SRC"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

QEMU_I386="$(command -v qemu-i386 || true)"
QEMU_ARM="$(command -v qemu-arm || true)"
if [ -z "$QEMU_I386" ] || [ -z "$QEMU_ARM" ]; then nok "qemu-i386 und qemu-arm muessen installiert sein"; echo "---"; echo "$PASS PASS / $FAIL FAIL"; exit 1; fi

cat > "$SRC/elemente.lyx" <<'LYXEOF'
struct Pt { x: int64; arr: [3]int32; }

fn sumi(a: [4]int32): int64 {
  var s: int64 := 0;
  var i: int64 := 0;
  while i < 4 { s := s + a[i]; i := i + 1; }
  return s;
}

fn setzen(a: [4]int32) {
  a[2] := 99;
}

fn zeige(a: [3]int64, i: int64): int64 { return a[i]; }

fn main(): int64 {
  var a: [4]int32;
  a[0] := 1; a[1] := 0 - 2; a[2] := 3000000; a[3] := 4;
  PrintLn(a[0]); PrintLn(a[1]); PrintLn(a[2]); PrintLn(a[3]);
  PrintLn(sumi(a));
  setzen(a);
  PrintLn(a[2]);
  PrintLn(len(a));
  var u: [3]uint32;
  u[0] := 4294967295; u[1] := 7; u[2] := 5;
  PrintLn(u[0]); PrintLn(u[1] + u[2]);
  var w: [3]int64;
  w[0] := 5000000000; w[2] := 0 - 7;
  PrintLn(w[0]); PrintLn(w[2]);
  PrintLn(zeige(w, 0));
  var s: [2]pchar;
  s[0] := "ab"c; s[1] := "cde"c;
  PrintStr(s[1]); PrintLn(7);
  var p: Pt;
  p.x := 12345;
  p.arr[1] := 77;
  PrintLn(p.arr[1]); PrintLn(p.x);
  var lit: [4]int32 := [10, 0 - 20, 30, 40];
  PrintLn(lit[1]); PrintLn(lit[3]);
  PrintLn(sumi([1, 2, 3, 4]));
  PrintLn(sumi(lit));
  var b: [3]int64 := [100, 200, 300];
  PrintLn(b[2]); PrintLn(len(b));
  return 0;
}
LYXEOF

# Zielname in Meldungen (F8).
cat > "$SRC/rtc.lyx" <<'LYXEOF'
fn main(): int64 { var r: int64 := sys_rtc_read(); return r; }
LYXEOF

# F3: sys_futex_waitv bleibt auf 32 Bit abgewiesen (eigene 64-Bit-Waiter-Struktur, #3284).
# Die Zeile fuer F8 nutzt sys_rtc_read: ein LyxOS-only-Builtin, Meldung mit Zielnamen.
cat > "$SRC/futex.lyx" <<'LYXEOF'
fn main(): int64 { var r: int64 := sys_futex_waitv(0, 0, 0, 0, 0); return r; }
LYXEOF

bau() {  # bau <quelle> <ausgabe> [ziel] -> rc; Meldungen (stdout und stderr) in $TMP/err
  local src="$1" out="$2" tgt="${3:-}"
  if [ -n "$tgt" ]; then
    ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tgt" "$src" -o "$out" ) >"$TMP/err" 2>&1; return $?
  fi
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$src" -o "$out" ) >"$TMP/err" 2>&1
  return $?
}

# --- Wert: x86-64 gegen i386 und arm32 -----------------------------------
if bau "$SRC/elemente.lyx" "$TMP/e64"; then
  "$TMP/e64" > "$TMP/e64.out" 2>/dev/null; RC64=$?
  for paar in "i386:linux-i386:$QEMU_I386" "arm32:linux-arm32:$QEMU_ARM"; do
    IFS=: read -r tag tgt run <<<"$paar"
    if bau "$SRC/elemente.lyx" "$TMP/e_$tag" "$tgt"; then
      "$run" "$TMP/e_$tag" > "$TMP/e_$tag.out" 2>/dev/null; RC=$?
      if cmp -s "$TMP/e64.out" "$TMP/e_$tag.out" && [ "$RC" = "$RC64" ]; then
        ok "Elementbreite $tag: Ausgabe und rc gleich x86-64 ($(wc -l < "$TMP/e64.out") Zeilen)"
      else
        nok "Elementbreite $tag: Abweichung (rc $RC gegen $RC64)"
        diff "$TMP/e64.out" "$TMP/e_$tag.out" | head -20
      fi
    else
      nok "Elementbreite $tag: Uebersetzung fehlgeschlagen: $(head -2 "$TMP/err")"
    fi
  done
else
  nok "x86-64: Uebersetzung fehlgeschlagen"
fi


# --- F8: Zielname in der Meldung (ab Ziel 15 nicht mehr x86_64) ----------
for paar in "linux-i386" "linux-arm32"; do
  if bau "$SRC/rtc.lyx" "$TMP/u_$paar" "$paar"; then
    nok "$paar: LyxOS-only-Builtin wurde uebersetzt"
  elif grep -q -- "--target=$paar: 'sys_rtc_read' gibt es nur" "$TMP/err"; then
    ok "$paar: Meldung nennt den Zielnamen $paar"
  else
    nok "$paar: Meldung ohne Zielnamen: $(head -1 "$TMP/err")"
  fi
done

# --- F3: futex_waitv (keine time64-Variante hier) wird beim Namen abgewiesen ---
for paar in "linux-i386" "linux-arm32"; do
  if bau "$SRC/futex.lyx" "$TMP/f_$paar" "$paar"; then
    nok "$paar: sys_futex wurde uebersetzt"
  elif grep -q "sys_futex_waitv" "$TMP/err"; then
    ok "$paar: sys_futex_waitv beim Namen abgewiesen"
  else
    nok "$paar: sys_futex_waitv ohne Namen abgewiesen: $(head -1 "$TMP/err")"
  fi
done

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
