#!/usr/bin/env bash
# tests/seccomp_filter_test.sh — #1185: der seccomp-Filter deckt die Syscalls
# ab, die der Codegen tatsaechlich emittiert.
#
# `mkdir` (83), `unlink` (87) und `rename` (82) starben mit SIGSYS, obwohl die
# passende Capability gewaehrt war: der Filter kannte nur die *at-Varianten
# (`unlinkat`, `openat`), der Codegen emittiert aber die DIREKTen. Dieselbe
# Luecke traf `getpid` (39) — OpenSSL ruft es beim Init, womit HTTPS mit
# aktivem LCBS gar nicht nutzbar war.
#
# Geprueft wird beides: dass der erlaubte Fall LAEUFT und dass der nicht
# gewaehrte weiterhin STIRBT. Ein Test, der nur das erste prueft, koennte durch
# einen Filter erfuellt werden, der alles durchlaesst — und genau das waere das
# Gegenteil von dem, was hier abgesichert wird.
#
# Massstab ist docs/capabilities.md:
#   fs.create — "Neue Dateien und Verzeichnisse anlegen"
#   fs.delete — "Dateien und Verzeichnisse loeschen"
#   fs.meta   — "Metadaten LESEN (stat, Verzeichnislisting)"
#   fs.perm   — "Zugriffsrechte und Eigentuemer aendern" (#1188)
# chmod/chown haengen an fs.perm, NICHT an fs.meta: wer nur auflisten will,
# soll nicht stillschweigend Rechte umschreiben duerfen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"; rm -rf /tmp/lyx_sc_probe_* 2>/dev/null' EXIT
PASS=0; FAIL=0

# Laeuft bis zum Ende durch (Exit 0, kein SIGSYS).
runs() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >/dev/null 2>&1; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  timeout 10 "$TMP/c" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 159 ]; then echo "FAIL $1: SIGSYS trotz gewaehrter Capability"; FAIL=$((FAIL+1)); return; fi
  if [ "$rc" -ne 0 ]; then echo "FAIL $1: rc=$rc"; FAIL=$((FAIL+1)); return; fi
  echo "PASS $1"; PASS=$((PASS+1))
}

# Wird vom Filter getoetet (SIGSYS, rc=159).
blocked() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >/dev/null 2>&1; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  # Die Shell meldet SIGSYS auf ihrem eigenen stderr; hier ist der Tod der
  # ERWARTETE Ausgang, also unterdrueckt.
  ( timeout 10 "$TMP/c" >/dev/null 2>&1 ); rc=$?
  if [ "$rc" -eq 159 ]; then echo "PASS $1 (SIGSYS)"; PASS=$((PASS+1))
  else echo "FAIL $1: nicht geblockt (rc=$rc)"; FAIL=$((FAIL+1)); fi
}

IO='import src.std.io;'

