#!/usr/bin/env bash
# tests/xtensa_adressen_test.sh — Adressen von Locals und Globals auf xtensa (#3157).
#
# IRO_LOAD_LOCAL_ADDR (63, `@x` auf ein Local) und IRO_LOAD_GLOBAL_ADDR (66, `@g`
# auf eine Modulvariable) waren auf xtensa nicht umgesetzt; der Emitter brach
# dort laut ab. Ohne diese beiden Adressen lassen sich schmale Speicherzugriffe
# (peek8/poke8/peek16/poke16) aus Lyx nicht messen, weil die Zeiger fehlen.
#
# Gemessen wird der WERT, nicht das Vorhandensein: der Zeiger aus `@x` zeigt auf
# den Slot des Locals, der Zeiger aus `@g` auf das Datenwort der Modulvariable.
# Ausgefuehrt unter qemu-xtensa ueber tests/lib/xtensa_huelle.py.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

ulimit -c 0
PASS=0; FAIL=0

. "$(dirname "$0")/lib/qemu.sh"   # #2048: beide Paketnamen
QEMU="$QEMU_XTENSA"
HUELLE="$ROOT/tests/lib/xtensa_huelle.py"
if [ -z "$QEMU" ]; then
  echo "HINWEIS: qemu-xtensa-static fehlt — es wird nur uebersetzt, nicht ausgefuehrt."
fi

run() { # name, quelltext, erwarteter exit-code
  printf "%s" "$2" > "$TMP/c.lyx"
  if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" --target=esp32 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m1 -iE 'error|Builtin-ID|Opcode' "$TMP/c.log")"
    FAIL=$((FAIL+1)); return
  fi
  if [ -z "$QEMU" ]; then echo "PASS $1 (nur uebersetzt)"; PASS=$((PASS+1)); return; fi
  if ! python3 "$HUELLE" "$TMP/c.elf" "$TMP/c.run" >/dev/null 2>&1; then
    echo "FAIL $1: Huelle konnte das Abbild nicht umpacken"
    FAIL=$((FAIL+1)); return
  fi
  timeout 60 "$QEMU" "$TMP/c.run" >/dev/null 2>&1; local rc=$?
  if [ "$rc" -eq "$3" ]; then echo "PASS $1 (=$rc)"; PASS=$((PASS+1))
  else echo "FAIL $1: exit=$rc erwartet $3"; FAIL=$((FAIL+1)); fi
}

# --- IRO_LOAD_LOCAL_ADDR (63): `@x` zeigt auf den Slot des Locals ----------
# Schreiben ueber den Zeiger, Lesen ueber den Namen: die Adresse ist die echte.
run "local_adresse_schreiben" 'fn main(): int64 { var x: int64 := 0; var p: int64 := @x; poke8(p, 42); return x; }' 42
# Lesen ueber den Zeiger nach Schreiben ueber den Namen.
run "local_adresse_lesen"     'fn main(): int64 { var x: int64 := 42; var p: int64 := @x; return peek8(p); }' 42

# --- IRO_LOAD_GLOBAL_ADDR (66): `@g` zeigt auf das Datenwort der Modulvariable
run "global_adresse_schreiben" 'var g: int64 := 0; fn main(): int64 { var p: int64 := @g; poke8(p, 42); return g; }' 42
run "global_adresse_lesen"     'var g: int64 := 42; fn main(): int64 { var p: int64 := @g; return peek8(p); }' 42

