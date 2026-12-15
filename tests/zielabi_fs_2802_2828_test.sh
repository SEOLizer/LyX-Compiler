#!/bin/bash
# tests/zielabi_fs_2802_2828_test.sh — #2802 und #2828: architekturabhängige
# ABI-Werte in std/fs.lyx
#
# Zwei Defekte derselben Klasse, beide „eine x86-Tabelle für alle Ziele":
#
#   #2802  st_mode liegt in `struct stat` auf aarch64/riscv64 bei +16, auf
#          x86-64 bei +24. std/fs.lyx las fest +24 -> FilePerm und IsLink
#          lieferten dort st_uid/st_gid.
#   #2828  O_DIRECTORY ist 040000 auf aarch64 und 0200000 sonst. std/fs.lyx
#          führte fest 0200000 -> auf arm64 fragte jeder Aufruf nach O_DIRECT,
#          IsDirectory und IsFile waren VERTAUSCHT, DirList/DirWalk/MkDirAll
#          arbeiteten gar nicht.
#
# Keiner der beiden meldete etwas. Sie lieferten plausible Werte, und genau
# darum prüft dieser Test den WERT und die WIRKUNG:
#
#  * `FilePerm` wird gegen 511 (/tmp, Modus 01777) und 420 (chmod 0644)
#    gehalten. Eine Prüfung „liegt zwischen 0 und 511" wäre blind — der
#    falsche Wert war 0 bzw. 488 und liegt in diesem Bereich.
#  * `IsDirectory` und `IsFile` werden auf ein Verzeichnis UND auf eine
#    reguläre Datei angewandt. Nur beides zusammen sieht die Vertauschung: wer
#    bloß „IsDirectory('/tmp') == true" prüft, ist von der vertauschten
#    Fassung in der Hälfte der Fälle zufrieden.
#  * `MkDirAll` wird an der WIRKUNG gemessen (entsteht das Verzeichnis?), nicht
#    am Rückgabewert.
#  * Gegenrichtung: das rohe `open` wird mit BEIDEN Zahlen aufgerufen. Damit
#    ist belegt, welche auf welchem Ziel die O_DIRECTORY-Semantik hat, und ein
#    Rückfall auf die alte Konstante macht diesen Teil rot.
#  * Die vier Kopien der Rechnung (std/fs.lyx, src/std/fs.lyx,
#    std/hardware/usb_syscalls.lyx, std/hardware/pci_syscalls.lyx) werden
#    strukturell gegeneinander gehalten — eine davon ist die stdlib des
#    Compilers selbst und von außen nicht aufrufbar.
#
# Nicht geprüft: DirEntryCount. Das lieferte auf arm64 und riscv64 0 statt 3 --
# eine DRITTE, eigene Ursache (#2829: getdents64 lief als `read`), behoben mit
# 1.3.4C und gemessen in tests/ir_paritaet_k1_test.sh ("dirlist_eintraege").
# Kein Test darf an einem fremden Defekt hängen, darum steht es dort.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# --- Versuchsaufbau: bekannte Modi, bekannte Eintragszahl -------------------
D="$T/baum"
mkdir -p "$D" || exit 1
: > "$D/datei.txt"
chmod 0644 "$D/datei.txt"
mkdir -p "$D/unter"
chmod 1777 "$D"

cat > "$T/p.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.fs;
import std.env;

fn zeile(name: pchar, wert: int64) { Print(name); Print(" "c); PrintIntLn(wert); }
fn jn(b: bool): int64 { if (b) { return 1; } return 0; }

