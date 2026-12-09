#!/usr/bin/env bash
# tests/std_fs_grenzen_2961_2970_test.sh
#
# Neun Befunde an std/fs.lyx, alle aus derselben Fehlerklasse: ein Zweig tut
# etwas Plausibles statt zu melden (CLAUDE.md, "stiller Default"), oder der
# Fehlerwert liegt im Wertebereich.
#
#   #2961 DirList kuerzte bei 512 KB still -- 20 000 Eintraege ergaben 11 688,
#         von einem vollstaendigen Ergebnis nicht unterscheidbar.
#   #2962 DirWalk brach ab Ebene 33 still ab (DIRWALK_MAX_DEPTH 32) und
#         kuerzte bei 4 MB still; DirWalkCount sah vollstaendig aus.
#   #2963 FileGlob lieferte 1129 von 20 000 Treffern; GLOB_BUF_INIT hiess
#         "Startgroesse" und wuchs nie.
#   #2964 PathNormalize kuerzte auf 4095 Zeichen bzw. 512 Segmente und gab ein
#         PRAEFIX zurueck -- ein gueltiger Pfad, der auf ein anderes Objekt
#         zeigt. PathContainedIn urteilte darauf weiter.
#   #2965 PathDir("/x") gab "." statt "/" -- aus absolut wurde relativ;
#         PathBase("/a/b/") gab den Leerstring.
#   #2967 MkTemp scheiterte beim zweiten Aufruf in derselben Sekunde (-17).
#   #2968 FileCopy scheiterte bei LEEREN Dateien, verlor die Rechte
#         (0755 -> 0644) und las die ganze Datei in den Speicher.
#   #2969 FileModTime/FileAccessTime meldeten Fehler als 0 (ein gueltiger
#         Zeitstempel), DirEntryType/-At und DirWalkType als DT_UNKNOWN (0,
#         die echte Auskunft mancher Dateisysteme).
#   #2970 Die Grenzen standen in keiner Doku.
#
# BEIDE SEITEN: zu jedem Fehlerwert steht der Fall, in dem er NICHT kommen
# darf -- sonst waere der Test auch von "melde immer -1" erfuellt. Und
# gemessen wird der WERT bzw. die WIRKUNG, nicht eine Invariante: "Zahl ist
# plausibel" hat in diesem Repo schon einen Defekt jahrelang verdeckt (#1829).
#
# Die Mengen sind so gewaehlt, dass sie die ALTEN Grenzen ueberschreiten und
# der Test trotzdem schnell bleibt: 3000 Dateien mit 200 Zeichen langen Namen
# sind rund 630 KB Ergebnis (alte DirList-Grenze 512 KB) und rund 660 KB
# Glob-Ergebnis (alte Grenze 64 KB).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

BASIS="$(mktemp -d)"
trap 'rm -rf "$BASIS"' EXIT

VIEL="$BASIS/viel"
mkdir -p "$VIEL"
LANGNAME="$(printf 'd%.0s' $(seq 1 190))"
i=1
while [ "$i" -le 3000 ]; do
  : > "$VIEL/${LANGNAME}_$i.txt"
  i=$((i+1))
done
ANZ_SOLL="$(ls -1 "$VIEL" | wc -l | tr -d ' ')"

TIEF="$BASIS/tief"
P="$TIEF"; mkdir -p "$P"
i=1
while [ "$i" -le 40 ]; do P="$P/l$i"; mkdir -p "$P"; i=$((i+1)); done
# 40 Unterverzeichnisse unter der Wurzel (die Wurzel selbst zaehlt DirWalk nicht)
TIEF_SOLL=40

cat > "$BASIS/p.lyx" <<LYX
unit main;
import std.fs;
import std.io;
import std.string;
import std.alloc;

