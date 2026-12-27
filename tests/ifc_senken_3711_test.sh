#!/usr/bin/env bash
# tests/ifc_senken_3711_test.sh -- Senkenregister (#3711): jede registrierte
# Senke je Parameter einzeln, Gegenprobe an nicht registrierten Namen und
# Parametern, std.log, @flow_sink.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '%s\n' "$1" > "$TMP/p.lyx"
  timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" --flow=explicit -o "$TMP/p" > "$TMP/p.log" 2>&1; RC=$?; }
T='@confidential
type Geheim = pchar;'
# sonde NAME INDEX -> Ausgabe der Senkenzeile (leer = keine)
sonde() {
  local args="" i
  for i in 0 1 2 3 4 5; do
    local a=0; [ "$i" = "$2" ] && a='p as int64'
    args="$args${args:+, }$a"
    [ "$i" -ge "$2" ] && [ "$i" -ge "$(($3-1))" ] && break
  done
  bau "$T
fn main(): int64 { var p: Geheim := \"g\"c; $1($args); return 0; }"
  grep -m1 '^  Senke:' "$TMP/p.log"
}
# tab NAME ARITAET SOLL...  (SOLL = Index:Klasse)
tab() {
  local nm="$1" ar="$2"; shift 2
  local e i kl ist
  for e in "$@"; do
    i="${e%%:*}"; kl="${e#*:}"; kl="${kl//_/ }"
    ist="$(sonde "$nm" "$i" "$ar")"
    case "$ist" in "  Senke:  $nm, Parameter $i ($kl)") ok "$nm/$i" ;; *) nok "$nm/$i: erwartet ($kl), ist '$ist' $(grep -m1 error "$TMP/p.log")" ;; esac
  done
}
for nm in PrintStr PrintLn Print Println EPrint EPrintLn EPrintStr EPrintStrLn PrintInt EPrintInt PrintBool EPrintBool PrintChar PrintFloat PrintF64 EPrintFloat Inspect trace_str trace_int panic; do
  tab $nm 1 0:Log
done
tab Printf 2 0:Log 1:Log
for nm in open sys_open; do tab $nm 3 0:Log; done
tab FileReadAll 1 0:Log
tab FileWriteAll 3 0:Log 1:Log
for nm in mkdir sys_mkdir; do tab $nm 2 0:Log; done
for nm in rmdir unlink sys_unlink; do tab $nm 1 0:Log; done
tab chown 3 0:Log
for nm in chmod stat lstat sys_stat sys_lstat sys_access sys_statfs; do tab $nm 2 0:Log; done
tab FileSize 1 0:Log
for nm in readlink sys_readlink; do tab $nm 3 0:Log; done
for nm in rename sys_rename symlink; do tab $nm 2 0:Log 1:Log; done
tab sys_truncate 2 0:Log
tab sys_chdir 1 0:Log
tab sys_chroot 1 0:Log
for nm in sys_getxattr sys_listxattr sys_removexattr; do tab $nm 4 0:Log; done
tab sys_readlinkat 4 1:Log
tab sys_newfstatat 4 1:Log
tab sys_inotify_add_watch 3 1:Log
tab sys_mount 5 0:Log 1:Log 2:Log
tab sys_setxattr 5 0:Log 1:Log 2:Log
for nm in sys_send sys_sendmsg sys_sendmmsg sys_bind sys_connect sys_msgsnd; do tab $nm 4 1:Netz; done
tab sys_mq_timedsend 5 1:Netz
tab sys_sendto 6 1:Netz
tab sys_setsockopt 5 3:Netz
tab sys_mq_open 4 0:Netz
tab sys_execve 3 0:Netz 1:Netz 2:Netz
for nm in write write_raw sys_write sys_writev sys_pwrite64; do tab $nm 4 1:Log_oder_Netz; done

# Gegenprobe: nicht registrierte Parameter und Nachbarnamen sind keine Senke.
for s in "open 1" "sys_sendto 0" "sys_setsockopt 1" "mkdir 1" "sys_recv 1" "read 1" "StrLen 0" "sys_shutdown 1"; do
  set -- $s; ist="$(sonde $1 $2 3)"
  if [ -z "$ist" ]; then ok "gegenprobe $1/$2"; else nok "gegenprobe $1/$2: $ist"; fi