fn main(): int64 {
  if (GetArgC() < 3) { Print("FEHLT Argumente\n"c); return 1; }
  var dir: pchar   := ArgvGet(GetArgV(), 1);
  var datei: pchar := ArgvGet(GetArgV(), 2);

  // #2802: der WERT der Berechtigungsbits
  zeile("perm_dir"c,   FilePerm(dir));      // chmod 1777 -> 511
  zeile("perm_datei"c, FilePerm(datei));    // chmod 0644 -> 420

  // #2828: Verzeichnis und Datei, beide Richtungen
  zeile("isdir_dir"c,     jn(IsDirectory(dir)));
  zeile("isdir_datei"c,   jn(IsDirectory(datei)));
  zeile("isfile_dir"c,    jn(IsFile(dir)));
  zeile("isfile_datei"c,  jn(IsFile(datei)));
  zeile("islink_dir"c,    jn(IsLink(dir)));

  // die Rechnungen selbst, damit ein falscher Zweig sichtbar wird
  zeile("odirectory"c, ODirectoryFlag());
  zeile("statoffmode"c, StatOffMode());

  // rohe Bytes: st_mode muss AM GEMELDETEN VERSATZ stehen
  var buf: int64 := alloc(144);
  var i: int64 := 0;
  while (i < 144) { poke8(buf + i, 0); i := i + 1; }
  if (FileStat(dir, buf)) {
    zeile("roh_am_versatz"c, peek64(buf + StatOffMode()) & 0xFFFF);
  } else {
    zeile("roh_am_versatz"c, 0 - 1);
  }

  // Gegenrichtung: welche Zahl hat hier die O_DIRECTORY-Semantik?
  var f1: int64 := open(dir, O_RDONLY | 65536, 0);
  zeile("open_dir_200000"c, f1); if (f1 >= 0) { close(f1); }
  var f2: int64 := open(dir, O_RDONLY | 16384, 0);
  zeile("open_dir_040000"c, f2); if (f2 >= 0) { close(f2); }

  return 0;
}
EOF

pruefe() {   # $1 = Zielname, $2 = Emulator (leer = nativ)
  local Z="$1" EMU="$2" AUS
  local O=""
  [ "$Z" != x86_64 ] && O="--target=$Z"
  if ! "$LYXC" --std-path=. $O "$T/p.lyx" -o "$T/p_$Z" > "$T/c.$Z" 2>&1; then
    nok "$Z: uebersetzt nicht" "$(grep -m1 -iE 'error' "$T/c.$Z" | cut -c1-90)"
    return
  fi
  AUS="$(cd "$T" && ulimit -c 0; timeout 300 $EMU "./p_$Z" "$D" "$D/datei.txt" 2>&1)"
  rm -f "$T"/qemu_*.core
  # `zeile()` im Programm schreibt Name UND Wert auf EINE Zeile ("perm_dir 511").
  # Ein erster Versuch suchte den Wert mit `grep -A1` auf der naechsten Zeile und
  # bekam ueberall leer -- und leer ist nie gleich der Erwartung, also meldete
  # der Test sechs Fehlschlaege, obwohl die Werte stimmten.
  w() { echo "$AUS" | awk -v k="$1" '$1==k {print $2; exit}'; }

  local fehler=""
  [ "$(w perm_dir)"      = 511 ] || fehler="$fehler perm_dir=$(w perm_dir)(511)"
  [ "$(w perm_datei)"    = 420 ] || fehler="$fehler perm_datei=$(w perm_datei)(420)"
  [ "$(w isdir_dir)"     = 1   ] || fehler="$fehler isdir_dir=$(w isdir_dir)(1)"
  [ "$(w isdir_datei)"   = 0   ] || fehler="$fehler isdir_datei=$(w isdir_datei)(0)"
  [ "$(w isfile_dir)"    = 0   ] || fehler="$fehler isfile_dir=$(w isfile_dir)(0)"
  [ "$(w isfile_datei)"  = 1   ] || fehler="$fehler isfile_datei=$(w isfile_datei)(1)"
  [ "$(w islink_dir)"    = 0   ] || fehler="$fehler islink_dir=$(w islink_dir)(0)"
  # 17407 = 040000 (S_IFDIR) + 01777. Die Typbits gehoeren zur Pruefung: ein
  # Versatz, der nur die Berechtigungsbits zufaellig richtig traefe, faellt
  # hier auf. Erwartung 1023 war falsch gerechnet -- st_mode ist mehr als die
  # unteren neun Bits.
  [ "$(w roh_am_versatz)" = 17407 ] || fehler="$fehler roh=$(w roh_am_versatz)(17407=S_IFDIR+01777)"
  if [ -z "$fehler" ]; then
    ok "$Z: FilePerm/IsDirectory/IsFile/IsLink und der rohe Versatz stimmen"
  else
    nok "$Z: falsche Werte" "$fehler"
  fi

  # Gegenrichtung: genau EINE der beiden Zahlen darf das Verzeichnis oeffnen,
  # und es muss die sein, die die Unit gewaehlt hat.
  local gew o200 o040
  gew="$(w odirectory)"; o200="$(w open_dir_200000)"; o040="$(w open_dir_040000)"
  if [ "$gew" = 16384 ] && [ "$o040" -ge 0 ] && [ "$o200" -lt 0 ]; then
    ok "$Z: gewaehlt 040000, und nur die oeffnet hier (0200000 -> $o200)"
  elif [ "$gew" = 65536 ] && [ "$o200" -ge 0 ] && [ "$o040" -lt 0 ]; then
    ok "$Z: gewaehlt 0200000, und nur die oeffnet hier (040000 -> $o040)"
  else
    nok "$Z: Wahl passt nicht zum Verhalten" "gewaehlt=$gew 0200000->$o200 040000->$o040"
  fi
}