# --- fs.create: Verzeichnisse anlegen ------------------------------------
runs "mkdir mit fs.create" "@capabilities([fs.read, fs.write, fs.create, fs.delete, fs.meta])
$IO
fn main(): int64 {
  var r: int64 := mkdir(\"/tmp/lyx_sc_probe_a\"c, 493);
  rmdir(\"/tmp/lyx_sc_probe_a\"c);
  return 0;
}"

blocked "mkdir OHNE fs.create" "@capabilities([fs.read])
$IO
fn main(): int64 {
  var r: int64 := mkdir(\"/tmp/lyx_sc_probe_b\"c, 493);
  return 0;
}"

# --- fs.delete: loeschen --------------------------------------------------
runs "unlink mit fs.delete" "@capabilities([fs.read, fs.write, fs.create, fs.delete])
$IO
fn main(): int64 {
  var r: int64 := unlink(\"/tmp/lyx_sc_probe_gibtesnicht\"c);
  return 0;
}"

blocked "unlink OHNE fs.delete" "@capabilities([fs.read, fs.write])
$IO
fn main(): int64 {
  var r: int64 := unlink(\"/tmp/lyx_sc_probe_gibtesnicht\"c);
  return 0;
}"

runs "rmdir mit fs.delete" "@capabilities([fs.read, fs.delete])
$IO
fn main(): int64 {
  var r: int64 := rmdir(\"/tmp/lyx_sc_probe_gibtesnicht\"c);
  return 0;
}"

# --- rename verlangt BEIDE Capabilities ----------------------------------
# Umbenennen legt am Ziel an und entfernt an der Quelle. Mit nur einer der
# beiden waere `rename` ein Weg, ohne fs.delete zu loeschen.
runs "rename mit fs.create UND fs.delete" "@capabilities([fs.read, fs.write, fs.create, fs.delete])
$IO
fn main(): int64 {
  var r: int64 := rename(\"/tmp/lyx_sc_probe_x\"c, \"/tmp/lyx_sc_probe_y\"c);
  return 0;
}"

blocked "rename mit NUR fs.create" "@capabilities([fs.read, fs.write, fs.create])
$IO
fn main(): int64 {
  var r: int64 := rename(\"/tmp/lyx_sc_probe_x\"c, \"/tmp/lyx_sc_probe_y\"c);
  return 0;
}"

# --- Basissatz: harmlose Introspektion ------------------------------------
# OpenSSL ruft getpid beim Init; ohne diesen Satz stirbt jedes Programm mit
# extern gelinkter Bibliothek, bevor es etwas tut.
runs "getpid ohne eigene Capability" "@capabilities([fs.read])
$IO
fn main(): int64 {
  var p: int64 := getpid();
  if (p > 0) { return 0; }
  return 1;
}"

# --- Metadaten LESEN, nicht schreiben ------------------------------------
runs "stat mit fs.meta" "@capabilities([fs.read, fs.meta])
$IO
fn main(): int64 {
  var buf: int64 := alloc(256);
  var r: int64 := stat(\"/tmp\"c, buf);
  return 0;
}"

# #1188: chmod SCHREIBT Metadaten und haengt deshalb an fs.perm — nicht an
# fs.meta, das laut Doku das LESEN abdeckt. Beide Richtungen geprueft.
runs "chmod mit fs.perm" "@capabilities([fs.read, fs.perm])
$IO
fn main(): int64 {
  var r: int64 := chmod(\"/tmp/lyx_sc_probe_gibtesnicht\"c, 420);
  return 0;
}"

blocked "chmod mit fs.meta allein bleibt geblockt" "@capabilities([fs.read, fs.write, fs.create, fs.delete, fs.meta])
$IO
fn main(): int64 {
  var r: int64 := chmod(\"/tmp/lyx_sc_probe_gibtesnicht\"c, 420);
  return 0;
}"

runs "chown mit fs.perm" "@capabilities([fs.read, fs.perm])
$IO
fn main(): int64 {
  var r: int64 := chown(\"/tmp/lyx_sc_probe_gibtesnicht\"c, 0 - 1, 0 - 1);
  return 0;
}"

blocked "chown ohne fs.perm" "@capabilities([fs.read, fs.meta])
$IO
fn main(): int64 {
  var r: int64 := chown(\"/tmp/lyx_sc_probe_gibtesnicht\"c, 0 - 1, 0 - 1);
  return 0;
}"

# fs.perm gibt NUR Rechte frei — kein Lesen, kein Schreiben von Inhalten.
blocked "fs.perm oeffnet keine Dateien" "@capabilities([fs.perm])
$IO
fn main(): int64 {
  var fd: int64 := sys_open(\"/etc/hostname\"c, 0, 0);
  return 0;
}"

# --- #1193: Optionen und Adressen der eigenen Verbindung ------------------
# Ohne setsockopt stirbt jeder TLS-Handshake: OpenSSL setzt TCP_ULP. Und
# std.net.socket bietet TCPConnSetNodelay/SetKeepAlive/SetRecvBuf/GetError an,
# die alle darauf laufen.
runs "setsockopt mit network.tcp.connect" "@capabilities([fs.read, fs.write, network.tcp.connect])
$IO
fn main(): int64 {
  var fd: int64 := sys_socket(2, 1, 0);
  var val: int64 := alloc(8);
  poke64(val, 1);
  var r: int64 := sys_setsockopt(fd, 1, 9, val, 4);
  if (r != 0) { return 1; }
  return 0;
}"

runs "getsockopt mit network.tcp.connect" "@capabilities([fs.read, fs.write, network.tcp.connect])
$IO
fn main(): int64 {
  var fd: int64 := sys_socket(2, 1, 0);
  var val: int64 := alloc(8);
  var lenp: int64 := alloc(8);
  poke64(lenp, 4);
  var r: int64 := sys_getsockopt(fd, 1, 4, val, lenp);
  return 0;
}"

# Ohne Netzwerk-Capability bleibt es geblockt — die Freigabe haengt an der
# Verbindung, nicht an der Sandbox allgemein.
blocked "setsockopt ohne Netzwerk-Capability" "@capabilities([fs.read, fs.write])
$IO
fn main(): int64 {
  var val: int64 := alloc(8);
  poke64(val, 1);
  var r: int64 := sys_setsockopt(3, 1, 9, val, 4);
  return 0;
}"

# --- Gegenproben: der Filter bleibt scharf --------------------------------
# Ohne jede fs-Capability darf auch das Oeffnen nicht gehen.
blocked "open ohne fs-Capability" "@capabilities([system.exit])
$IO
fn main(): int64 {
  var fd: int64 := sys_open(\"/etc/hostname\"c, 0, 0);
  return 0;
}"

# Ein Programm ohne @capabilities laeuft ungefiltert — die Sandbox greift nur,
# wenn sie angefordert wird.
runs "ohne @capabilities laeuft alles" "$IO
fn main(): int64 {
  var r: int64 := mkdir(\"/tmp/lyx_sc_probe_c\"c, 493);
  rmdir(\"/tmp/lyx_sc_probe_c\"c);
  return 0;
}"

# --- #1830: pwrite64 unter fs.write ---------------------------------------
# std.db.sqlite starb unter @capabilities weiterhin mit SIGSYS, obwohl #1276
# fcntl ergaenzt hatte — das hatte den Abbruch nur VERSCHOBEN: die Sperre ging
# danach durch, das Schreiben nicht. SQLite schreibt ausschliesslich
# positioniert (pwrite64, Nummer 18). Erlaubt war unter WP-24.3 nur die
# Leseseite (pread64, 17); die Schreibseite daneben wurde nicht nachgezogen.
#
# Im strace sah es aus wie ein geglueckter Aufruf mit dem seltsamen Ergebnis
# 18 — das war nicht der Rueckgabewert, sondern die Nummer des verworfenen
# Syscalls. Sichtbar wird sie erst mit --seccomp-trap (#1348).
runs "#1830 pwrite64 mit fs.write" "@capabilities([system.exit, system.memory.heap, fs.read, fs.write, fs.create])
$IO
fn main(): int64 {
  // open(path, O_WRONLY|O_CREAT|O_TRUNC, 0644) = 1|64|512
  var fd: int64 := open(\"/tmp/lyx_1830.bin\"c, 577, 420);
  if (fd < 0) { return 1; }
  var buf: int64 := alloc(16);
  poke8(buf, 65);
  var n: int64 := sys_pwrite64(fd, buf, 1, 0);
  close(fd);
  if (n != 1) { return 1; }
  return 0;
}"

# Ohne fs.write bleibt es verboten — sonst wuerde der Test auch von einem
# Filter erfuellt, der alles durchlaesst.
blocked "#1830 pwrite64 ohne fs.write bleibt verboten" "@capabilities([system.exit, system.memory.heap, fs.read])
$IO
fn main(): int64 {
  var fd: int64 := open(\"/tmp/lyx_1830.bin\"c, 0, 0);
  if (fd < 0) { return 1; }
  var buf: int64 := alloc(16);
  poke8(buf, 66);
  sys_pwrite64(fd, buf, 1, 0);
  return 0;
}"

# Der Melderfall selbst: std.db.sqlite von OEFFNEN bis SCHLIESSEN. fs.delete
# gehoert dazu und ist keine Luecke — SQLite raeumt am Ende der Transaktion
# die Journaldatei weg, und Loeschen ist genau das Recht, das fs.delete
# beschreibt. Ohne fs.delete stirbt der Lauf zu Recht an unlink (87).
# Hier NICHT $IO (src.std.io): std.db.sqlite zieht std.alloc und std.string
# nach, und beide Baeume zusammen ergeben "mehrdeutiges Symbol" (die stdlib
# liegt doppelt, siehe CLAUDE.md).
runs "#1830 std.db.sqlite unter @capabilities" "@capabilities([system.exit, system.memory.heap, system.rand, fs.read, fs.write, fs.create, fs.meta, fs.delete])
import std.io;
import std.db.sqlite;
fn main(): int64 {
  var db: int64 := SQLiteOpen(\"/tmp/lyx_1830.db\"c);
  if (db == 0) { return 1; }
  SQLiteExec(db, \"CREATE TABLE IF NOT EXISTS t(a INTEGER); INSERT INTO t VALUES(42);\"c);
  SQLiteClose(db);
  return 0;
}"

# #2279: die Gegenseite dazu, und zwar als MESSUNG statt als Zusicherung.
# Gemeldet war "dateibasierte SQLite stirbt unter dem gehaerteten Profil mit
# Bad system call" — als Luecke im Filter. Es ist die GRENZE: ohne fs.delete
# verwirft der Filter `unlink`, mit dem die Journaldatei weggeraeumt wird.
# Nachgemessen mit --seccomp-trap (#1348): si_syscall=__NR_unlink. Von aussen
# ist die Nummer nicht bestimmbar, deshalb steht sie hier im Kommentar und
# nicht im Test.
#
# Der Fall stirbt erst beim ersten SCHREIBEN, nicht beim Oeffnen — ein Test,
# der nur SQLiteOpen prueft, waere gruen. Deshalb wird geschrieben.
blocked "#2279 std.db.sqlite ohne fs.delete bleibt verboten (unlink)" "@capabilities([system.exit, system.memory.heap, system.rand, fs.read, fs.write, fs.create, fs.meta])
import std.io;
import std.db.sqlite;
fn main(): int64 {
  var db: int64 := SQLiteOpen(\"/tmp/lyx_2279_test.db\"c);
  if (db == 0) { return 1; }
  SQLiteExec(db, \"CREATE TABLE IF NOT EXISTS t(a INTEGER); INSERT INTO t VALUES(42);\"c);
  SQLiteClose(db);
  return 0;
}"

# #2279: dieselbe Unit mit :memory: braucht KEINE fs-Capability. Das ist die
# dritte Seite der Messung: ohne sie koennte man den Fall darueber auch fuer
# "SQLite ist unter Haertung gar nicht benutzbar" halten.
runs "#2279 std.db.sqlite :memory: ohne fs-Capability" "@capabilities([system.exit, system.memory.heap, system.rand])
import std.io;
import std.db.sqlite;
fn main(): int64 {
  var db: int64 := SQLiteOpen(\":memory:\"c);
  if (db == 0) { return 1; }
  SQLiteExec(db, \"CREATE TABLE t(a INTEGER); INSERT INTO t VALUES(42);\"c);
  SQLiteClose(db);
  return 0;
}"

# --- #2098: network.unix und die Vereinigung der Socket-Familien ----------
# network.unix erlaubte nur socket(AF_UNIX) — bind/listen/accept/connect
# starben mit SIGSYS. Zusammen mit network.tcp.* gewann der TCP-Zweig einer
# if/else-if-Kette, und socket(AF_UNIX) starb ebenfalls. AF_INET6 fehlte.
UX='import std.net.socket;'
UXPROG='fn main(): int64 {
  unlink("/tmp/lyx_sc_probe_2098.sock"c);
  var s: UnixConn := UnixSocketNew();
  if (s.fd < 0) { return 1; }
  if (UnixSocketBind(s, "/tmp/lyx_sc_probe_2098.sock"c as int64) != 0) { return 2; }
  if (UnixSocketListen(s, 1) != 0) { return 3; }
  UnixSocketClose(s);
  unlink("/tmp/lyx_sc_probe_2098.sock"c);
  ZUSATZ
  return 0;
}'
unix_prog() { printf '%s' "${UXPROG/ZUSATZ/$1}"; }
runs "#2098: network.unix — socket, bind, listen" "@capabilities([network.unix, io.wait, memory.mmap, fs.delete])
$IO
$UX
$(unix_prog '')"
runs "#2098: network.unix + network.tcp.bind — Unix-Server UND TCP-Socket" "@capabilities([network.unix, network.tcp.bind, io.wait, memory.mmap, fs.delete])
$IO
$UX
$(unix_prog 'if (sys_socket(2, 1, 0) < 0) { return 4; }')"
runs "#2098: network.tcp.bind — AF_INET6-Stream" "@capabilities([network.tcp.bind, system.exit])
$IO
fn main(): int64 { if (sys_socket(10, 1, 0) < 0) { return 5; } return 0; }"
runs "#2098: network.udp.bind — AF_INET6-Datagramm" "@capabilities([network.udp.bind, system.exit])
$IO
fn main(): int64 { if (sys_socket(10, 2, 0) < 0) { return 6; } return 0; }"
# Gegenseite: was nicht deklariert ist, bleibt verboten.
blocked "#2098: nur network.unix — kein AF_INET-Socket" "@capabilities([network.unix, system.exit])
$IO
fn main(): int64 { var t: int64 := sys_socket(2, 1, 0); return 0; }"
# #3336: mit Netz-Recht fuehrt der Proxy socket() aus und lehnt eine nicht
# deklarierte Familie/Art mit -EACCES (-13) ab, statt dass der Hauptfilter den
# Prozess toetet. Gemessen wird die Ablehnung selbst, nicht nur "kein Socket".
runs "#2098/#3336: nur network.tcp.bind — kein AF_UNIX-Socket (EACCES vom Proxy)" "@capabilities([network.tcp.bind, system.exit])
$IO
fn main(): int64 { if (sys_socket(1, 1, 0) == 0 - 13) { return 0; } return 3; }"
runs "#2098/#3336: nur network.tcp.bind — kein UDP-Socket (EACCES vom Proxy)" "@capabilities([network.tcp.bind, system.exit])
$IO
fn main(): int64 { if (sys_socket(2, 2, 0) == 0 - 13) { return 0; } return 3; }"
# Bis 1.2.13F liess TCP + UDP zusammen socket() ganz ohne Pruefung zu —
# also auch AF_NETLINK (16), das keine der beiden Capabilities meint.
runs "#2098/#3336: TCP + UDP — kein AF_NETLINK-Socket (EACCES vom Proxy)" "@capabilities([network.tcp.connect, network.udp.connect, system.exit])
$IO
fn main(): int64 { if (sys_socket(16, 3, 0) == 0 - 13) { return 0; } return 3; }"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
test "$FAIL" -eq 0
