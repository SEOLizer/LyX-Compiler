#!/bin/bash
# #2886 (c), Nachweis-Teil: std/crypto/sha512.lyx auf riscv64 unter qemu, ohne
# Zknh. SHA-512 hat auf riscv KEINE Builtin-Form (die Zknh-Befehle SHA512SIG0/1,
# SHA512SUM0/1 sind noch nicht eingehaengt, Folge in folge.md); gemessen wird
# also die Software-Kompression auf dem riscv-Erzeugnis. Erwartung: Python
# hashlib (unabhaengig), Nachrichten wie in tests/sha512_test.sh, Laengen um die
# Blockgrenzen (0, 3, 111, 112, 127, 128, 129, 1000) fuer SHA-512 und SHA-384.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if ! command -v python3 >/dev/null 2>&1; then echo "SKIP: kein python3 (unabhaengige Erwartung fehlt)"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

python3 -I - > "$T/erwartet.txt" <<'PY'
import hashlib
for alg in (hashlib.sha512, hashlib.sha384):
    for n in (0, 3, 111, 112, 127, 128, 129, 1000):
        m = b"abc" if n == 3 else bytes((i * 7 + 1) & 255 for i in range(n))
        print(alg(m).hexdigest())
PY
[ -s "$T/erwartet.txt" ] || { echo "FAIL python3 liefert keine Erwartung"; exit 1; }

cat > "$T/s.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.crypto.sha512;

fn hex(out: int64, n: int64): void {
  var d: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(out + i);
    PrintChar(StrCharAt(d, (b >> 4) & 15)); PrintChar(StrCharAt(d, b & 15));
    i := i + 1;
  }
  PrintLn("");
}

fn eins(n: int64, lang: int64): void {
  var m: int64 := alloc(n + 4);
  var i: int64 := 0;
  while (i < n) { poke8(m + i, (i * 7 + 1) & 255); i := i + 1; }
  if (n == 3) { poke8(m, 97); poke8(m + 1, 98); poke8(m + 2, 99); }
  var ctx: int64 := alloc(Sha512CtxSize());
  var out: int64 := alloc(64);
  if (lang == 512) { Sha512Init(ctx); } else { Sha384Init(ctx); }
  Sha512Update(ctx, m, n);
  if (lang == 512) { Sha512Final(ctx, out); } else { Sha384Final(ctx, out); }
  hex(out, lang / 8);
}

fn main(): int64 {
  var lens: int64 := 0;
  while (lens < 2) {
    var n: int64 := 0;
    while (n < 8) {
      var sz: int64 := 0;
      if (n == 0) { sz := 0; } else if (n == 1) { sz := 3; } else if (n == 2) { sz := 111; }
      else if (n == 3) { sz := 112; } else if (n == 4) { sz := 127; } else if (n == 5) { sz := 128; }
      else if (n == 6) { sz := 129; } else { sz := 1000; }
      if (lens == 0) { eins(sz, 512); } else { eins(sz, 384); }
      n += 1;
    }
    lens += 1;
  }
  return 0;
}
LYX

if ! ( ulimit -v 4000000; "$LYXC" --std-path="$REPO" --target=riscv64 "$T/s.lyx" -o "$T/s.rv" ) > "$T/l.log" 2>&1; then
  echo "FAIL riscv64 uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1
fi
if ! ( ulimit -v 4000000; "$LYXC" --std-path="$REPO" "$T/s.lyx" -o "$T/s.x86" ) > "$T/l.log" 2>&1; then
  echo "FAIL x86-64 uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1
fi

if [ -z "$QEMU_RISCV64" ]; then
  echo "HINWEIS: kein qemu-riscv64 -- riscv-Teil nicht gemessen (kein Gruen)"
else
  GOT=$( ( ulimit -c 0; ulimit -v 2000000; timeout 120 "$QEMU_RISCV64" -cpu rv64 "$T/s.rv" 2>/dev/null ) )
  if [ "$GOT" = "$(cat "$T/erwartet.txt")" ]; then pr ok "riscv64 unter qemu (rv64, ohne Zusage): SHA-512/384 == hashlib, 16 Digests"
  else pr no "riscv64: Digests weichen von hashlib ab"; diff <(printf '%s\n' "$GOT") "$T/erwartet.txt" | head -6; fi
fi
GOT=$( ( ulimit -c 0; ulimit -v 2000000; timeout 120 "$T/s.x86" 2>/dev/null ) )
if [ "$GOT" = "$(cat "$T/erwartet.txt")" ]; then pr ok "x86-64: SHA-512/384 == hashlib, 16 Digests"
else pr no "x86-64: Digests weichen von hashlib ab"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: SHA-512/384 auf riscv64 gegen hashlib (#2886 c, ohne Zknh)"