pruefe x86_64 ""
if [ -n "${QEMU_ARM64:-}" ]; then pruefe arm64 "$QEMU_ARM64"; else echo "SKIP arm64: kein Emulator"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then pruefe riscv "$QEMU_RISCV64"; else echo "SKIP riscv: kein Emulator"; fi

# --- MkDirAll an der WIRKUNG, nicht am Rueckgabewert ------------------------
cat > "$T/m.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.fs;
import std.env;
fn main(): int64 {
  if (GetArgC() < 2) { Print("FEHLT Argument\n"c); return 1; }
  var p: pchar := ArgvGet(GetArgV(), 1);
  var r: int64 := 0;
  if (MkDirAll(p)) { r := 1; }
  Print("mkdirall\n"c); PrintIntLn(r);
  var d: int64 := 0;
  if (IsDirectory(p)) { d := 1; }
  Print("danach_isdir\n"c); PrintIntLn(d);
  return 0;
}
EOF
for Z in x86_64 arm64 riscv; do
  EMU=""; O=""
  [ "$Z" = arm64 ] && EMU="${QEMU_ARM64:-}" && O="--target=arm64"
  [ "$Z" = riscv ] && EMU="${QEMU_RISCV64:-}" && O="--target=riscv"
  if [ "$Z" != x86_64 ] && [ -z "$EMU" ]; then continue; fi
  rm -rf "$T/mk_$Z"
  if ! "$LYXC" --std-path=. $O "$T/m.lyx" -o "$T/m_$Z" > "$T/cm.$Z" 2>&1; then
    nok "$Z: MkDirAll-Programm uebersetzt nicht"; continue
  fi
  AUS="$(cd "$T" && ulimit -c 0; timeout 300 $EMU "./m_$Z" "$T/mk_$Z/a/b/c" 2>&1)"
  rm -f "$T"/qemu_*.core
  R="$(echo "$AUS" | grep -A1 '^mkdirall$' | tail -1)"
  Dd="$(echo "$AUS" | grep -A1 '^danach_isdir$' | tail -1)"
  if [ "$R" = 1 ] && [ "$Dd" = 1 ] && [ -d "$T/mk_$Z/a/b/c" ]; then
    ok "$Z: MkDirAll legt den Baum WIRKLICH an"
  else
    nok "$Z: MkDirAll ohne Wirkung" "rc=$R isdir=$Dd vorhanden=$([ -d "$T/mk_$Z/a/b/c" ] && echo ja || echo nein)"
  fi
done

# --- die vier Kopien derselben Rechnung muessen uebereinstimmen -------------
# std/fs.lyx und src/std/fs.lyx sind zwei getrennte stdlib-Baeume (der zweite
# ist der des Compilers selbst); usb und pci fuehren eigene Fassungen. Weicht
# eine ab, laeuft dasselbe Programm je nach Einheit anders.
abw=""
for f in std/fs.lyx src/std/fs.lyx std/hardware/usb_syscalls.lyx std/hardware/pci_syscalls.lyx; do
  k="$(sed -e 's|//.*$||' "$f" | grep -cE 'TARGET_IS_ARM64 *!= *0 *&& *TARGET_LINUX *!= *0.*16384')"
  a="$(sed -e 's|//.*$||' "$f" | grep -cE 'return +65536')"
  [ "$k" -ge 1 ] && [ "$a" -ge 1 ] || abw="$abw $f(arm64-Zweig=$k,Vorgabe=$a)"
done
if [ -z "$abw" ]; then
  ok "alle vier Kopien tragen denselben arm64-Zweig und dieselbe Vorgabe"
else
  nok "Kopien weichen ab" "$abw"
fi

# Und: die alten Konstanten duerfen nicht zurueckkehren.
alt="$(grep -rlnE '^[[:space:]]*(pub )?con (O_DIRECTORY|USB_O_DIRECTORY|PCI_O_DIRECTORY)' \
        std/fs.lyx src/std/fs.lyx std/hardware/usb_syscalls.lyx std/hardware/pci_syscalls.lyx 2>/dev/null || true)"
if [ -z "$alt" ]; then
  ok "keine Datei traegt die Zahl wieder als con"
else
  nok "con ist zurueck" "$alt"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