# --- Schmale Zugriffe ueber den Zeiger: Wert, Grenzen, Nachbarn -------------
# Little-endian: Byte 0 ist das niederwertigste. 0x11223344 hat also die Bytes
# 44 33 22 11. Jeder Test schreibt ueber den Zeiger und liest ueber den Namen
# (oder umgekehrt) — geprueft wird der WERT, nicht die Uebersetzung.
# L8UI: vorzeichenlos. 0xFF muss als 255 zurueckkommen, nicht als -1.
run "l8_vorzeichenlos"   'fn main(): int64 { var x: int64 := 0; var p: int64 := @x; poke8(p, 255); if peek8(p) == 255 { return 42; } return 1; }' 42
# S8I schreibt genau EIN Byte und laesst die Nachbarn stehen.
run "s8_byte0"           'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke8(p, 170); return x & 255; }' 170
run "s8_byte1"           'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke8(p + 1, 170); return (x >> 8) & 255; }' 170
run "s8_nachbar_unten"   'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke8(p + 1, 170); return x & 255; }' 68
run "s8_nachbar_oben"    'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke8(p + 1, 170); return (x >> 16) & 255; }' 34
run "s8_byte3"           'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke8(p + 3, 255); if ((x >> 24) & 255) == 255 { return 42; } return 1; }' 42
# L16UI: vorzeichenlos, Halbwort = zwei Bytes, Versatz in Halbwoertern.
run "l16_vorzeichenlos"  'fn main(): int64 { var x: int64 := 0; var p: int64 := @x; poke16(p, 65535); if peek16(p) == 65535 { return 42; } return 1; }' 42
# S16I schreibt zwei Bytes; das obere Halbwort bleibt stehen.
run "s16_unten"          'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke16(p, 48879); if (x & 65535) == 48879 { return 42; } return 1; }' 42
run "s16_oben"           'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke16(p + 2, 48879); if ((x >> 16) & 65535) == 48879 { return 42; } return 1; }' 42
run "s16_oben_unten_bleibt" 'fn main(): int64 { var x: int64 := 0x11223344; var p: int64 := @x; poke16(p + 2, 48879); if (x & 65535) == 13124 { return 42; } return 1; }' 42
# Globale Variable: dieselben Zugriffe ueber @g.
run "global_s8_nachbar"  'var g: int64 := 0x11223344; fn main(): int64 { var p: int64 := @g; poke8(p + 1, 170); if g == 0x1122AA44 { return 42; } return 1; }' 42
run "global_s16_l16"     'var g: int64 := 0; fn main(): int64 { var p: int64 := @g; poke16(p, 48879); if peek16(p) == 48879 { return 42; } return 1; }' 42

# --- ISA-Gegenprobe: Kodierung gegen Bitfelder aus dem Xtensa-ISA-Handbuch ---
# qemu dekodiert den ausgefuehrten Code selbst (-d in_asm), unabhaengig vom
# Emitter. Das Python-Stueck liest die Befehlsbytes dagegen NACH HANDBUCH:
# RRI8 = op0 b0[3:0] (2), t b0[7:4], s b1[3:0], r b1[7:4], imm8 b2.
# r: L8UI=0, L16UI=1, S8I=4, S16I=5. Der Versatz ist bei L16UI/S16I imm8*2.
# Verglichen werden Mnemonik, Register und Versatz je ausgefuehrtem Befehl.
ISA_PROG='fn main(): int64 { var x: int64 := 0; var p: int64 := @x; poke8(p, 170); poke16(p, 48879); if peek16(p) == 48879 { if peek8(p) == 47 { return 42; } } return 1; }'
printf "%s" "$ISA_PROG" > "$TMP/isa.lyx"
if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/isa.lyx" --target=esp32 -o "$TMP/isa.elf" >"$TMP/isa.log" 2>&1) \
   && python3 "$HUELLE" "$TMP/isa.elf" "$TMP/isa.run" >/dev/null 2>&1; then
  if [ -z "$QEMU" ]; then
    echo "HINWEIS: ISA-Gegenprobe braucht qemu-xtensa — uebersprungen"
  elif python3 - "$TMP/isa.run" "$QEMU" <<'PY'
import re, subprocess, sys
run, qemu = sys.argv[1], sys.argv[2]
BASE = 0x400000                     # Huelle: Code liegt bei BASE + HDR, Datei bei 0
trace = subprocess.run([qemu, "-d", "in_asm", run], capture_output=True, text=True, timeout=60)
text = trace.stdout + trace.stderr
rx = re.compile(r"^0x([0-9a-f]+):\s+(\S+)\s+(.*)$", re.M)
mnem = {0: "l8ui", 1: "l16ui", 4: "s8i", 5: "s16i"}
gesehen = {}
fehler = []
with open(run, "rb") as f:
    data = f.read()
