#!/usr/bin/env bash
# tests/fs_filesize_typ_2966_test.sh — #2966.
#
# FileSize ist ein COMPILER-BUILTIN (sema._regBuiltin("FileSize")). Die
# Fassung in std/fs.lyx wird darum nie gerufen -- sie wurde in #2966 auf
# `stat` umgestellt und war seitdem richtig, waehrend das Verhalten am
# Erzeugnis falsch blieb. Eine Markierung in der Unit-Fassung blieb in der
# Messung unsichtbar; erst ein Blick auf die Builtin-Registrierung erklaerte
# das.
#
# Die Emission steht an VIER Stellen, und alle vier hatten open + lseek:
#   codegen_x86.lyx           Handblock (x86-64, Standardweg)
#   ir_lower.lyx _fileSizeIR  arm64, riscv64 und die uebrigen IR-Ziele
#   emit_lyxos.lyx emitFileSize  lyxos
#   std/fs.lyx                die Unit-Fassung (toter Code, aber gepflegt)
#
# `open` auf ein Verzeichnis gelingt mit O_RDONLY, und was `lseek(SEEK_END)`
# darauf antwortet, ist weder Groesse noch Fehler: gemessen
# 9223372036854775807 (INT64_MAX) fuer /etc auf ext4 und -22 (EINVAL) fuer
# /tmp auf tmpfs. `alloc(FileSize(p))` fordert damit den ganzen Adressraum an.
#
# Gemessen wird hier der WERT auf jedem Objekttyp und auf jedem erreichbaren
# Ziel -- nicht die Ablehnungsmeldung und nicht das Vorhandensein eines
# Aufrufs: #1789 zeigt, dass "Opcode behandelt" nichts ueber "richtig
# behandelt" sagt.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorsuche an EINER Stelle
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Eine Datei mit bekannter Laenge, ein Verzeichnis, ein Gerät, ein FIFO.
printf '0123456789' > "$TMP/zehn.txt"
mkdir -p "$TMP/verz"
printf 'x' > "$TMP/verz/drin"
mkfifo "$TMP/rohr" 2>/dev/null || true

cat > "$TMP/p.lyx" <<LYX
unit main;
import std.io;
import std.string;
import std.fs;
fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }
fn main(): int64 {
    z("datei"c,      FileSize("$TMP/zehn.txt"c));
    z("datei-fast"c, FileSizeFast("$TMP/zehn.txt"c));
    z("verz"c,       FileSize("$TMP/verz"c));
    z("verz-fast"c,  FileSizeFast("$TMP/verz"c));
    z("verz-tmpfs"c, FileSize("/tmp"c));
    z("verz-ext"c,   FileSize("/etc"c));
    z("geraet"c,     FileSize("/dev/null"c));
    z("rohr"c,       FileSize("$TMP/rohr"c));
    z("fehlt"c,      FileSize("$TMP/gibtsnicht"c));
    // Die Wirkung, um die es geht: FileCopy nimmt FileSize als Typwaechter.
    var kopiert: int64 := 0;
    if (FileCopy("$TMP/zehn.txt"c, "$TMP/kopie.txt"c)) { kopiert := 1; }
    z("copy-datei"c, kopiert);
    z("copy-groesse"c, FileSize("$TMP/kopie.txt"c));
    var verzKopiert: int64 := 0;
    if (FileCopy("$TMP/verz"c, "$TMP/kopie2"c)) { verzKopiert := 1; }
    z("copy-verz"c, verzKopiert);
    return 0;
}
LYX

mess() {   # $1 Ziel-Suffix fuer die Ausgabe, $2.. lyxc-Argumente, letztes: Startbefehl
  local marke="$1"; shift
  local lauf="$1"; shift
  ( cd "$ROOT" && "$LYXC" "$TMP/p.lyx" --std-path=. "$@" -o "$TMP/p_$marke" ) > "$TMP/b_$marke.log" 2>&1
  if [ ! -s "$TMP/p_$marke" ]; then
    no "$marke: uebersetzt nicht: $(grep -iE 'error' "$TMP/b_$marke.log" | head -2 | tr '\n' ' ')"
    return 1
  fi
  ( cd "$TMP" && ulimit -v 8000000; timeout 120 $lauf "$TMP/p_$marke" ) > "$TMP/o_$marke" 2>&1
  local rc=$?
  rm -f "$TMP"/qemu_*.core "$ROOT"/qemu_*.core 2>/dev/null
  if [ $rc -ne 0 ]; then
    no "$marke: Lauf endet mit rc=$rc: $(tail -2 "$TMP/o_$marke" | tr '\n' ' ')"
    return 1
  fi
  return 0
}

pruef() {  # $1 Marke, $2 Schluessel, $3 Erwartung, $4 Text
  local ist
  ist="$(awk -F= -v k="$2" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/o_$1")"
  if [ "$ist" = "$3" ]; then ok "$4"; else no "$4: '$ist', erwartet '$3'"; fi
}

