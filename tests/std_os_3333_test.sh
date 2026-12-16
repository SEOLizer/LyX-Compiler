#!/usr/bin/env bash
# tests/std_os_3333_test.sh — std.os: Dateiabfragen, Pfad und Zielangaben
# liefern Werte statt Stubs (#3333).
#
# Gemessen wird die WIRKUNG: is_directory/is_file gegen echte Verzeichnisse,
# Dateien und fehlende Pfade; path_dirname gegen Sollwerte, die von Hand
# gerechnet sind (nicht aus dem Lauf abgeschrieben); get_os_version gegen
# `uname -r` des Wirts; get_arch auf dem Ziel arm64 unter qemu.
# Jeder Fall prueft BEIDE Seiten (Verzeichnis ja/nein, Datei ja/nein).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'chmod -R u+rwx "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

mkdir "$TMP/verz" "$TMP/gesperrt"
: > "$TMP/datei"
: > "$TMP/gesperrte_datei"
chmod 000 "$TMP/gesperrt" "$TMP/gesperrte_datei"

# --- Dateiabfragen und Pfade (x86-Wirt) -------------------------------------
cat > "$TMP/a.lyx" <<'EOF'
import std.io;
import std.os;
fn b(v: bool): pchar { if (v) { return "1"; } return "0"; }
fn main(): int64 {
  Print("dir_verz=" + b(is_directory("@VERZ@")) + "\n");
  Print("file_verz=" + b(is_file("@VERZ@")) + "\n");
  Print("dir_datei=" + b(is_directory("@DATEI@")) + "\n");
  Print("file_datei=" + b(is_file("@DATEI@")) + "\n");
  Print("dir_fehlt=" + b(is_directory("@VERZ@/fehlt")) + "\n");
  Print("file_fehlt=" + b(is_file("@VERZ@/fehlt")) + "\n");
  Print("dir_null=" + b(is_directory(0 as pchar)) + "\n");
  Print("dir_mode000=" + b(is_directory("@GESPERRT@")) + "\n");
  Print("file_mode000=" + b(is_file("@GESPERRTE@")) + "\n");
  Print("dn1=[" + path_dirname("a/b/c") + "]\n");
  Print("dn2=[" + path_dirname("c") + "]\n");
  Print("dn3=[" + path_dirname("/a") + "]\n");
  Print("dn4=[" + path_dirname("/") + "]\n");
  Print("dn5=[" + path_dirname("a/b/") + "]\n");
  Print("dn6=[" + path_dirname("a/b//c") + "]\n");
  Print("dn7=[" + path_dirname("//a") + "]\n");
  Print("os=[" + get_os_name() + "]\n");
  Print("ver=[" + get_os_version() + "]\n");
  Print("arch=[" + get_arch() + "]\n");
  return 0;
}
EOF
sed -e "s|@VERZ@|$TMP/verz|g" -e "s|@DATEI@|$TMP/datei|g" -e "s|@GESPERRT@|$TMP/gesperrt|g" -e "s|@GESPERRTE@|$TMP/gesperrte_datei|g" "$TMP/a.lyx" > "$TMP/x.lyx"

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/x.lyx" -o "$TMP/x") >"$TMP/x.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/x" > "$TMP/x.out" 2>&1
  get() { grep "^$1=" "$TMP/x.out" | head -1 | cut -d= -f2-; }

  [ "$(get dir_verz)" = 1 ] && ok "is_directory(Verzeichnis) ist true" || no "is_directory(Verzeichnis)" "erhalten '$(get dir_verz)'"
  [ "$(get file_verz)" = 0 ] && ok "is_file(Verzeichnis) ist false" || no "is_file(Verzeichnis)" "erhalten '$(get file_verz)'"
  [ "$(get dir_datei)" = 0 ] && ok "is_directory(Datei) ist false" || no "is_directory(Datei)" "erhalten '$(get dir_datei)'"
  [ "$(get file_datei)" = 1 ] && ok "is_file(Datei) ist true" || no "is_file(Datei)" "erhalten '$(get file_datei)'"
  [ "$(get dir_fehlt)" = 0 ] && ok "is_directory(fehlend) ist false" || no "is_directory(fehlend)" "erhalten '$(get dir_fehlt)'"
  [ "$(get file_fehlt)" = 0 ] && ok "is_file(fehlend) ist false" || no "is_file(fehlend)" "erhalten '$(get file_fehlt)'"
  [ "$(get dir_null)" = 0 ] && ok "is_directory(Nullzeiger) ist false" || no "is_directory(Nullzeiger)" "erhalten '$(get dir_null)'"
  # Modus 000: stat(2) braucht nur Suchrecht im Elternverzeichnis, kein open().
  [ "$(get dir_mode000)" = 1 ] && ok "is_directory(Verzeichnis Modus 000) ist true" || no "is_directory Modus 000" "erhalten '$(get dir_mode000)'"
  [ "$(get file_mode000)" = 1 ] && ok "is_file(Datei Modus 000) ist true" || no "is_file Modus 000" "erhalten '$(get file_mode000)'"

  # Sollwerte von Hand: a/b/c -> a/b, c -> "", /a -> /, / -> /, a/b/ -> a,
  # a/b//c -> a/b, //a -> /
  [ "$(get dn1)" = "[a/b]" ] && ok "path_dirname(a/b/c) = a/b" || no "path_dirname(a/b/c)" "erhalten $(get dn1)"
  [ "$(get dn2)" = "[]" ] && ok "path_dirname(c) = leer" || no "path_dirname(c)" "erhalten $(get dn2)"
  [ "$(get dn3)" = "[/]" ] && ok "path_dirname(/a) = /" || no "path_dirname(/a)" "erhalten $(get dn3)"
  [ "$(get dn4)" = "[/]" ] && ok "path_dirname(/) = /" || no "path_dirname(/)" "erhalten $(get dn4)"
  [ "$(get dn5)" = "[a]" ] && ok "path_dirname(a/b/) = a" || no "path_dirname(a/b/)" "erhalten $(get dn5)"
  [ "$(get dn6)" = "[a/b]" ] && ok "path_dirname(a/b//c) = a/b" || no "path_dirname(a/b//c)" "erhalten $(get dn6)"
  [ "$(get dn7)" = "[/]" ] && ok "path_dirname(//a) = /" || no "path_dirname(//a)" "erhalten $(get dn7)"

  # Wirtsversion gegenrechnen: uname -r
  [ "$(get ver)" = "[$(uname -r)]" ] && ok "get_os_version = uname -r" || no "get_os_version" "erhalten $(get ver), uname -r = $(uname -r)"
  [ "$(get os)" = "[Linux]" ] && ok "get_os_name auf Linux-Ziel = Linux" || no "get_os_name" "erhalten $(get os)"
  [ "$(get arch)" = "[x86_64]" ] && ok "get_arch auf x86-64-Ziel = x86_64" || no "get_arch" "erhalten $(get arch)"
