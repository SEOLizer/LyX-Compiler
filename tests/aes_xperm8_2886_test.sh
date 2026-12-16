#!/bin/bash
# #2886 (a): AES-Runden ueber die XPERM8-S-Box (Zbkx) in std/crypto/aes.lyx.
#
# Gemessen wird der WERT (#1829):
#  - FIPS 197 C.1 / C.2 / C.3 (Block, Verschluesselung und Entschluesselung)
#    auf riscv64 MIT +zbkx (XPERM8-Pfad) und OHNE (Tabellenpfad), dazu x86-64.
#  - CBC-128/-256 gegen `openssl enc` (unabhaengige Erwartung), riscv64 mit +zbkx.
#  - alle 256 Werte der Tabelle: aes_xperm8 gegen SubByte/InvSubByte (Test in
#    tests/xperm8_table_2886_test.sh, hier nicht wiederholt).
# Nicht gemessen (benannt): die Schluesselexpansion nutzt weiter SubByte (die
# Tabelle), weil sie auf dem Schluessel rechnet; die Ausnahme steht in folge.md.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
if ! command -v openssl >/dev/null 2>&1; then echo "SKIP: kein openssl"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

KEY128=$(python3 -I -c 'print(bytes(range(16)).hex())')
KEY256=$(python3 -I -c 'print(bytes(range(32)).hex())')
PT=$(python3 -I -c 'print(bytes(i*17 for i in range(16)).hex())')
IV=$(python3 -I -c 'print(bytes(range(16,32)).hex())')
CBC128=$(python3 -I -c 'import sys; sys.stdout.buffer.write(bytes((i*7)&255 for i in range(37)))' | openssl enc -aes-128-cbc -K "$KEY128" -iv "$IV" -nosalt 2>/dev/null | od -An -v -tx1 | tr -d ' \n')
CBC256=$(python3 -I -c 'import sys; sys.stdout.buffer.write(bytes((i*7)&255 for i in range(37)))' | openssl enc -aes-256-cbc -K "$KEY256" -iv "$IV" -nosalt 2>/dev/null | od -An -v -tx1 | tr -d ' \n')
[ -n "$CBC128" ] && [ -n "$CBC256" ] || { echo "FAIL openssl liefert keine Erwartung"; exit 1; }

cat > "$T/xp.lyx" <<'LYX'
import std.crypto.aes;
import std.io;

fn hex(p: int64, n: int64) {
  var zif: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(p + i);
    PrintChar(peek8((zif as int64) + ((b >> 4) & 15)));
    PrintChar(peek8((zif as int64) + (b & 15)));
    i := i + 1;
  }
  PrintStr("\n");
}

fn main(): int64 {
  var key: pchar := alloc(32) as pchar;
  var iv: pchar := alloc(16) as pchar;
  var pt: pchar := alloc(64) as pchar;
  var ct: pchar := alloc(128) as pchar;
  var back: pchar := alloc(128) as pchar;
  var ek: pchar := alloc(256) as pchar;
  var blk: pchar := alloc(16) as pchar;
  var i: int64 := 0;
  while (i < 32) { poke8((key as int64) + i, i); i := i + 1; }
  i := 0; while (i < 16) { poke8((iv as int64) + i, 16 + i); i := i + 1; }
  i := 0; while (i < 37) { poke8((pt as int64) + i, (i * 7) & 255); i := i + 1; }

  // FIPS 197 C.1 (128), C.2 (192), C.3 (256): Block Enc/Dec mit Klartext 00112233..ff
  AES128KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, i * 17); i := i + 1; }
  AESEncryptBlockWithKey(blk, ek, 10);
  PrintStr("B128 "); hex(blk as int64, 16);
  AESDecryptBlockWithKey(blk, ek, 10);
  PrintStr("R128 "); hex(blk as int64, 16);

  AES192KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, i * 17); i := i + 1; }
  AESEncryptBlockWithKey(blk, ek, 12);
  PrintStr("B192 "); hex(blk as int64, 16);
  AESDecryptBlockWithKey(blk, ek, 12);
  PrintStr("R192 "); hex(blk as int64, 16);

  AES256KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, i * 17); i := i + 1; }
  AESEncryptBlockWithKey(blk, ek, 14);
  PrintStr("B256 "); hex(blk as int64, 16);
  AESDecryptBlockWithKey(blk, ek, 14);
  PrintStr("R256 "); hex(blk as int64, 16);

  // CBC-128 und CBC-256 gegen openssl (Schluessel 00..0f bzw. 00..1f, IV 10..1f)
  var n: int64 := AES128CBCEncrypt(key, iv, pt, 37, ct);
  PrintStr("C128 "); hex(ct as int64, n);
  var m: int64 := AES128CBCDecrypt(key, iv, ct, n, back);
  PrintStr("D128 "); PrintInt(m); PrintStr(" "); hex(back as int64, 37);
  n := AES256CBCEncrypt(key, iv, pt, 37, ct);
  PrintStr("C256 "); hex(ct as int64, n);
  m := AES256CBCDecrypt(key, iv, ct, n, back);
  PrintStr("D256 "); PrintInt(m); PrintStr(" "); hex(back as int64, 37);
  return 0;
}
LYX