for m in rx.finditer(text):
    addr, name, ops = int(m.group(1), 16), m.group(2), m.group(3)
    if name not in ("l8ui", "l16ui", "s8i", "s16i"):
        continue
    b = data[addr - BASE:addr - BASE + 3]
    op0, t, s, r, imm8 = b[0] & 0xF, b[0] >> 4, b[1] & 0xF, b[1] >> 4, b[2]
    if op0 != 2 or mnem.get(r) != name:
        fehler.append("%s: Bytes %s dekodieren nach op0=%d r=%d, qemu sagt %s" % (hex(addr), b.hex(), op0, r, name))
        continue
    fach = imm8 * 2 if name in ("l16ui", "s16i") else imm8
    erwartet = "a%d, a%d, %d" % (t, s, fach)
    if ops.strip() != erwartet:
        fehler.append("%s: %s %s, Handbuch: %s" % (hex(addr), name, ops.strip(), erwartet))
    gesehen[name] = gesehen.get(name, 0) + 1
for n in ("l8ui", "s8i", "l16ui", "s16i"):
    if gesehen.get(n, 0) == 0:
        fehler.append("%s wurde nicht ausgefuehrt — die Gegenprobe deckt ihn nicht ab" % n)
for f in fehler:
    print("  " + f)
print("ISA-Befehle geprueft: " + ", ".join("%s=%d" % (k, v) for k, v in sorted(gesehen.items())))
sys.exit(1 if fehler else 0)
PY
  then echo "PASS isa_kodierung_schmal"; PASS=$((PASS+1))
  else echo "FAIL isa_kodierung_schmal"; FAIL=$((FAIL+1)); fi
else
  echo "FAIL isa_kodierung_schmal: Programm uebersetzt nicht: $(head -1 "$TMP/isa.log")"; FAIL=$((FAIL+1))
fi

# --- Builtin 16 (IntToStr) mit Bump-Block im Datenbereich (#3157) ----------
# Jeder Aufruf bekommt einen FRISCHEN Abschnitt des Blocks: zwei Ergebnisse, die
# gleichzeitig leben, ueberschreiben einander nicht. Ist der Block voll, bricht
# das Programm mit ILL ab (rc 132), statt still einen fremden Abschnitt zu nehmen.
run "intts_erste_stelle" 'fn main(): int64 { var s: pchar := IntToStr(42); return StrCharAt(s, 0) - 10; }' 42
run "intts_zweite_stelle" 'fn main(): int64 { var s: pchar := IntToStr(42); return StrCharAt(s, 1) - 8; }' 42
run "intts_laenge"       'fn main(): int64 { return StrLen(IntToStr(12345)) + 37; }' 42
run "intts_null"         'fn main(): int64 { var s: pchar := IntToStr(0); return StrLen(s) + StrCharAt(s, 0) - 48 + 41; }' 42
run "intts_negativ"      'fn main(): int64 { return StrCharAt(IntToStr(0 - 5), 0) - 3; }' 42
run "intts_zwei_leben"   'fn main(): int64 { var a: pchar := IntToStr(11); var b: pchar := IntToStr(22); return StrCharAt(a, 0) - 49 + StrCharAt(b, 1) - 50 + 42; }' 42
run "intts_intmin"       'fn main(): int64 { var m: int64 := 0 - 2147483647; m := m - 1; return StrLen(IntToStr(m)) + 31; }' 42
# Die Stellen stehen in der richtigen Reihenfolge (907, nicht 709 oder 790),
# und das Vorzeichen steht vorne (-12, nicht 12-).
run "intts_stellenfolge" 'fn main(): int64 { var s: pchar := IntToStr(907); return (StrCharAt(s, 0) - 48) * 100 + (StrCharAt(s, 1) - 48) * 10 + StrCharAt(s, 2) - 48 - 865; }' 42
run "intts_vorzeichen"   'fn main(): int64 { var s: pchar := IntToStr(0 - 12); return StrCharAt(s, 0) - 45 + StrCharAt(s, 2) - 50 + 42; }' 42
run "intts_intmin_ziffer" 'fn main(): int64 { var m: int64 := 0 - 2147483647; m := m - 1; return StrCharAt(IntToStr(m), 10) - 48 + 34; }' 42
run "intts_viele_aufrufe_laut" 'fn main(): int64 { var i: int64 := 0; while i < 400 { var s: pchar := IntToStr(i); i := i + 1; } return 42; }' 132