else
  no "x86-Lauf" "Uebersetzung: $(grep -i error "$TMP/x.log" | head -1)"
fi

# --- get_arch auf dem Ziel arm64 (qemu) --------------------------------------
cat > "$TMP/arm.lyx" <<'EOF'
import std.io;
import std.os;
fn main(): int64 {
  Print(get_arch());
  Print(" ");
  Print(get_os_name());
  Print(" ");
  if (is_directory("/")) { Print("d"); }
  return 0;
}
EOF
if [ -n "$QEMU_ARM64" ]; then
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/arm.lyx" -o "$TMP/arm") >"$TMP/arm.log" 2>&1; then
    got="$(timeout 60 "$QEMU_ARM64" "$TMP/arm" 2>/dev/null)"
    # Ziel arm64: Architektur aus TARGET_IS_ARM64, Name Linux, / ist ein Verzeichnis
    # (st_mode-Versatz der arm64-Struktur, #2802).
    [ "$got" = "aarch64 Linux d" ] && ok "arm64 (qemu): get_arch = aarch64, get_os_name = Linux, is_directory(/)" || no "arm64 (qemu)" "erhalten '$got'"
  else no "arm64-Lauf" "Uebersetzung: $(grep -i error "$TMP/arm.log" | head -1)"; fi
else echo "SKIP arm64: kein qemu-aarch64"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
