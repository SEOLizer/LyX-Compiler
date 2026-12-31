#!/usr/bin/env bash
# #4160: Aufruf ueber ein Interface ohne implementierende Klasse im Programm brach
# auf dem IR-Weg die Uebersetzung ab. Jetzt: uebersetzt, null-Empfaenger laeuft
# wie auf x86, und ein Aufruf mit Objekt-Zeiger scheitert LAUT statt still 0.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAIL=0; PASS=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$T/nul.lyx" <<'LYX'
pub type IProbe = interface {
  fn Wert(): int64;
  fn Gleit(): f64;
};

fn Frage(p: IProbe?): int64 {
  if (p == null) { return 5; }
  PrintLn(p.Gleit() + 1.0);
  return p.Wert();
}

fn main(): int64 {
  PrintLn(Frage(null));
  return 0;
}
LYX
# Empfaenger ist nicht null, aber keine Klasse hat die Methode (Cast).
cat > "$T/ruf.lyx" <<'LYX'
pub type IProbe = interface {
  fn Wert(): int64;
};
type TFremd = class {
  X: int64;
};

fn main(): int64 {
  var f: TFremd := new TFremd();
  var p: IProbe := (f as int64) as IProbe;
  PrintLn(p.Wert());
  return 0;
}
LYX

lauf() {   # $1 Ziel, $2 Emulator
  if ! "$LYXC" "$T/nul.lyx" --std-path="$REPO" --target="$1" -o "$T/n_$1" > "$T/$1.log" 2>&1; then
    bad "$1 uebersetzt"; grep -v '^ ' "$T/$1.log" | head -5; return
  fi
  local out; out=$( ulimit -c 0; ${2:-} "$T/n_$1" 2>&1 )
  [ "$out" = "5" ] && ok "$1 null-Empfaenger" || bad "$1: '$out'"
  if ! "$LYXC" "$T/ruf.lyx" --std-path="$REPO" --target="$1" -o "$T/r_$1" > "$T/r$1.log" 2>&1; then
    bad "$1 ruf.lyx uebersetzt"; grep -v '^ ' "$T/r$1.log" | head -5; return
  fi
  local rc; out=$( ulimit -c 0; ${2:-} "$T/r_$1" 2>&1 ); rc=$?
  case "$rc:$out" in
    0:*) bad "$1 Aufruf kehrte still zurueck: '$out'" ;;
    *"#4160"*) ok "$1 Aufruf scheitert laut (rc $rc)" ;;
    *) bad "$1 Aufruf: rc $rc '$out'" ;;
  esac
}
[ -n "$QEMU_ARM64" ] && lauf arm64 "$QEMU_ARM64" || echo "SKIP arm64"
[ -n "$QEMU_RISCV64" ] && lauf riscv64 "$QEMU_RISCV64" || echo "SKIP riscv64"
"$LYXC" "$T/nul.lyx" --std-path="$REPO" --target=lyxos -o "$T/n_lyxos" > "$T/lyxos.log" 2>&1 \
  && ok "lyxos uebersetzt" || bad "lyxos uebersetzt"
"$LYXC" "$T/nul.lyx" --std-path="$REPO" -o "$T/n_x" > "$T/x.log" 2>&1 && [ "$("$T/n_x")" = "5" ] \
  && ok "x86_64 unveraendert" || bad "x86_64"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