# Ein Zeiger aus `@x` bleibt ueber einen Aufruf gueltig: der Stapelrahmen des
# Aufrufers steht waehrend des Aufrufs, der Unterprogramm-Schreibzugriff trifft
# den Slot des Locals.
run "adresse_an_unterprogramm" 'fn setz(p: int64): int64 { poke8(p, 42); return 0; } fn main(): int64 { var x: int64 := 0; setz(@x); return x; }' 42

# Gegenprobe der Meldung: eine ID, die auf esp32 noch fehlt, nennt Nummer und
# Issue #3157 -- und nicht das geschlossene #1281 aus der Zeit vor #3157.
printf '%s' 'fn main(): int64 { EPrintStrLn("x"c); return 0; }' > "$TMP/luecke.lyx"
(cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/luecke.lyx" --target=esp32 -o "$TMP/luecke.elf" >"$TMP/luecke.log" 2>&1)
if grep -q "Builtin-ID 13" "$TMP/luecke.log" && grep -q "#3157" "$TMP/luecke.log" && ! grep -q "#1281" "$TMP/luecke.log"; then
  echo "PASS luecke_meldet_3157"; PASS=$((PASS+1))
else
  echo "FAIL luecke_meldet_3157: $(head -1 "$TMP/luecke.log")"; FAIL=$((FAIL+1))
fi

# Bitgleichheit: ein Programm OHNE IntToStr und ohne @-Adresse ergibt dasselbe
# esp32-Abbild wie der gemessene Stand (sha256, zuletzt neu nach #4026: int64
# als Registerpaar). Die neuen
# Helfer und der Bump-Block kommen nur dazu, wenn das Modul sie braucht.
printf '%s' 'fn main(): int64 { var a: int64 := 20; var b: int64 := 22; return a + b; }' > "$TMP/ohne.lyx"
if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/ohne.lyx" --target=esp32 -o "$TMP/ohne.elf" >/dev/null 2>&1) \
   && [ "$(sha256sum "$TMP/ohne.elf" | cut -c1-64)" = "dde6538ccab31733d4ca83cf83a561ec3d55a40c4096f14ceae4b287e41e03bb" ]; then
  echo "PASS abbild_ohne_intts_unveraendert"; PASS=$((PASS+1))
else
  echo "FAIL abbild_ohne_intts_unveraendert: Abbild weicht vom Seed-Stand ab"; FAIL=$((FAIL+1))
fi

# #4026: Globals sind acht Byte breit, `@g` zeigt auf den vollen Wert (vorher
# Merker #2239, `@g` abgewiesen). Zwei Globals hintereinander: der Schreibzugriff
# ueber den Zeiger darf den Nachbarn nicht treffen.
printf '%s' 'var g: int64 := 5000000000; var h: int64 := 6000000000; fn main(): int64 { var p: int64 := @g; if (peek64(p) != 5000000000) { return 1; } poke64(p, 7000000000); if (g != 7000000000 || h != 6000000000) { return 2; } return 7; }' > "$TMP/m.lyx"
if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/m.lyx" --target=esp32 -o "$TMP/m.elf" >"$TMP/m.log" 2>&1); then
  echo "FAIL global_64bit: uebersetzt nicht: $(head -1 "$TMP/m.log")"; FAIL=$((FAIL+1))
elif [ -z "$QEMU_XTENSA" ]; then echo "PASS global_64bit uebersetzt"; PASS=$((PASS+1))
else
  python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/m.elf" "$TMP/m.run" >/dev/null
  timeout 60 "$QEMU_XTENSA" "$TMP/m.run" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 7 ]; then echo "PASS global_64bit"; PASS=$((PASS+1)); else echo "FAIL global_64bit: rc=$rc erwartet 7"; FAIL=$((FAIL+1)); fi
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