# ── x86-64: der Standardweg, Handblock in codegen_x86.lyx ────────────────
if mess x86 ""; then
  pruef x86 datei       "10" "x86: FileSize einer Datei mit 10 Byte ist 10"
  pruef x86 datei-fast  "10" "x86: FileSizeFast derselben Datei ist 10 -- die beiden Auskuenfte stimmen ueberein"
  pruef x86 verz        "-1" "x86: FileSize eines VERZEICHNISSES ist -1 (vorher INT64_MAX bzw. -22, je Dateisystem)"
  pruef x86 verz-fast   "-1" "x86: FileSizeFast eines Verzeichnisses ist -1 (vorher die st_size des Eintrags, etwa 4096)"
  pruef x86 verz-tmpfs  "-1" "x86: /tmp auf tmpfs ist -1 -- dort gab lseek -22 (EINVAL)"
  pruef x86 verz-ext    "-1" "x86: /etc auf ext4 ist -1 -- dort gab lseek INT64_MAX; derselbe Aufruf, zwei alte Antworten"
  pruef x86 geraet      "-1" "x86: /dev/null ist ein GERAET, also -1 -- vorher 0, und 0 ist eine gueltige Dateigroesse"
  pruef x86 rohr        "-1" "x86: ein FIFO ist -1"
  pruef x86 fehlt       "-1" "x86: ein fehlender Pfad ist -1 -- derselbe Wert, und das ist gewollt: beides heisst keine Auskunft"
  pruef x86 copy-datei  "1"  "x86: FileCopy kopiert eine regulaere Datei"
  pruef x86 copy-groesse "10" "x86: die Kopie ist 10 Byte gross -- die Groesse wird wirklich benutzt"
  pruef x86 copy-verz   "0"  "x86: FileCopy weist ein Verzeichnis ab, weil FileSize dort -1 meldet (die Wirkung aus #2966)"
fi

# ── arm64 und riscv64: derselbe IR-Weg (_fileSizeIR) ────────────────────
# Dazu kam die Luecke, an der die Umstellung zuerst scheiterte: Builtin-ID
# 229 (stat) war in beiden Linux-Backends nicht behandelt -- `stat()` war
# dort gar nicht uebersetzbar ("arm64: Builtin-ID 229 wird im Linux-Zweig
# nicht behandelt").
for paar in "arm64 $QEMU_ARM64" "riscv64 $QEMU_RISCV64"; do
  set -- $paar
  ziel="$1"; emu="${2:-}"
  if [ -z "$emu" ]; then
    echo "SKIP $ziel: kein Emulator gefunden (lib/qemu.sh)"
    continue
  fi
  if mess "$ziel" "$emu" --target="$ziel"; then
    pruef "$ziel" datei      "10" "$ziel: FileSize einer Datei mit 10 Byte ist 10"
    pruef "$ziel" datei-fast "10" "$ziel: FileSizeFast derselben Datei ist 10 -- stat() ist hier erst seit #2966 uebersetzbar"
    pruef "$ziel" verz       "-1" "$ziel: FileSize eines Verzeichnisses ist -1"
    pruef "$ziel" verz-fast  "-1" "$ziel: FileSizeFast eines Verzeichnisses ist -1"
    pruef "$ziel" geraet     "-1" "$ziel: /dev/null ist -1"
    pruef "$ziel" copy-verz  "0"  "$ziel: FileCopy weist ein Verzeichnis ab"
  fi
done

# ── lyxos: nicht lauffaehig ohne Kernel, darum am ERZEUGNIS ─────────────
# Wie tests/lyxos_builtin_ids_test.sh: das Bytemuster entscheidet.
cat > "$TMP/l.lyx" <<'LYX'
unit main;
fn main(): int64 {
    return FileSize("/etc/hostname"c);
}
LYX
if ( cd "$ROOT" && "$LYXC" "$TMP/l.lyx" --std-path=. --target=lyxos -o "$TMP/l.lbf" ) > "$TMP/b_lyxos.log" 2>&1 && [ -s "$TMP/l.lbf" ]; then
  # Das Bytemuster entscheidet. Gesucht wird mit python3, nicht mit grep -P:
  # ein Muster mit \x00-Bytes ueber eine Binaerdatei ist bei grep von der
  # Variante abhaengig (gemessen: ugrep findet es nicht, python schon).
  m() { python3 -c "import sys; d=open(sys.argv[1],'rb').read(); print(d.count(bytes.fromhex(sys.argv[2])))" "$TMP/l.lbf" "$1"; }
  # sys_fstat = 135: MOV rax, imm64 ist 48 B8 + 8 Byte little endian
  if [ "$(m 48b88700000000000000)" -ge 1 ]; then
    ok "lyxos: das Erzeugnis ruft sys_fstat (135)"
  else
    no "lyxos: sys_fstat (135) fehlt im Erzeugnis"
  fi
  # lseek = 8 darf in diesem Programm nicht mehr vorkommen
  if [ "$(m 48b80800000000000000)" -ge 1 ]; then
    no "lyxos: das Erzeugnis ruft noch lseek (8) -- genau der Weg, der ein Verzeichnis nicht erkennt"
  else
    ok "lyxos: kein lseek (8) mehr im Erzeugnis -- beide Seiten gemessen, nicht nur die neue"
  fi
  # Typpruefung: MOV rax, [rsp+8] liest den Typ aus dem stat-Puffer
  if [ "$(m 488b442408)" -ge 1 ]; then
    ok "lyxos: das Erzeugnis liest den Typ aus dem stat-Puffer (+8)"
  else
    no "lyxos: die Typpruefung fehlt im Erzeugnis"
  fi
else
  no "lyxos: uebersetzt nicht: $(grep -iE 'error' "$TMP/b_lyxos.log" | head -2 | tr '\n' ' ')"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
