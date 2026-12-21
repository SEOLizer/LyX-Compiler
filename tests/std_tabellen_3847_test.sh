#!/usr/bin/env bash
# tests/std_tabellen_3847_test.sh -- #3847: die Rundentabellen von SHA-256/512, MD4,
# CRC32 und der AES-S-Box stehen als Konstantenfelder im Datenbereich, jedes Feld nur
# mit Werten bis 32 Bit (arm-cm/esp32: int64 ist dort ein Wort).
#
# Gemessen wird
#  (1) die WIRKUNG: ein Probeprogramm rechnet CRC32("123456789"), SHA-256("abc"),
#      SHA-512("abc"), MD4("abc") und AES-128 (FIPS 197 C.1) und meldet je
#      Verfahren ein Bit bei falschem Ergebnis; 0 heisst alles richtig. Ziele:
#      x86-64, arm64, riscv64, wasm32 (node), arm-cm4 (qemu, Semihosting) und
#      esp32 (Xtensa-Huelle). Auf arm-cm4/esp32 gibt es kein alloc und int64 ist ein
#      Wort: dort laufen SHA/MD4/AES nicht; gemessen werden der START mit allen
#      Units, CRC32 und der Inhalt der fuenf Tabellen an Ort und Stelle (q.lyx).
#  (2) das ERZEUGNIS: die Tabellen stehen als Bytefolge im Abbild (zwei
#      aufeinanderfolgende Plaetze je Tabelle, acht Byte je Platz). Vor dem Fix
#      fehlte die Folge: die Werte steckten als Befehlsoperanden im Code.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.zlib;
import std.crypto.sha256;
import std.crypto.sha512;
import std.crypto.md4;
import std.crypto.aes;
import std.crypto.aescore;
import std.crypto.aes_xperm8;

fn nib(c: int64): int64 {
  if (c >= 97) { return c - 87; }
  return c - 48;
}

// n Byte ab buf gegen eine Hexfolge
fn gleich(buf: int64, hex: pchar, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) {
    var soll: int64 := nib(hex[i * 2] as int64) * 16 + nib(hex[i * 2 + 1] as int64);
    if (peek8(buf + i) != soll) { return 0; }
    i += 1;
  }
  return 1;
}