fn main(): int64 {
  // ---------------------------------------------------- #2961 DirList
  var dl: int64 := DirList("$VIEL"c);
  PrintLn(StrConcat("dirlist|", IntToStr(DirEntryCount(dl))));
  PrintLn(StrConcat("dirlist_gekuerzt|", IntToStr(DirListTruncated(dl) as int64)));
  // #2969: Gegenseite -- ein Name, der DRIN ist, muss seinen Typ liefern.
  PrintLn(StrConcat("typ_vorhanden|", IntToStr(DirEntryType(dl, DirEntryName(dl, 0), StrLen(DirEntryName(dl, 0))))));
  PrintLn(StrConcat("typ_fehlt|", IntToStr(DirEntryType(dl, "gibtsnicht"c, 10))));
  PrintLn(StrConcat("typat_fehlt|", IntToStr(DirEntryTypeAt(dl, 999999))));
  DirFree(dl);

  // ---------------------------------------------------- #2963 FileGlob
  var g: int64 := FileGlob("$VIEL/*"c);
  PrintLn(StrConcat("glob|", IntToStr(GlobCount(g))));
  PrintLn(StrConcat("glob_gekuerzt|", IntToStr(GlobTruncated(g) as int64)));
  GlobFree(g);

  // ---------------------------------------------------- #2962 DirWalk
  var w: int64 := DirWalk("$TIEF"c);
  PrintLn(StrConcat("walk|", IntToStr(DirWalkCount(w))));
  PrintLn(StrConcat("walk_gekuerzt|", IntToStr(DirWalkTruncated(w) as int64)));
  PrintLn(StrConcat("walktyp_fehlt|", IntToStr(DirWalkType(w, 999999))));
  PrintLn(StrConcat("walktyp_da|", IntToStr(DirWalkType(w, 0))));
  DirWalkFree(w);

  // ---------------------------------------------------- #2964 PathNormalize
  var lang: int64 := alloc(8192);
  poke8(lang, 47);
  var k: int64 := 1;
  while (k < 6000) { poke8(lang + k, 97); k += 1; }
  poke8(lang + 6000, 0);
  var ziel: int64 := alloc(16384);
  PrintLn(StrConcat("norm_lang_null|", IntToStr((PathNormalize(ziel as pchar, lang as pchar) == 0 as pchar) as int64)));
  // 600 Segmente -- ueber der alten Grenze von 512, aber unter 4096 Zeichen.
  var seg: int64 := alloc(8192);
  var sp: int64 := 0;
  var sc: int64 := 0;
  while (sc < 600) { poke8(seg + sp, 47); poke8(seg + sp + 1, 115); poke8(seg + sp + 2, 0); sp += 2; sc += 1; }
  var e2: pchar := PathNormalize(ziel as pchar, seg as pchar);
  PrintLn(StrConcat("norm_600_null|", IntToStr((e2 == 0 as pchar) as int64)));
  PrintLn(StrConcat("norm_600_laenge|", IntToStr(StrLen(ziel as pchar))));
  // Gegenseite: ein gewoehnlicher Pfad darf NICHT 0 geben.
  PrintLn(StrConcat("norm_kurz|", PathNormalize(ziel as pchar, "/a/./b/../c//d"c)));
  // #2964: eine Sicherheitsgrenze muss bei "unbekannt" schliessen.
  PrintLn(StrConcat("enthalten_lang|", IntToStr(PathContainedIn("/srv"c, lang as pchar) as int64)));
  PrintLn(StrConcat("enthalten_echt|", IntToStr(PathContainedIn("/srv/up"c, "/srv/up/bild.png"c) as int64)));
  PrintLn(StrConcat("enthalten_falsch|", IntToStr(PathContainedIn("/srv/up"c, "/srv/up2/x"c) as int64)));

  // ---------------------------------------------------- #2965 PathDir/PathBase
  var d2: [4096]char;
  var q: pchar := d2 as pchar;
  PrintLn(StrConcat("dir_wurzelkind|", PathDir(q, "/x"c)));
  PrintLn(StrConcat("dir_wurzel|", PathDir(q, "/"c)));
  PrintLn(StrConcat("dir_tief|", PathDir(q, "/a/b"c)));
  PrintLn(StrConcat("dir_relativ|", PathDir(q, "a/b"c)));
  PrintLn(StrConcat("dir_ohne|", PathDir(q, "datei"c)));
  PrintLn(StrConcat("base_schluss|", PathBase(q, "/a/b/"c)));
  PrintLn(StrConcat("base_wurzel|", PathBase(q, "/"c)));
  PrintLn(StrConcat("base_endung|", PathBase(q, "/tmp/data.csv"c)));
  PrintLn(StrConcat("base_zwei|", PathBase(q, "/a/b.tar.gz"c)));

  // ---------------------------------------------------- #2967 MkTemp
  var b1: [256]char;
  var b2: [256]char;
  var f1: int64 := MkTemp(b1 as int64);
  var f2: int64 := MkTemp(b2 as int64);
  PrintLn(StrConcat("mktemp1|", IntToStr(f1)));
  PrintLn(StrConcat("mktemp2|", IntToStr(f2)));
  PrintLn(StrConcat("mktemp_gleich|", IntToStr(StrEquals(b1 as pchar, b2 as pchar) as int64)));
  if (f1 >= 0) { close(f1); Remove(b1 as pchar); }
  if (f2 >= 0) { close(f2); Remove(b2 as pchar); }

  // ---------------------------------------------------- #2968 FileCopy
  WriteFile("$BASIS/leer.src"c, ""c, 0);
  PrintLn(StrConcat("copy_leer|", IntToStr(FileCopy("$BASIS/leer.src"c, "$BASIS/leer.dst"c) as int64)));
  PrintLn(StrConcat("copy_leer_da|", IntToStr(FileExists("$BASIS/leer.dst"c) as int64)));
  PrintLn(StrConcat("copy_leer_gross|", IntToStr(FileSizeFast("$BASIS/leer.dst"c))));
  WriteFile("$BASIS/exec.src"c, "abc"c, 3);
  Chmod("$BASIS/exec.src"c, 493);
  PrintLn(StrConcat("copy_exec|", IntToStr(FileCopy("$BASIS/exec.src"c, "$BASIS/exec.dst"c) as int64)));
  PrintLn(StrConcat("copy_exec_perm|", IntToStr(FilePerm("$BASIS/exec.dst"c))));
  PrintLn(StrConcat("copy_exec_inhalt|", IntToStr(FileSizeFast("$BASIS/exec.dst"c))));
  // Gegenseite: ein Verzeichnis ist keine Datei und darf nicht gelingen.
  PrintLn(StrConcat("copy_verzeichnis|", IntToStr(FileCopy("$BASIS"c, "$BASIS/dir.dst"c) as int64)));
  // Gegenseite: eine fehlende Quelle ebenso.
  PrintLn(StrConcat("copy_fehlt|", IntToStr(FileCopy("$BASIS/gibtsnicht"c, "$BASIS/n.dst"c) as int64)));

  // ---------------------------------------------------- #2969 Zeitstempel
  PrintLn(StrConcat("mtime_fehlt|", IntToStr(FileModTime("$BASIS/gibtsnicht"c))));
  PrintLn(StrConcat("atime_fehlt|", IntToStr(FileAccessTime("$BASIS/gibtsnicht"c))));
  var mt: int64 := FileModTime("$BASIS/exec.src"c);
  PrintLn(StrConcat("mtime_da_positiv|", IntToStr((mt > 1000000000) as int64)));
  var at: int64 := FileAccessTime("$BASIS/exec.src"c);
  PrintLn(StrConcat("atime_da_positiv|", IntToStr((at > 1000000000) as int64)));
  return 0;
}
LYX