done
eigen() { bau "$T
fn $1(s: pchar) { }
fn main(): int64 { var p: Geheim := \"g\"c; $1(p); return 0; }"
  if ! grep -q '^  Senke:' "$TMP/p.log" && ! grep -q '^LYX-FLOW' "$TMP/p.log"; then ok "eigen $1"; else nok "eigen $1: $(cat "$TMP/p.log" | head -5)"; fi; }
# Nachbarnamen der Senken als eigene (leere) Funktionen: keine Senke.
eigen PrintLnX
eigen Prin
eigen send_
eigen log_info

# Deskriptor: 1/2 und aus open = Log (@local_only erlaubt), unbekannt = beides.
L='@local_only
type Lokal = pchar;'
bau "$L
fn main(): int64 { var p: Lokal := \"g\"c; var d: int64 := open(\"x\"c, 1, 0); write(d, p, 1); write(1, p, 1); FileWriteAll(\"f\"c, p, 1); return 0; }"
if [ $RC = 0 ] && ! grep -q '^LYX-FLOW' "$TMP/p.log"; then ok fd_datei; else nok "fd_datei: $(head -5 "$TMP/p.log")"; fi
bau "$L
fn f(d: int64, p: Lokal) { write(d, p, 1); }
fn main(): int64 { return 0; }"
if [ $RC != 0 ] && grep -q '^LYX-FLOW-002' "$TMP/p.log"; then ok fd_unbekannt; else nok "fd_unbekannt: $(head -5 "$TMP/p.log")"; fi

# std.log: registrierte Funktionen sind Senken; eine nicht registrierte nicht.
for f in log_debug log_info log_warn log_error log_fatal log_section_enter log_section_exit log_app_start log_set_file invoke_log_callback; do
  bau "import std.log;
$T
fn main(): int64 { var p: Geheim := \"g\"c; $f(p); return 0; }"
  if grep -q "^  Senke:  $f, Parameter 0 (Log)" "$TMP/p.log"; then ok "std.log $f"; else nok "std.log $f: $(head -5 "$TMP/p.log")"; fi
done

# std.log mit mehreren Parametern, und eine Netzfunktion der std.
bau "import std.log;
$T
fn main(): int64 { var p: Geheim := \"g\"c; log_info_kv(\"e\"c, \"k\"c, p); return 0; }"
if grep -q "^  Senke:  log_info_kv, Parameter 2 (Log)" "$TMP/p.log"; then ok "std.log kv"; else nok "std.log kv: $(head -5 "$TMP/p.log")"; fi
bau "import std.net.http;
@local_only
type Lokal = pchar;
fn main(): int64 { var p: Lokal := \"g\"c; var r := HTTPPost(\"h\"c, \"/\"c, p as int64, 1); return 0; }"
if [ $RC != 0 ] && grep -q "^LYX-FLOW-002" "$TMP/p.log" && grep -q "^  Senke:  HTTPPost, Parameter 2 (Netz)" "$TMP/p.log"; then ok "std.net HTTPPost"; else nok "std.net HTTPPost: $(head -8 "$TMP/p.log")"; fi

# std-Dateifunktionen, und Aufrufe ueber Modulalias bzw. `::`.
for s in 'import std.fs;|WriteFile("f"c, p, 1);|WriteFile' 'import std.fs;|AppendFile("f"c, p, 1);|AppendFile' \
         'import std.log as L;|L.log_info(p);|log_info' 'import std.log;|log::log_info(p);|log_info' \
         'import std.fs as F;|F.WriteFile("f"c, p, 1);|WriteFile'; do
  IFS='|' read -r imp ruf nm <<<"$s"
  bau "$imp
$T
fn main(): int64 { var p: Geheim := \"g\"c; $ruf return 0; }"
  if [ $RC != 0 ] && grep -q "^  Senke:  $nm, Parameter . (Log)" "$TMP/p.log"; then ok "std $ruf"; else nok "std $ruf: $(head -5 "$TMP/p.log")"; fi
done
bau "import std.net.http as H;
@local_only
type Lokal = pchar;
fn main(): int64 { var p: Lokal := \"g\"c; var r := H.HTTPPost(\"h\"c, \"/\"c, p as int64, 1); return 0; }"
if [ $RC != 0 ] && grep -q "^LYX-FLOW-002" "$TMP/p.log"; then ok "alias HTTPPost"; else nok "alias HTTPPost: $(head -5 "$TMP/p.log")"; fi
# eigene Funktion mit dem Namen einer geladenen std-Senke verdeckt sie nicht.
printf '%s\n' 'unit helfer;' '@confidential' 'pub type H = pchar;' 'pub fn log_info(s: H) { }' > "$TMP/helfer.lyx"
printf '%s\n' 'import std.log;' 'import helfer;' "$T" 'fn main(): int64 { var p: Geheim := "g"c; log_info(p); return 0; }' > "$TMP/p.lyx"
timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP" --flow=explicit -o "$TMP/p" > "$TMP/p.log" 2>&1; RC=$?
if [ $RC != 0 ]; then ok "schatten std.log"; else nok "schatten std.log: $(head -5 "$TMP/p.log")"; fi

# Waechter: jeder Builtin mit Konsolen-, Datei- oder Netzwirkung in der
# Effekttabelle meldet bei gekennzeichneten Argumenten etwas (Senke oder
# LYX-FLOW-004), nie "0 ungeprueft". Ausgenommen: ohne Datenweg nach aussen.
# Liste gemessen: diese geben kein Argument nach aussen (nur Speicher, Rechnung,
# Abbruch ohne Argumenttext); das Ergebnis traegt die Kennzeichnung weiter.
NUR_DATEN="profile_report StrCopy StrFree StrTrim assert crc32cb crc32cx dot_us8 append push StrSplit StrSub IntToStr StrAppend StrAppendStr StrConcat StrFromInt StrNew assertBounds assertNotNull assertNotZero assertTrue bf_cvt clmul clmulh crc32b crc32x divrem128 dot_s8 dot_u8 fpcr_get fpcr_set fpsr_get fpsr_set riscv_hwprobe sha256_sig0 sha256_sig1 sha256_sum0 sha256_sum1 sha512_sig0 sha512_sig1 sha512_sum0 sha512_sum1 xperm8"
STILL=""; N=0
for nm in $(grep -E '_efIn\(" .*(EFF_KONSOLE|CAP_FS_|CAP_NETWORK|netz|verb|binde|return ende)' "$ROOT/src/security/effekte.lyx" | sed 's/.*_efIn(" \([^"]*\) "c.*/\1/'); do
  for ar in 6 5 4 3 2 1 0; do
    args=""; for ((i=0; i<ar; i++)); do args="$args${args:+, }p as int64"; done
    bau "$T
fn main(): int64 { var p: Geheim := \"g\"c; $nm($args); return 0; }"
    if grep -q '^IFC-Profil' "$TMP/p.log"; then
      N=$((N+1)); [ "$ar" = 0 ] || grep -q '^LYX-FLOW' "$TMP/p.log" || STILL="$STILL $nm"; break
    fi
  done
done
echo "INFO Waechter: $N Builtins gemessen; ohne Meldung:$STILL"
STILL="$(for s in $STILL; do case " $NUR_DATEN " in *" $s "*) ;; *) printf ' %s' "$s" ;; esac; done)"
if [ "$N" -ge 100 ] && [ -z "$STILL" ]; then ok "waechter effekttabelle ($N)"; else nok "waechter effekttabelle ($N):$STILL"; fi

# @flow_sink: verschaerft; Index zaehlt.
S='@local_only
type Lokal = pchar;
@flow_sink(kind: "network", data: [1])
fn raus(a: pchar, b: pchar) { }'
bau "$S
fn main(): int64 { var p: Lokal := \"g\"c; raus(\"x\"c, p); return 0; }"
if [ $RC != 0 ] && grep -q '^LYX-FLOW-002' "$TMP/p.log"; then ok flow_sink; else nok "flow_sink: $(head -12 "$TMP/p.log")"; fi
bau "$S
fn main(): int64 { var p: Lokal := \"g\"c; raus(p, \"x\"c); return 0; }"
if [ $RC = 0 ] && ! grep -q '^LYX-FLOW-002' "$TMP/p.log"; then ok flow_sink_index; else nok "flow_sink_index: $(head -12 "$TMP/p.log")"; fi
bau "$L
"'type C = class { x: int64; @flow_sink(kind: "network", data: [0]) fn raus(s: pchar) { } };
fn main(): int64 { var p: Lokal := "g"c; var c: C := new C(); c.raus(p); return 0; }'
if [ $RC != 0 ] && grep -q '^LYX-FLOW-002' "$TMP/p.log"; then ok flow_sink_methode; else nok "flow_sink_methode: $(head -12 "$TMP/p.log")"; fi

# Ausgabefunktionen der std aus docs/ifc-bestand.md: abgewiesen, nicht nur offen.
for c in 'std.fs|StdoutWrite(p, 1)' 'std.fs|StderrWrite(p, 1)' 'std.fs|PutChar(p as int64)' 'std.fs|Chmod(p, 1)' \
         'std.fs_ext|PWrite(3, p as int64, 1, 0)' 'std.fs_ext|WriteV(3, p as int64, 1)' 'std.io|PrintStrLn(p)' \
         'std.io|PrintIntLn(p as int64)' 'std.io|PrintfS("%s"c, p)' 'std.io|PrintfSS("%s"c, "a"c, p)' 'std.log|log_app_end(p as int64)'; do
  bau "import ${c%%|*};
$T
fn main(): int64 { var p: Geheim := \"g\"c; ${c#*|}; return 0; }"
  if [ $RC != 0 ] && grep -q '^LYX-FLOW-001' "$TMP/p.log"; then ok "std ${c#*|}"; else nok "std ${c#*|}: rc $RC $(grep -m2 -e LYX -e rror "$TMP/p.log")"; fi
done
exit $FAIL