fn main(): int64 {
  var m: int64 := 0;
  var o: int64 := alloc(256);
  var abc: pchar := "abc"c;
  if (CRC32("123456789"c, 9) != 0xCBF43926) { m := m | 1; }
  SHA256(abc as int64, 3, o);
  if (gleich(o, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"c, 32) == 0) { m := m | 2; }
  Sha512(abc as int64, 3, o);
  if (gleich(o, "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"c, 64) == 0) { m := m | 4; }
  MD4(abc as int64, 3, o);
  if (gleich(o, "a448017aaf21d8525fc10ae87aa6729d"c, 16) == 0) { m := m | 8; }
  // AES-128 nach FIPS 197 C.1
  var key: int64 := alloc(16);
  var st: int64 := alloc(16);
  var rk: int64 := alloc(240);
  var i: int64 := 0;
  while (i < 16) { poke8(key + i, i); poke8(st + i, i * 17); i += 1; }
  AesCoreKeyExpand(key, 16, rk);
  AesCoreEncBlock(st, rk, 10);
  if (gleich(st, "69c4e0d86a7b0430d8cdb78070b4c55a"c, 16) == 0) { m := m | 16; }
  PrintInt(m); PrintLn(""c);
  return m;
}
LYX

# Fuer arm-cm4/esp32: dort gibt es kein alloc, SHA/MD4/AES laufen nicht. Gemessen
# wird CRC32 (rechnet ohne alloc, liest die Tabelle) und der START mit allen Units
# (vorher BKPT/Absturz in den Anfangswerten); die Tabellen selbst prueft (2) am
# Abbild. Das Ergebnis ist m + 40, damit "main lief nicht" (Exitcode 0) auffaellt.
cat > "$TMP/q.lyx" <<'LYX'
import std.io;
import std.zlib;
import std.crypto.sha256;
import std.crypto.sha512;
import std.crypto.md4;
import std.crypto.aes;
import std.crypto.aescore;
import std.crypto.aes_xperm8;

fn pCrc(): int64 { if (CRC32("123456789"c, 9) != 0xCBF43926) { return 1; } return 0; }

fn main(): int64 {
  var m: int64 := pCrc() + 40;
  PrintInt(m); PrintLn(""c);
  return m;
}
LYX
grep -v 'PrintInt\|import std.io' "$TMP/q.lyx" > "$TMP/qe.lyx"   # esp32: kein Druck, Ergebnis ueber den Exitcode

uebersetze() { # ziel ausgabe [quelle]
  local zl=(); [ "$1" != x86_64 ] && zl=(--target="$1")
  (cd "$ROOT" && ulimit -v 8000000 && timeout 250 "$LYXC" --std-path="$ROOT" "${zl[@]}" "${3:-$TMP/p.lyx}" -o "$2" >"$2.log" 2>&1)
}

pruefe() { # name erhalten [erwartet]
  local got="$2" soll="${3:-0}"
  if [ "$got" = "$soll" ]; then ok "$1: Ergebnis $got"; else no "$1" "Ausgabe '$got' ($soll erwartet)"; fi
}

for z in x86_64 arm64 riscv64; do
  if ! uebersetze "$z" "$TMP/p.$z"; then no "$z" "uebersetzt nicht: $(grep -m1 -i error "$TMP/p.$z.log")"; continue; fi
  q=""; [ "$z" = arm64 ] && q="${QEMU_ARM64:-}"; [ "$z" = riscv64 ] && q="${QEMU_RISCV64:-}"
  if [ "$z" != x86_64 ] && { [ -z "$q" ] || ! command -v "$q" >/dev/null; }; then echo "SKIP $z: qemu fehlt"; continue; fi
  pruefe "$z" "$(timeout 60 $q "$TMP/p.$z" 2>&1 | tail -n1)" 0
done

# wasm32: main liefert den Wert, der Wirt druckt ihn
NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then echo "SKIP wasm32: kein node"; else
  if ! uebersetze wasm32 "$TMP/p.wasm"; then no wasm32 "uebersetzt nicht: $(grep -m1 -i error "$TMP/p.wasm.log")"; else
    cat > "$TMP/w.mjs" <<'JS'
import fs from "node:fs";
const bytes = fs.readFileSync(process.argv[2]);
const mod = await WebAssembly.compile(bytes);
const imports = {};
for (const i of WebAssembly.Module.imports(mod)) { (imports[i.module] ??= {})[i.name] = () => 0n; }
const inst = await WebAssembly.instantiate(mod, imports);
console.log(String(BigInt(inst.exports.main())));
JS
    pruefe wasm32 "$(timeout 60 "$NODE" "$TMP/w.mjs" "$TMP/p.wasm" 2>&1 | tail -n1)" 0
  fi
fi

# arm-cm4 (Semihosting-Ausgabe)
QARM="$(command -v qemu-system-arm || true)"
if uebersetze arm-cm4 "$TMP/p.cm" "$TMP/q.lyx"; then
  if [ -z "$QARM" ]; then echo "SKIP arm-cm4: qemu-system-arm fehlt"; else
    got="$(timeout 20 "$QARM" -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/p.cm" 2>&1 </dev/null | tr -d '\r' | awk '/^qemu/ {exit} NF {print}' | tail -n1)"
    pruefe arm-cm4 "$got" 40
  fi
else no arm-cm4 "uebersetzt nicht: $(grep -m1 -i error "$TMP/p.cm.log")"; fi

# esp32 ueber die Xtensa-Huelle: Rueckgabewert = Exitcode
if uebersetze esp32 "$TMP/p.esp" "$TMP/qe.lyx"; then
  if [ -z "$QEMU_XTENSA" ] || ! python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/p.esp" "$TMP/p.esprun" >/dev/null 2>&1; then echo "SKIP esp32: Emulator/Huelle fehlt"; else
    (cd "$TMP" && timeout 60 "$QEMU_XTENSA" "$TMP/p.esprun" >/dev/null 2>&1); rc=$?
    pruefe esp32 "$rc" 40
  fi
else no esp32 "uebersetzt nicht: $(grep -m1 -i error "$TMP/p.esp.log")"; fi

# --- (2) Erzeugnis: jede Tabelle ganz, samt Kopf {cap,len}, als Bytefolge im Abbild
# jedes Ziels (Plaetze acht Byte breit, auch auf arm-cm4/esp32). Die Werte kommen
# aus dem Quelltext der stdlib (CRC/SHA/AES) bzw. aus der Rechnung nach RFC 1320
# (MD4); vor dem Fix fehlte die Folge: die Werte steckten als Befehlsoperanden im
# Code oder entstanden erst zur Laufzeit im Heap.
python3 -I - "$ROOT" "$TMP"/p.x86_64 "$TMP"/p.arm64 "$TMP"/p.riscv64 "$TMP"/p.cm "$TMP"/p.esp <<'PY' > "$TMP/erz.txt" 2>&1
import re, struct, sys
root = sys.argv[1]
def blob(w): return struct.pack("<QQ", len(w), len(w)) + b"".join(struct.pack("<Q", x) for x in w)
def feld(datei, name):
    s = open(root + "/std/" + datei).read()
    m = re.search(r"con " + name + r": \[(\d+)\]int64 := \[(.*?)\];", s, re.S)
    w = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]+", m.group(2))]
    assert len(w) == int(m.group(1)) and max(w) <= 0xFFFFFFFF, (name, len(w))
    return w