if ! "$LYXC" "$BASIS/p.lyx" --std-path=. -o "$BASIS/p" > "$BASIS/build.log" 2>&1; then
  echo "FAIL Uebersetzung: $(grep -iE 'error|Parse' "$BASIS/build.log" | head -3)"
  exit 1
fi
( ulimit -v 8000000; "$BASIS/p" ) > "$BASIS/out.txt" 2>&1
RC=$?
if [ "$RC" -ne 0 ]; then
  echo "FAIL Programmlauf: rc=$RC"
  tail -5 "$BASIS/out.txt"
  exit 1
fi

w() { grep -m1 "^$1|" "$BASIS/out.txt" | cut -d'|' -f2-; }
pr() {  # name  soll  beschreibung
  local g; g="$(w "$1")"
  if [ "$g" = "$2" ]; then ok "$3"; else no "$3" "$1: '$g' statt '$2'"; fi
}

# ---------------------------------------------------------------- #2961/#2963
pr dirlist "$ANZ_SOLL" "#2961 DirList liefert alle $ANZ_SOLL Eintraege (alte Grenze 512 KB)"
pr dirlist_gekuerzt 0   "#2961 und meldet dabei keine Kuerzung"
pr glob "$ANZ_SOLL"     "#2963 FileGlob liefert alle $ANZ_SOLL Treffer (alte Grenze 64 KB)"
pr glob_gekuerzt 0      "#2963 und meldet dabei keine Kuerzung"

# ---------------------------------------------------------------- #2962
pr walk "$TIEF_SOLL"    "#2962 DirWalk laeuft 40 Ebenen tief (alte Grenze 32)"
pr walk_gekuerzt 0      "#2962 und meldet dabei keine Kuerzung"

