#!/usr/bin/env bash
# tests/win64_fs_time_2606_test.sh — #2606: std.fs, std.time, std.datetime auf win64.
#
# Vorher: jeder Import liess rohe Linux-Syscalls im PE stehen (mkdir 83, stat 4,
# getdents64 217, clock_gettime 228, nanosleep 35 ...); der Bau wurde abgewiesen
# (#2519) oder -- mit --win64-syscalls=warnen -- lief nur dank des Linux-Kerns
# unter wine. Beides Seiten werden gemessen:
#   1. BYTES: Bau OHNE warnen gelingt, null `0F 05`-Paare im Erzeugnis.
#   2. WERT: dasselbe Programm laeuft unter Linux und unter wine und liefert
#      Zeile fuer Zeile dasselbe (Verzeichnisse, Dateien, Rechte, Auflistung,
#      Zeitquelle, Schlaf).
# FileSize auf ein VERZEICHNIS: Linux -1, win64 -1 (#3267: vorab GetFileAttributesA,
# Attribut 0x10). Diese Zeile gehoert in den Vergleich.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

if ! command -v wine >/dev/null 2>&1; then
  echo "SKIP wine nicht vorhanden"; echo "0 PASS, 0 FAIL"; exit 0
fi

# ---- 1. Bytes: je Unit ohne --win64-syscalls=warnen, null rohe Syscalls
for u in std.fs std.time std.datetime; do
  printf 'import %s;\nfn main(): int64 { return 0; }\n' "$u" > "$TMP/u.lyx"
  rm -f "$TMP/u.exe"
  if ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/u.lyx" --target=win64 -o "$TMP/u.exe" ) >"$TMP/u.log" 2>&1 && [ -f "$TMP/u.exe" ]; then
    n=$(python3 -I -c 'import sys;d=open(sys.argv[1],"rb").read();print(d.count(b"\x0f\x05"))' "$TMP/u.exe")
    # Die Fallen im Rumpf (stack_fail) sind eigene Bytes; ein leeres Programm
    # hat null Paare (tests/win64_syscalls_test.sh), also darf auch hier keins stehen.
    if [ "$n" = "0" ]; then ok "$u: Bau ohne warnen, 0 rohe Syscalls"; else no "$u" "$n rohe 0F05-Paare"; fi
  else
    no "$u: Bau" "$(head -c 300 "$TMP/u.log")"
  fi
done

vergleiche() {  # Name Ausschlussmuster
  local n="$1" ex="${2:-^$}"
  mkdir -p "$TMP/lin_$n" "$TMP/win_$n"
  ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/$n.lyx" -o "$TMP/$n.elf" ) >"$TMP/$n.l.log" 2>&1 || { no "$n: Linux-Bau" "$(head -c 300 "$TMP/$n.l.log")"; return; }
  ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/$n.lyx" --target=win64 -o "$TMP/$n.exe" ) >"$TMP/$n.w.log" 2>&1 || { no "$n: win64-Bau" "$(head -c 300 "$TMP/$n.w.log")"; return; }
  # Verglichen wird die STDOUT-Ausgabe des Programms. stderr geht beidseitig in
  # eine eigene Datei: wine schreibt auf stderr Host-Meldungen (dbus-Assertion
  # unter diesem Wine, #3267-Lauf), die keine Aussage des Programms sind.
  ( cd "$TMP/lin_$n" && timeout 60 "$TMP/$n.elf" > "$TMP/$n.lin" 2> "$TMP/$n.lerr" )
  ( cd "$TMP/win_$n" && WINEDEBUG=-all timeout 120 wine "$TMP/$n.exe" 2> "$TMP/$n.werr" | tr -d '\r' > "$TMP/$n.win" )
  grep -Ev "$ex" "$TMP/$n.lin" > "$TMP/$n.lin2"; grep -Ev "$ex" "$TMP/$n.win" > "$TMP/$n.win2"
  local zl; zl=$(wc -l < "$TMP/$n.lin2")
  if [ "$zl" -ge 10 ] && diff "$TMP/$n.lin2" "$TMP/$n.win2" >"$TMP/$n.diff"; then
    ok "$n: win64 == Linux ($zl Zeilen)"
  else
    no "$n: Wertvergleich" "$(head -c 400 "$TMP/$n.diff" 2>/dev/null) lin=$zl Zeilen"
  fi
}

cat > "$TMP/fs.lyx" <<'LYX'
import std.fs;
import std.alloc;

fn show(tag: pchar, v: int64) { PrintLn(StrConcat(StrConcat(tag, "="), IntToStr(v))); }
fn b(x: bool): int64 { if (x) { return 1; } return 0; }

