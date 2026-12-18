#!/usr/bin/env bash
# #3461: ein unbenutzter Ladezugriff auf null bricht auf allen Zielen ab —
# der Optimierer (ab -O1) darf ihn nicht streichen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

cat > "$TMP/feld.lyx" <<'LYX'
unit main;
type P = class { x: int64; };
fn g(): P? { return null; }
fn main(): int64 { var p: P := g() as P; var a: int64 := p.x; PrintStr("weiter\n"); return 0; }
LYX
cat > "$TMP/index.lyx" <<'LYX'
unit main;
fn g(): pchar { return null as pchar; }
fn main(): int64 { var p: pchar := g(); var a: int64 := p[3] as int64; PrintStr("weiter\n"); return 0; }
LYX
# Gegenfall: gueltiges Objekt, ebenfalls unbenutzt.
cat > "$TMP/gueltig.lyx" <<'LYX'
unit main;
type P = class { x: int64; };
fn main(): int64 { var p: P := new P(); var a: int64 := p.x; PrintStr("weiter\n"); return 0; }
LYX

for ziel in x86 arm64 riscv; do
  case $ziel in
    x86)   opt="";               run="" ;;
    arm64) opt="--target=arm64"; run="$QEMU_ARM64" ;;
    riscv) opt="--target=riscv"; run="$QEMU_RISCV64" ;;
  esac
  if [ $ziel != x86 ] && [ -z "$run" ]; then echo "FAIL qemu fuer $ziel fehlt"; FAIL=1; continue; fi
  for o in -O0 -O2; do
    for fall in feld:139: index:139: gueltig:0:weiter; do
      IFS=: read -r name sollrc sollaus <<<"$fall"
      if ! "$LYXC" "$TMP/$name.lyx" --std-path="$ROOT" $opt $o -o "$TMP/bin" >"$TMP/c.log" 2>&1; then
        echo "FAIL $name $ziel $o: uebersetzt nicht"; FAIL=1; continue
      fi
      aus="$( (ulimit -c 0; exec timeout 60 $run "$TMP/bin") 2>/dev/null )"; rc=$?
      if [ "$rc" = "$sollrc" ] && [ "$aus" = "$sollaus" ]; then echo "PASS $name $ziel $o"
      else echo "FAIL $name $ziel $o: rc=$rc aus='$aus' (soll rc=$sollrc '$sollaus')"; FAIL=1; fi
    done
  done
done
exit $FAIL