# ---------------------------------------------------------------- #2969
pr typ_fehlt    -1 "#2969 DirEntryType: nicht gefunden ist -1, nicht DT_UNKNOWN"
pr typat_fehlt  -1 "#2969 DirEntryTypeAt: Index ausserhalb ist -1"
pr walktyp_fehlt -1 "#2969 DirWalkType: Index ausserhalb ist -1"
pr mtime_fehlt  -1 "#2969 FileModTime: Fehler ist -1, nicht 0 (0 ist 1970-01-01)"
pr atime_fehlt  -1 "#2969 FileAccessTime: Fehler ist -1"
# Gegenseite -- ohne sie waere alles oben auch von "gib immer -1 zurueck" erfuellt.
pr typ_vorhanden 8 "#2969 Gegenseite: vorhandene Datei liefert DT_REG (8)"
pr walktyp_da    4 "#2969 Gegenseite: erster Walk-Eintrag liefert DT_DIR (4)"
pr mtime_da_positiv 1 "#2969 Gegenseite: vorhandene Datei liefert einen echten mtime"
pr atime_da_positiv 1 "#2969 Gegenseite: dito atime"

# ---------------------------------------------------------------- #2964
pr norm_lang_null  1 "#2964 PathNormalize: 6000 Zeichen geben 0, kein Praefix"
pr norm_600_null   0 "#2964 600 Segmente passen jetzt (Keller waechst)"
pr norm_600_laenge 1200 "#2964 und zwar vollstaendig: 1200 Zeichen"
pr norm_kurz "/a/c/d" "#2964 Gegenseite: gewoehnlicher Pfad wird normalisiert"
pr enthalten_lang   0 "#2964 PathContainedIn schliesst bei unentscheidbarem Pfad"
pr enthalten_echt   1 "#2964 Gegenseite: echte Enthaltung bleibt true"
pr enthalten_falsch 0 "#2964 Gegenseite: Praefixkollision bleibt false"

# ---------------------------------------------------------------- #2965
pr dir_wurzelkind "/"    "#2965 PathDir(/x) ist / (war .), dirname(1)-gleich"
pr dir_wurzel     "/"    "#2965 PathDir(/) ist /"
pr dir_tief       "/a"   "#2965 Gegenseite: PathDir(/a/b) bleibt /a"
pr dir_relativ    "a"    "#2965 Gegenseite: PathDir(a/b) bleibt a"
pr dir_ohne       "."    "#2965 Gegenseite: ohne Slash bleibt es ."
pr base_schluss   "b"    "#2965 PathBase(/a/b/) ist b (war Leerstring)"
pr base_wurzel    "/"    "#2965 PathBase(/) ist /"
pr base_endung    "data" "#2965 Gegenseite: Endung wird weiter abgeschnitten"
pr base_zwei      "b.tar" "#2965 Gegenseite: nur die LETZTE Endung"

# ---------------------------------------------------------------- #2967
G1="$(w mktemp1)"; G2="$(w mktemp2)"
if [ "$G1" -ge 0 ] 2>/dev/null && [ "$G2" -ge 0 ] 2>/dev/null; then
  ok "#2967 zwei MkTemp in derselben Sekunde gelingen beide (fd $G1, $G2)"
else
  no "#2967 MkTemp zweimal" "fd1=$G1 fd2=$G2 -- der zweite gab vorher -17 (EEXIST)"
fi
pr mktemp_gleich 0 "#2967 und die beiden Pfade sind verschieden"

# ---------------------------------------------------------------- #2968
pr copy_leer       1 "#2968 FileCopy einer leeren Datei gelingt"
pr copy_leer_da    1 "#2968 und das Ziel entsteht"
pr copy_leer_gross 0 "#2968 und ist 0 Byte gross"
pr copy_exec       1 "#2968 FileCopy mit 0755"
pr copy_exec_perm  493 "#2968 Rechte bleiben 0755 (493), nicht 0644 (420)"
pr copy_exec_inhalt 3 "#2968 Gegenseite: der Inhalt kommt mit (3 Byte)"
pr copy_verzeichnis 0 "#2968 Gegenseite: ein Verzeichnis zu kopieren scheitert"
pr copy_fehlt       0 "#2968 Gegenseite: eine fehlende Quelle scheitert"

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