fn main(): int64 {
  show("mkdir", b(Mkdir("d1", 493)));
  show("mkdir_again", b(Mkdir("d1", 493)));
  show("isdir_d1", b(IsDirectory("d1")));
  show("isfile_d1", b(IsFile("d1")));
  var data: pchar := "hallo welt";
  show("write", WriteFile("d1/a.txt", data, 10));
  show("isfile", b(IsFile("d1/a.txt")));
  show("isdir_file", b(IsDirectory("d1/a.txt")));
  show("exists", b(FileExists("d1/a.txt")));
  show("exists_no", b(FileExists("d1/nix")));
  show("size", FileSize("d1/a.txt"));
  show("size_dir", FileSize("d1"));
  show("sizefast", FileSizeFast("d1/a.txt"));
  show("sizefast_dir", FileSizeFast("d1"));
  show("size_missing", FileSize("d1/nix"));
  var mt: int64 := FileModTime("d1/a.txt");
  show("mtime_sane", b(mt > 1700000000 && mt < 4000000000));
  show("mtime_missing", FileModTime("d1/nix"));
  show("perm", FilePerm("d1/a.txt"));
  show("chmod_ro", b(Chmod("d1/a.txt", 292)));
  show("perm_ro", FilePerm("d1/a.txt"));
  show("chmod_rw", b(Chmod("d1/a.txt", 420)));
  show("perm_rw", FilePerm("d1/a.txt"));
  show("copy", b(FileCopy("d1/a.txt", "d1/b.txt")));
  show("copy_size", FileSize("d1/b.txt"));
  show("rename", b(Rename("d1/b.txt", "d1/c.txt")));
  show("rename_old", b(FileExists("d1/b.txt")));
  show("rename_new", b(FileExists("d1/c.txt")));
  show("mkdir_sub", b(Mkdir("d1/sub", 493)));
  var dl: int64 := DirList("d1");
  show("dir_count", DirEntryCount(dl));
  show("dir_type_sub", DirEntryType(dl, "sub", 3));
  show("dir_type_a", DirEntryType(dl, "a.txt", 5));
  DirFree(dl);
  // Symlink / Readlink (Linux-Rekursion in fs_readlink hat das CI-Ziel
  // test-lyx-integration gefunden; hier mit beiden Seiten gemessen)
  show("symlink", b(Symlink("a.txt", "d1/l.txt")));
  show("islink", b(IsLink("d1/l.txt")));
  show("islink_file", b(IsLink("d1/a.txt")));
  var lb: pchar := StrNew(256);
  var ln: int64 := ReadLinkStr("d1/l.txt", lb, 256);
  show("readlink_len", ln);
  show("readlink_text", b(StrEquals(lb, "a.txt")));
  show("readlink_nonlink", ReadLinkStr("d1/a.txt", lb, 256));
  show("size_via_link", FileSizeFast("d1/l.txt"));
  show("remove_link", b(Remove("d1/l.txt")));
  show("mkdirall", b(MkdirAll("x/y/z", 493)));
  show("mkdirall_isdir", b(IsDirectory("x/y/z")));
  show("remove_file", b(Remove("d1/c.txt")));
  show("rmdir_nonempty", b(Rmdir("d1")));
  show("rmdir_sub", b(Rmdir("d1/sub")));
  show("delete_a", b(DeleteFile("d1/a.txt")));
  show("rmdir_d1", b(Rmdir("d1")));
  show("gone", b(FileExists("d1")));
  return 0;
}
LYX
cat > "$TMP/zeit.lyx" <<'LYX'
import std.time;
import std.datetime;
import std.alloc;

fn show(tag: pchar, v: int64) { PrintLn(StrConcat(StrConcat(tag, "="), IntToStr(v))); }
fn b(x: bool): int64 { if (x) { return 1; } return 0; }

fn main(): int64 {
  var t0: int64 := GetTimeNs(1);
  show("sleep_rc", Sleep(120));
  var t1: int64 := GetTimeNs(1);
  var d: int64 := (t1 - t0) / 1000000;
  show("sleep_ge_120", b(d >= 120));
  show("sleep_lt_400", b(d < 400));
  var w: int64 := GetTimeNs(0);
  show("real_sane", b(w > 1700000000000000000 && w < 4000000000000000000));
  var s: int64 := alloc(8); var u: int64 := alloc(8);
  show("tod_rc", GetTimeOfDay(s, u));
  show("tod_sane", b(peek64(s) > 1700000000 && peek64(u) >= 0 && peek64(u) < 1000000));
  var ms: int64 := GetUnixMs();
  show("unixms_vs_ns", b(ms - w / 1000000 < 2000 && w / 1000000 - ms < 2000));
  show("ns_sleep", SleepNs(30000000));
  var t2: int64 := GetTimeNs(1);
  show("sleepns_ge_30", b((t2 - t1) / 1000000 >= 30));
  var a: int64 := GetTimeNs(1) + 100000000;
  show("until_rc", SleepUntil(1, a));
  show("until_reached", b(GetTimeNs(1) >= a));
  show("tfd", TimerFdCreate(1, 0));
  return 0;
}
LYX

# Symlink-Zeilen: wine bildet Verknuepfungen auf Unix-Links ab und meldet weder das
# Reparse-Attribut noch FSCTL_GET_REPARSE_POINT -- dort ist nichts zu messen, und
# eine Zusage fuer echtes Windows gaebe es nicht (im PR benannt). Die LINUX-Seite
# wird dafuer unten einzeln festgenagelt: ein Selbstaufruf in fs_readlink (#2606,
# vom CI-Ziel test-lyx-integration gefunden) liess ReadLinkStr abstuerzen.
vergleiche fs '^(size_via_link|islink|readlink_[a-z]*|remove_link)='
for z in readlink_len=5 readlink_text=1 islink=1 symlink=1 size_via_link=10; do
  if grep -qx "$z" "$TMP/fs.lin"; then ok "Linux: $z"; else no "Linux: $z" "$(grep "^${z%%=*}=" "$TMP/fs.lin")"; fi
done
# #3267: FileSize(Verzeichnis) ist -1 auf beiden Seiten (Vergleich oben prueft gleich, hier der Wert)
if grep -qx 'size_dir=-1' "$TMP/fs.win"; then ok "win64: FileSize(Verzeichnis) = -1"; else no "win64: FileSize(Verzeichnis)" "$(grep '^size_dir=' "$TMP/fs.win")"; fi
# timerfd: unter Windows ENOSYS (-38), unter Linux ein fd -- bewusst anders
vergleiche zeit '^tfd='

# timerfd meldet unter win64 ENOSYS, nicht einen erfundenen Wert
if grep -qx 'tfd=-38' "$TMP/zeit.win"; then ok "TimerFdCreate: ENOSYS (-38) unter win64"; else no "TimerFdCreate" "$(grep tfd "$TMP/zeit.win")"; fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
