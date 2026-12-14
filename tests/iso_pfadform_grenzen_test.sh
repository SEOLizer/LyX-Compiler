#!/usr/bin/env bash
# tests/iso_pfadform_grenzen_test.sh — std.iso: eine Schreibweise fuer Pfade,
# gemeldete Grenzen, gemeldete Namenslaenge (#2993, #3104, #3105).
#
# Alle drei Befunde derselben Unit haben dieselbe Form: die Unit tut etwas
# Plausibles, statt zu melden.
#
#   #2993  IsoName gab Wurzeleintraege OHNE, geschachtelte MIT fuehrendem
#          Schraegstrich; IsoFind verglich exakt. Derselbe Pfad war nur in
#          einer von zwei naheliegenden Schreibweisen findbar, und der
#          SCHREIBNAME (`config.ini`, `BOOT/GRUB/GRUB.CFG`) traf nie.
#   #3104  Der Reader verwarf alles jenseits von ISO_MAX_DIRS/ISO_MAX_ENTRIES
#          stillschweigend: 300 Verzeichnisse ergaben 255 Dateien, Handle
#          gueltig, Grund ISO_ERR_OK.
#   #3105  Ein zu langer VERZEICHNISname wurde auf 8 Zeichen gekuerzt, waehrend
#          ein zu langer DATEIname seit #1401 ISO_ERR_NAMETOOLONG bekommt --
#          `unterordner1/` und `unterordner2/` fielen zu `UNTERORD/` zusammen.
#
# Gemessen wird der RUNDLAUF und die WIRKUNG, nicht das Vorhandensein: jeder
# Name, mit dem IsoWriterAdd geschrieben hat, muss IsoFind treffen, und jede
# IsoName-Ausgabe ebenfalls -- fuer Wurzel- UND Unterverzeichniseintraege. Ein
# Test, der nur eine Datei in der Wurzel prueft, war auch vorher gruen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

# Uebersetzt ein Programm und vergleicht seine Ausgabe mit der Erwartung.
mess() {
  local name="$1" quelle="$2" erwartet="$3"
  printf '%s\n' "$quelle" > "$TMP/p.lyx"
  local out rc
  if ! out=$(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" 2>&1); then
    if lyxc_guard_abgebrochen "$?" "$out"; then no "$name" "$(lyxc_guard_grund "$?")"
    else no "$name" "uebersetzt nicht: $(echo "$out" | grep -m1 -i error)"; fi
    return
  fi
  out=$(cd "$TMP" && ulimit -v 2097152; cd "$TMP" && ./p 2>&1); rc=$?
  if [ "$rc" -ge 128 ]; then no "$name" "rc=$rc (Signal $((rc - 128)))"; return; fi
  if [ "$out" = "$erwartet" ]; then ok "$name"
  else no "$name" "erwartet [$erwartet], gemessen [$out]"; fi
}

# ---------------------------------------------------------------- #2993
# Der Rundlauf in BEIDE Richtungen, Wurzel und Unterverzeichnis.
mess "#2993: Schreibname wird gefunden, Wurzel wie Unterverzeichnis" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  IsoWriterAdd(w, "README.TXT"c, "a"c as int64, 1);
  IsoWriterAdd(w, "config.ini"c, "b"c as int64, 1);
  IsoWriterAdd(w, "BOOT/GRUB/GRUB.CFG"c, "c"c as int64, 1);
  IsoWriterSave(w, "r.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("r.iso"c);
  // Jeder SCHREIBNAME muss treffen -- genau das ging bis 1.3.3B nicht.
  var s1: int64 := IsoFind(h, "README.TXT"c);
  var s2: int64 := IsoFind(h, "config.ini"c);
  var s3: int64 := IsoFind(h, "BOOT/GRUB/GRUB.CFG"c);
  var gut: int64 := 0;
  if ((s1 >= 0) && (s2 >= 0) && (s3 >= 0)) { gut := 1; }
  // Und jede IsoName-Ausgabe muss ebenfalls treffen (Gegenrichtung).
  var i: int64 := 0;
  var rund: int64 := 1;
  while (i < IsoCount(h)) {
    if (IsoFind(h, IsoName(h, i) as pchar) != i) { rund := 0; }
    i := i + 1;
  }
  PrintLn(StrConcat(StrConcat("schreibname=", IntToStr(gut)), StrConcat(" rundlauf=", IntToStr(rund))));
  IsoClose(h);
  return 0;
}' "schreibname=1 rundlauf=1"

# Die massgebliche Form ist OHNE fuehrenden Schraegstrich -- und zwar fuer
# geschachtelte Eintraege genauso wie fuer Wurzeleintraege.
mess "#2993: IsoName gibt beide Ebenen ohne fuehrenden Schraegstrich" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  IsoWriterAdd(w, "A.TXT"c, "a"c as int64, 1);
  IsoWriterAdd(w, "SUB/B.TXT"c, "b"c as int64, 1);
  IsoWriterSave(w, "f.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("f.iso"c);
  var i: int64 := 0;
  var mitSlash: int64 := 0;
  while (i < IsoCount(h)) {
    if (peek8(IsoName(h, i)) == 47) { mitSlash := mitSlash + 1; }
    i := i + 1;
  }
  PrintLn(StrConcat(StrConcat("eintraege=", IntToStr(IsoCount(h))), StrConcat(" mitSlash=", IntToStr(mitSlash))));
  IsoClose(h);
  return 0;
}' "eintraege=2 mitSlash=0"

# Die alte Schreibweise bleibt findbar: wer eine fruehere IsoName-Ausgabe
# gespeichert hat, trifft weiterhin.
mess "#2993: fuehrender Schraegstrich in der SUCHE bleibt zulaessig" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  IsoWriterAdd(w, "SUB/B.TXT"c, "b"c as int64, 1);
  IsoWriterSave(w, "g.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("g.iso"c);
  PrintLn(StrConcat(StrConcat("ohne=", IntToStr(IsoFind(h, "SUB/B.TXT"c))), StrConcat(" mit=", IntToStr(IsoFind(h, "/SUB/B.TXT"c)))));
  IsoClose(h);
  return 0;
}' "ohne=0 mit=0"

# Gegenprobe zur Toleranz: ein Name, den es NICHT gibt, bleibt -1. Ohne diese
# Seite waere auch ein IsoFind erfuellt, das einfach immer 0 liefert.
mess "#2993: unbekannter Name bleibt -1 (beide Seiten)" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  IsoWriterAdd(w, "SUB/B.TXT"c, "b"c as int64, 1);
  IsoWriterSave(w, "h.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("h.iso"c);
  PrintLn(StrConcat(StrConcat("fehlt=", IntToStr(IsoFind(h, "SUB/C.TXT"c))), StrConcat(" fehlt2=", IntToStr(IsoFind(h, "/NOPE/B.TXT"c)))));
  IsoClose(h);
  return 0;
}' "fehlt=-1 fehlt2=-1"

# ---------------------------------------------------------------- #3105
# Verzeichnisname zu lang: derselbe Code wie beim Dateinamen (#1401), und die
# beiden Verzeichnisse fallen NICHT mehr zusammen.
mess "#3105: zu langer Verzeichnisname wird abgewiesen wie ein zu langer Dateiname" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  var d1: int64 := IsoWriterAdd(w, "unterordner1/a.txt"c, "a"c as int64, 1);
  var d2: int64 := IsoWriterAdd(w, "unterordner2/b.txt"c, "b"c as int64, 1);
  var f1: int64 := IsoWriterAdd(w, "EINLANGERNAME.TXT"c, "c"c as int64, 1);
  PrintLn(StrConcat(StrConcat("dir1=", IntToStr(d1)), StrConcat(StrConcat(" dir2=", IntToStr(d2)), StrConcat(" datei=", IntToStr(f1)))));
  IsoWriterFree(w);
  return 0;
}' "dir1=5 dir2=5 datei=5"

