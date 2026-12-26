#!/usr/bin/env bash
# tests/effekt_tabelle_3670_test.sh -- #3670: Effektspezifikation je Intrinsic.
# Jedes Builtin hat einen Eintrag, die Tabelle widerspricht dem seccomp-Filter
# nicht, und open/mmap/write/socket werden nach ihren Argumenten bewertet.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
W="$ROOT/tools/effekt_tabelle_pruefen.py"

if LYXC="$LYXC" python3 -I "$W" eintraege > "$TMP/o" 2>&1; then echo "PASS $(tail -1 "$TMP/o")"
else echo "FAIL Eintraege: $(cat "$TMP/o")"; FAIL=1; fi
# Gegenprobe: ein neues Builtin ohne Eintrag macht die Pruefung rot.
if ! LYXC="$LYXC" python3 -I "$W" eintraege neues_builtin_ohne_eintrag > "$TMP/o" 2>&1 \
   && grep -q 'ohne Eintrag: neues_builtin_ohne_eintrag' "$TMP/o"; then echo "PASS Builtin ohne Eintrag wird gemeldet"
else echo "FAIL Gegenprobe Eintrag: $(cat "$TMP/o")"; FAIL=1; fi
if command -v strace >/dev/null 2>&1; then
  if LYXC="$LYXC" python3 -I "$W" filter > "$TMP/o" 2>&1; then echo "PASS $(tail -1 "$TMP/o")"
  else echo "FAIL Filterabgleich: $(cat "$TMP/o")"; FAIL=1; fi
else echo "FAIL strace fehlt: Filterabgleich nicht messbar"; FAIL=1; fi

# menge NAME QUELLE ERWARTET: die Effektmenge ist genau ERWARTET.
menge() {
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  local ist
  ist="$(cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" --std-path="$ROOT" --effects -o "$1" 2>&1 | grep '^Effektmenge:')"
  if [ "$ist" = "Effektmenge: {$3}" ]; then echo "PASS $1: {$3}"
  else echo "FAIL $1: erwartet {$3}, ist: $ist"; FAIL=1; fi
}
o() { printf 'fn f(fl: int64): int64 { var fd: int64 := open("x"c, %s, 0); return fd; }\nfn main(): int64 { return f(0); }' "$1"; }
menge open_lesen      "$(o 'O_RDONLY')"               "fs.read"
menge open_unbekannt  "$(o 'fl')"                     "fs.read, fs.write, fs.create"
menge open_anlegen    "$(o 'O_WRONLY | O_CREAT')"     "fs.write, fs.create"
menge open_kuerzen    "$(o 'O_RDONLY | O_TRUNC')"     "fs.read, fs.write"
menge open_con        "con MODUS: int64 := O_RDWR;
$(o 'MODUS')"                                         "fs.read, fs.write"
menge open_funktion   "fn flags(): int64 { if (TARGET_IS_ARM64 != 0) { return 16384; } return 65536; }
$(o 'O_RDONLY | flags()')"                            "fs.read"
menge write_stdout    'fn main(): int64 { write(1, "x"c, 1); return 0; }'  "konsole"
menge write_datei     'fn main(): int64 { write(3, "x"c, 1); return 0; }'  "fs.write"
menge write_variabel  'fn f(d: int64) { write(d, "x"c, 1); }
fn main(): int64 { f(1); return 0; }'                 "fs.write"
# stdout-Ausnahme faellt, sobald ein Deskriptor umgelegt werden kann.
menge write_umgelegt  'fn main(): int64 { sys_dup2(3, 1); write(1, "x"c, 1); return 0; }' "fs.write, io.fd, konsole"
menge read_stdin      'fn main(): int64 { var p: int64 := 0; return read(0, p as pchar, 0); }' "fs.read"
menge mmap_anonym     'fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return 0; }' "memory.mmap"
menge mmap_geteilt    'fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 1, 3, 0); return 0; }' "fs.write, memory.mmap"
menge mmap_wx         'fn main(): int64 { var p: int64 := mmap(0, 4096, 7, 34, 0 - 1, 0); return 0; }' "memory.mmap, unbekannt"
menge socket_tcp      'fn main(): int64 { return sys_socket(2, 1, 0); }' "network.tcp.bind, network.tcp.connect"
menge socket_unix     'fn main(): int64 { return sys_socket(1, 1, 0); }' "network.unix"
menge ohne_effekt     'fn main(): int64 { return StrLen("abc"c); }' ""
# Ein eigenes `open` verdeckt das Builtin.
menge verdeckt        'fn open(a: pchar, b: int64, c: int64): int64 { return 1; }
fn main(): int64 { return open("x"c, 1, 0); }' ""

# Der Bericht aendert das Erzeugnis nicht.
printf 'fn main(): int64 { write(1, "x"c, 1); return 0; }\n' > "$TMP/g.lyx"
"$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g1" >/dev/null 2>&1
"$LYXC" "$TMP/g.lyx" --std-path="$ROOT" --effects -o "$TMP/g2" >/dev/null 2>&1
if cmp -s "$TMP/g1" "$TMP/g2"; then echo "PASS --effects laesst das Erzeugnis bytegleich"; else echo "FAIL Erzeugnis weicht ab"; FAIL=1; fi
exit $FAIL