tab = {
  "SHA-256 K (64)":   blob(feld("crypto/sha256.lyx", "_sha256KW")),
  "SHA-512 K (160)":  blob(feld("crypto/sha512.lyx", "_s512KW")),
  "CRC32 (256)":      blob(feld("zlib.lyx", "_zlibCrcKonst")),
  "AES-S-Box (64)":   blob(feld("crypto/aes_xperm8.lyx", "_xpSbox")),
}
rev = lambda i: ((i & 1) << 3) | ((i & 2) << 1) | ((i & 4) >> 1) | ((i & 8) >> 3)
tab["MD4 K (48)"] = blob(list(range(16)) + [(i % 4) * 4 + i // 4 for i in range(16)] + [rev(i) for i in range(16)])
tab["MD4 S (48)"] = blob([3, 7, 11, 19] * 4 + [3, 5, 9, 13] * 4 + [3, 9, 11, 15] * 4)
# bekannte Eckwerte, damit die Quelle nicht nur mit sich selbst verglichen wird
def crc(n):
    c = n
    for _ in range(8): c = (c >> 1) ^ 0xEDB88320 if c & 1 else c >> 1
    return c
assert feld("zlib.lyx", "_zlibCrcKonst") == [crc(n) for n in range(256)], "CRC32-Tabelle weicht von der Rechnung ab"
assert feld("crypto/sha256.lyx", "_sha256KW")[63] == 0xc67178f2 and feld("zlib.lyx", "_zlibCrcKonst")[255] == 0x2d02ef8d
assert feld("crypto/sha512.lyx", "_s512KW")[159] == 0x4a475817 and feld("crypto/aes_xperm8.lyx", "_xpSbox")[63] == 0x16bb54b0
for pfad in sys.argv[2:]:
    d = open(pfad, "rb").read()
    for n, f in tab.items():
        print(("ok " if f in d else "fehlt ") + pfad.rsplit(".", 1)[1] + " " + n)
PY
while read -r st ziel name; do
  [ "$st" = ok ] && ok "Erzeugnis $ziel: $name im Datenbereich" || no "Erzeugnis $ziel" "$name fehlt als Bytefolge ($st $name)"
done < "$TMP/erz.txt"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