# Gegenprobe: was in 8 Zeichen passt, geht weiterhin durch -- sonst waere die
# Verschaerfung von einer Totalsperre nicht zu unterscheiden.
mess "#3105: Verzeichnisname mit genau 8 Zeichen bleibt zulaessig" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  var a: int64 := IsoWriterAdd(w, "ACHTZEIC/X.TXT"c, "d"c as int64, 1);
  var b: int64 := IsoWriterAdd(w, "BOOT/GRUB/GRUB.CFG"c, "c"c as int64, 1);
  var c: int64 := IsoWriterAdd(w, "NEUNZEICH/Y.TXT"c, "e"c as int64, 1);
  PrintLn(StrConcat(StrConcat("acht=", IntToStr(a)), StrConcat(StrConcat(" tief=", IntToStr(b)), StrConcat(" neun=", IntToStr(c)))));
  IsoWriterSave(w, "i.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("i.iso"c);
  PrintLn(StrConcat("gelesen=", IntToStr(IsoCount(h))));
  IsoClose(h);
  return 0;
}' "acht=0 tief=0 neun=5
gelesen=2"

# ---------------------------------------------------------------- #3104
# Ein vollstaendig eingelesenes Abbild meldet 0.
mess "#3104: vollstaendiges Abbild meldet IsoTruncated=0" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var w: int64 := IsoWriterNew();
  IsoWriterAdd(w, "A.TXT"c, "a"c as int64, 1);
  IsoWriterAdd(w, "SUB/B.TXT"c, "b"c as int64, 1);
  IsoWriterSave(w, "k.iso"c);
  IsoWriterFree(w);
  var h: int64 := IsoOpen("k.iso"c);
  PrintLn(StrConcat(StrConcat("count=", IntToStr(IsoCount(h))), StrConcat(" trunc=", IntToStr(IsoTruncated(h)))));
  IsoClose(h);
  return 0;
}' "count=2 trunc=0"

# Und eines jenseits von ISO_MAX_DIRS meldet 1 -- bei weiterhin gueltigem
# Handle und ISO_ERR_OK, damit kein bestehender Aufrufer bricht.
if command -v genisoimage >/dev/null 2>&1; then
  mkdir -p "$TMP/viele"
  i=0
  while [ "$i" -lt 300 ]; do
    mkdir -p "$TMP/viele/D$i"
    printf 'x\n' > "$TMP/viele/D$i/A.TXT"
    i=$((i+1))
  done
  if genisoimage -quiet -o "$TMP/viele.iso" "$TMP/viele" 2>/dev/null; then
    mess "#3104: Abbild jenseits von ISO_MAX_DIRS meldet IsoTruncated=1" 'unit main;
import std.iso;
import std.io;
fn main(): int64 {
  var grund: int64 := alloc(8);
  poke64(grund, 0);
  var h: int64 := IsoOpenEx("viele.iso"c, grund);
  var gueltig: int64 := 0;
  if (h != 0) { gueltig := 1; }
  PrintLn(StrConcat(StrConcat("gueltig=", IntToStr(gueltig)), StrConcat(StrConcat(" grund=", IntToStr(peek64(grund))), StrConcat(" trunc=", IntToStr(IsoTruncated(h))))));
  IsoClose(h);
  return 0;
}' "gueltig=1 grund=0 trunc=1"
  else
    echo "UEBERSPRUNGEN #3104-Grenzfall: genisoimage konnte das Abbild nicht schreiben"
  fi
else
  echo "UEBERSPRUNGEN #3104-Grenzfall: genisoimage fehlt"
fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
