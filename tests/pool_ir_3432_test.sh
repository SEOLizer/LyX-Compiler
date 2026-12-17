#!/usr/bin/env bash
# tests/pool_ir_3432_test.sh — #3432 (1), IR-Weg (arm64, riscv64 unter qemu): StrNew
# und `new` im pool-Block holen ihren Speicher aus alloc() und gehen beim Blockende
# zurueck. Vorher: StrNew = IRO_ALLOC je Aufruf, ein mmap, nie freigegeben (1 Mio.
# Aufrufe zu 200 Byte sprengten unter ulimit -v 400 MB auf arm64 mit mmap-Fehler).
# Gemessen wird die WIRKUNG: der Lauf kommt unter der Grenze durch, und der frische
# Puffer bzw. das Objekt ist genullt. Gegenprobe: x86_64 liefert dasselbe Ergebnis.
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

cat > "$TMP/a.lyx" <<'EOF2'
import std.alloc;
type P = struct { x: int64; y: int64; z: int64; w: int64; };
fn main(): int64 {
  var s: int64 := 0;
  var kaputt: int64 := 0;
  for i := 0 to 999999 {
    pool {
      var b: pchar := StrNew(200);
      if (peek8(b + 199) != 0) { kaputt := kaputt + 1; }
      poke8(b + 199, 1);
      var p: P := new P();
      if (p.w != 0) { kaputt := kaputt + 1; }
      p.w := 9;
      s := s + 1;
    }
  }
  PrintLn(StrFromInt(s));
  PrintLn(StrFromInt(kaputt));
  return 0;
}
EOF2
SOLL="1000000|0|"
for t in x86 arm64 riscv; do
  case $t in x86) tg=""; run=(); lim=150000;; arm64) tg="--target=arm64"; run=("$QEMU_ARM64"); lim=400000;; riscv) tg="--target=riscv64"; run=("$QEMU_RISCV64"); lim=400000;; esac
  if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $tg a.lyx -o "$TMP/a_$t" ) >"$TMP/$t.log" 2>&1; then
    nok "[$t] uebersetzt nicht: $(grep -h -m1 -i error "$TMP/$t.log")"; continue
  fi
  aus="$( ( ulimit -v $lim; timeout 300 "${run[@]}" "$TMP/a_$t" ) 2>&1 | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ]; then ok "[$t] pool: StrNew/new unter $((lim/1000)) MB, genullt: [$aus]"
  else nok "[$t] [$aus] statt [$SOLL]"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
