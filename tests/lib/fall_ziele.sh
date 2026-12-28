# tests/lib/fall_ziele.sh -- ein Programm (mit Units) auf x86_64, arm64 und
# riscv64 uebersetzen, ausfuehren und die AUSGABE vergleichen (#4149, #4148).
#
#   . "$ROOT/tests/lib/fall_ziele.sh"
#   quelle <fall> <datei> <<'LYX' ... LYX
#   fall <fall> <erwartete Ausgabe> [Ziele] [Wege: quelle lyu]
#   ende
ROOT="${ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }
bau() { (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$@") >"$TMP/log" 2>&1; }
quelle() { mkdir -p "$TMP/$1"; cat > "$TMP/$1/$2"; }
fall() {
  local d="$TMP/$1" z w u out r cf mf b
  for z in ${3:-x86_64 arm64 riscv64}; do
    case $z in x86_64) r=""; mf=""; cf="--with-objcode" ;;
      arm64) r="$QEMU_ARM64"; mf="--target=$z"; cf="$mf" ;;
      riscv64) r="$QEMU_RISCV64"; mf="--target=$z"; cf="$mf" ;; esac
    [ $z = x86_64 ] || [ -n "$r" ] || { echo "SKIP $1 $z"; continue; }
    for w in ${4:-quelle}; do
      b="$(mktemp -d -p "$d")"; cp "$d/m.lyx" "$b/"
      # Units in Namensreihenfolge: a.lyx vor b.lyx, die a importiert.
      for u in "$d"/*.lyx; do
        [ "$(basename "$u")" = m.lyx ] && continue
        if [ $w = quelle ]; then cp "$u" "$b/"
        else bau $cf -I "$b" --compile-unit "$u" -o "$b/$(basename "$u" .lyx).lyu" || no "$1 $z: compile-unit $(grep -m2 -i error "$TMP/log")"; fi
      done
      if ! (cd "$b" && bau $mf -I. m.lyx -o m); then no "$1 $z $w: $(grep -m2 -i error "$TMP/log")"; continue; fi
      out=$(ulimit -c 0; timeout 30 $r "$b/m" 2>&1)
      [ "$out" = "$2" ] && echo "PASS $1 $z $w" || no "$1 $z $w: '$out' statt '$2'"
    done
  done
}
ende() { [ $FAIL -eq 0 ] && echo "ALL PASS"; exit $FAIL; }
