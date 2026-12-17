#!/usr/bin/env bash
# tests/win64_os_3379_test.sh — #3379: std.os auf win64 ohne rohe Linux-Syscalls.
#
# Vorher: `import std.os` meldete 14 rohe Syscalls (getcwd, chdir, getpid, getuid,
# getppid, access, kill, clock_gettime, nanosleep, fork, execve, wait4) und der
# Bau wurde abgewiesen (#2519). Gemessen wird die WIRKUNG, beide Seiten:
#   1. BYTES: Bau OHNE warnen gelingt, null `0F 05`-Paare im Erzeugnis.
#   2. WERT: dasselbe Programm laeuft unter Linux und unter wine und liefert
#      Zeile fuer Zeile dasselbe (Verzeichnisse, Pfade, Schlaf, Zeit, exec).
#   3. Win-only: Windows kennt keine UID und kein getppid (-1 = unbekannt); exec
#      weist ein Anfuehrungszeichen im Argument ab (-1), Linux reicht es durch.
#      Ein fehlendes Programm meldet Windows -1, Linux 127 (Kind-Status).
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

# ---- 1. Bytes
printf 'import std.os;\nfn main(): int64 { return 0; }\n' > "$TMP/u.lyx"
if ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/u.lyx" --target=win64 -o "$TMP/u.exe" ) >"$TMP/u.log" 2>&1 && [ -f "$TMP/u.exe" ]; then
  n=$(python3 -I -c 'import sys;d=open(sys.argv[1],"rb").read();print(d.count(b"\x0f\x05"))' "$TMP/u.exe")
  if [ "$n" = "0" ]; then ok "std.os: Bau ohne warnen, 0 rohe Syscalls"; else no "std.os" "$n rohe 0F05-Paare"; fi
else
  no "std.os: Bau" "$(head -c 300 "$TMP/u.log")"
fi

# ---- 2. Wert: gemeinsames Programm, Linux gegen wine
cat > "$TMP/common.lyx" <<'LYX'
import std.os;
import std.fs;

fn show(tag: pchar, v: int64) { PrintLn(StrConcat(StrConcat(tag, "="), IntToStr(v))); }
fn b(x: bool): int64 { if (x) { return 1; } return 0; }

fn main(): int64 {
  show("getpid_pos", b(get_pid() > 0));
  show("ppid_nonzero", b(get_ppid() != 0));
  show("mkdir_sub", b(Mkdir("sub", 493)));
  show("write_m", WriteFile("sub/m.txt", "x", 1));
  show("chdir_sub", b(set_cwd("sub")));
  show("exists_here", b(path_exists("m.txt")));
  show("exists_nix", b(path_exists("nix.txt")));
  var cw: pchar := get_cwd();
  show("getcwd_nonempty", b(StrLen(cw) > 0));
  show("chdir_back", b(set_cwd("..")));
  show("exists_sub_m", b(path_exists("sub/m.txt")));
  show("chdir_nix", b(set_cwd("nix_dir")));
  show("isdir_sub", b(is_directory("sub")));
  show("isfile_m", b(is_file("sub/m.txt")));
  var t0: int64 := time_ms();
  sleep(120);
  var d: int64 := time_ms() - t0;
  show("sleep120_ge_100", b(d >= 100));
  show("sleep120_lt_3000", b(d < 3000));
  var t1: int64 := time_us();
  sleep_microseconds(50000);
  var du: int64 := time_us() - t1;
  show("usleep50_ge_40ms", b(du >= 40000));
  var ux: int64 := unix_time();
  show("unix_sane", b(ux > 1700000000 && ux < 4000000000));
  show("exec_child", exec(env_get("CHILD_3379"), "", "", "", ""));
  return 0;
}
LYX
printf 'fn main(): int64 { exit(7); return 0; }\n' > "$TMP/child.lyx"

# Win-only-Programm: Werte, die unter Linux anders sind (siehe Kopfkommentar).
cat > "$TMP/winonly.lyx" <<'LYX'
import std.os;

fn show(tag: pchar, v: int64) { PrintLn(StrConcat(StrConcat(tag, "="), IntToStr(v))); }

fn main(): int64 {
  show("uid", get_uid());
  show("ppid", get_ppid());
  show("exec_missing", exec("no_such_prog_3379.exe", "", "", "", ""));
  show("exec_quote", exec(env_get("CHILD_3379"), "a\"b", "", "", ""));
  show("exec_child", exec(env_get("CHILD_3379"), "", "", "", ""));
  return 0;
}
LYX

mkdir -p "$TMP/lin" "$TMP/win"
if ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/common.lyx" -o "$TMP/common.elf" ) >"$TMP/cl.log" 2>&1 \
   && ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/common.lyx" --target=win64 -o "$TMP/common.exe" ) >"$TMP/cw.log" 2>&1 \
   && ( timeout 240 "$LYXC" "$TMP/child.lyx" -o "$TMP/child.elf" ) >"$TMP/chl.log" 2>&1 \
   && ( timeout 240 "$LYXC" "$TMP/child.lyx" --target=win64 -o "$TMP/child.exe" ) >"$TMP/chw.log" 2>&1; then
  cp "$TMP/child.elf" "$TMP/lin/"; cp "$TMP/child.exe" "$TMP/win/"
  ( cd "$TMP/lin" && CHILD_3379="$TMP/lin/child.elf" timeout 60 "$TMP/common.elf" > "$TMP/lin.out" 2>/dev/null )
  ( cd "$TMP/win" && CHILD_3379="child.exe" WINEDEBUG=-all timeout 150 wine "$TMP/common.exe" 2>/dev/null | tr -d '\r' > "$TMP/win.out" )
  zl=$(wc -l < "$TMP/lin.out")
  if [ "$zl" -ge 15 ] && diff "$TMP/lin.out" "$TMP/win.out" >"$TMP/w.diff"; then
    ok "std.os: win64 == Linux ($zl Zeilen)"
  else
    no "std.os: Wertvergleich" "$(head -c 400 "$TMP/w.diff" 2>/dev/null) lin=$zl Zeilen"
  fi
else
  no "std.os: Bau fuer Wertvergleich" "$(head -c 300 "$TMP/cw.log" "$TMP/cl.log" 2>/dev/null)"
fi

# ---- 3. Win-only
if ( timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/winonly.lyx" --target=win64 -o "$TMP/winonly.exe" ) >"$TMP/ow.log" 2>&1; then
  ( cd "$TMP/win" && CHILD_3379="child.exe" WINEDEBUG=-all timeout 150 wine "$TMP/winonly.exe" 2>/dev/null | tr -d '\r' > "$TMP/wo.out" )
  for want in "uid=-1" "ppid=-1" "exec_missing=-1" "exec_quote=-1" "exec_child=7"; do
    if grep -qx -- "$want" "$TMP/wo.out"; then ok "wine: $want"; else no "wine: $want" "$(head -c 200 "$TMP/wo.out")"; fi
  done
else
  no "std.os: win64-Bau winonly" "$(head -c 300 "$TMP/ow.log")"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