# Erwartung: FIPS-Vektoren (Standard), CBC aus openssl, Rueckweg = Klartext
PTX=$(python3 -I -c 'print(bytes((i*7)&255 for i in range(37)).hex())')
EXP=$(printf 'B128 69c4e0d86a7b0430d8cdb78070b4c55a\nR128 00112233445566778899aabbccddeeff\nB192 dda97ca4864cdfe06eaf70a0ec0d7191\nR192 00112233445566778899aabbccddeeff\nB256 8ea2b7ca516745bfeafc49904b496089\nR256 00112233445566778899aabbccddeeff\nC128 %s\nD128 37 %s\nC256 %s\nD256 37 %s\n' "$CBC128" "$PTX" "$CBC256" "$PTX")

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbkx "$T/xp.lyx" -o "$T/xp.zbkx" > "$T/l.log" 2>&1 || { echo "FAIL +zbkx uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/xp.lyx" -o "$T/xp.base" > "$T/l.log" 2>&1 || { echo "FAIL rv64 uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" "$T/xp.lyx" -o "$T/xp.x86" > "$T/l.log" 2>&1 || { echo "FAIL x86 uebersetzt nicht"; exit 1; }

got_zbkx=$( ( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64,zbkx=true "$T/xp.zbkx" 2>/dev/null ) )
got_base=$( ( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64 "$T/xp.base" 2>/dev/null ) )
got_x86=$( ( ulimit -c 0; timeout 60 "$T/xp.x86" 2>/dev/null ) )
[ "$got_zbkx" = "$EXP" ] && pr ok "riscv64 mit +zbkx (XPERM8-Pfad): FIPS C.1/C.2/C.3 Block Enc+Dec, CBC-128/256 == openssl" || { pr no "riscv64 +zbkx weicht ab"; diff <(printf '%s\n' "$got_zbkx") <(printf '%s\n' "$EXP") | head -6; }
[ "$got_base" = "$EXP" ] && pr ok "riscv64 ohne Zusage (Tabellenpfad): gleiche Vektoren" || { pr no "riscv64 ohne Zusage weicht ab"; diff <(printf '%s\n' "$got_base") <(printf '%s\n' "$EXP") | head -6; }
[ "$got_x86" = "$EXP" ] && pr ok "x86-64: gleiche Vektoren" || { pr no "x86-64 weicht ab"; }

# Zusage UND Faehigkeit: das Erzeugnis MIT Zusage laeuft auf einer CPU OHNE zbkx
# (qemu -cpu rv64) durch den Tabellenpfad und liefert dieselben Vektoren; ein
# XPERM8-Befehl darf dort nicht ausgefuehrt werden (sonst SIGILL).
got_gate=$( ( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64 "$T/xp.zbkx" 2>/dev/null ) ); rc_gate=$?
[ "$got_gate" = "$EXP" ] && [ "$rc_gate" = 0 ] && pr ok "+zbkx-Erzeugnis auf CPU ohne zbkx: Gate faellt auf die Tabelle zurueck (gleiche Vektoren, rc 0)" || pr no "Gate ohne Faehigkeit: rc $rc_gate"
# Ausfuehrung des XPERM8-Pfads: qemu uebersetzt nur ausgefuehrte Bloecke; der
# Befehl muss im Uebersetzungslog stehen (in_asm), auf zbkx-CPU.
ZLOG="$T/inasm.log"
( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64,zbkx=true -d in_asm -D "$ZLOG" "$T/xp.zbkx" >/dev/null 2>&1 )
nx=$(grep -c "xperm8" "$ZLOG" 2>/dev/null); nx=${nx:-0}
[ "$nx" -ge 1 ] && pr ok "XPERM8 im Ausfuehrungslog (qemu in_asm, zbkx-CPU): $nx Zeilen" || pr no "XPERM8 nicht im Ausfuehrungslog"

# Am Erzeugnis: der XPERM8-Pfad steht nur mit Zusage im Erzeugnis (Befehlswort 0x28004033)
zaehle() { od -An -v -tx4 -w4 "$1" | tr -d ' ' | python3 -I -c '
import sys
m, v = int(sys.argv[1], 16), int(sys.argv[2], 16)
print(sum(1 for ln in sys.stdin if ln.strip() and (int(ln, 16) & m) == v))' "$2" "$3"; }
nz=$(zaehle "$T/xp.zbkx" 0xFE00707F 0x28004033); nb=$(zaehle "$T/xp.base" 0xFE00707F 0x28004033)
[ "$nz" -ge 1 ] && [ "$nb" = 0 ] && pr ok "XPERM8-Befehle: mit Zusage $nz, ohne $nb" || pr no "XPERM8-Befehle: mit $nz, ohne $nb"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-Runden ueber XPERM8 (#2886 a)"
