#!/bin/bash
# #3687: cap_drop entzieht ein Recht unwiderruflich, auch bereits laufenden
# Faeden (TSYNC). Verweigerung toetet den Prozess (rc 159, SIGSYS).
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
ROOT=$PWD
T=$(mktemp -d)
F=0
ulimit -c 0
ok()  { echo "PASS $1"; }
bad() { echo "FAIL $1"; F=$((F+1)); tail -6 "$T/log"; }

K='@capabilities([fs.read, fs.delete, system.exit, system.memory.heap, system.memory.stack, process.fork, system.time])'
bau() { # name profil -- quelle auf stdin
  cat > "$T/$1.lyx"
  (ulimit -v 8000000; timeout 120 "$LYXC" --std-path="$ROOT" -I "$ROOT" --capability-profile="$2" "$T/$1.lyx" -o "$T/$1") >"$T/log" 2>&1
}
lauf() { (cd "$T" && timeout 20 "./$1" >"$T/aus" 2>&1); echo $?; }

# Ein Faden, der VOR dem Wechsel laeuft, loescht danach eine Datei.
faden() { # name mit-wechsel
  local w=""; [ "$2" = 1 ] && w='cap_drop("fs.delete"c);'
  bau "$1" legacy <<EOF
$K
import std.thread;
import std.time;
import std.io;
var los: int64 := 0;
fn weg(x: int64): int64 { while (los == 0) { Sleep(5); } DeleteFile2(); return 0; }
fn DeleteFile2() { sys_unlink("opfer"c); }
fn main(): int64 {
  var t: Thread := ThreadCreate(weg as int64, 0);
  Sleep(50);
  $w
  los := 1;
  Sleep(300);
  PrintStr("fertig\n"c);
  return 0;
}
EOF
}
for w in 0 1; do
  : > "$T/opfer"
  if faden "f$w" $w; then
    rc=$(lauf "f$w")
    if [ $w = 0 ]; then
      { [ "$rc" = 0 ] && [ ! -e "$T/opfer" ]; } && ok "ohne Wechsel: Faden loescht" || bad "ohne Wechsel rc=$rc"
    else
      { [ "$rc" = 159 ] && [ -e "$T/opfer" ]; } && ok "bestehender Faden: Loeschen nach Wechsel toedlich" || bad "Wechsel rc=$rc $(cat "$T/aus")"
    fi
  else bad "Bau f$w"; fi
done

# Hauptfaden: entzogen ist tot, behaltenes Recht geht, zweiter Wechsel erlaubt.
M='fn main(): int64 {\n  cap_drop("fs.delete"c);\n  var f: int64 := open("opfer"c, 0, 0);\n  if (f < 0) { return 3; }\n  close(f);\n  return 0;\n}'
: > "$T/opfer"
if printf '%s\n%b\n' "$K" "$M" | bau behalten legacy && [ "$(lauf behalten)" = 0 ]; then ok "behaltenes Recht geht"; else bad "behaltenes Recht"; fi
if printf '%s\n%b\n' "$K" "$M" | bau streng strict && [ "$(lauf streng)" = 0 ]; then ok "strict uebersetzt und laeuft"; else bad "strict"; fi
if printf '%s\nfn main(): int64 {\n  cap_drop("fs.delete"c);\n  sys_unlink("opfer"c);\n  return 0;\n}\n' "$K" | bau tot legacy && [ "$(lauf tot)" = 159 ] && [ -e "$T/opfer" ]; then ok "Hauptfaden: Loeschen nach Wechsel toedlich"; else bad "Hauptfaden"; fi

nein() { # name muster -- quelle auf stdin
  if bau "$1" legacy; then bad "$1: uebersetzt"; elif grep -q -- "$2" "$T/log"; then ok "$1"; else bad "$1"; fi; }
printf 'fn main(): int64 { cap_drop("fs.delete"c); return 0; }\n' | nein ohne_caps "ohne @capabilities"
printf '%s\nfn main(): int64 { cap_drop("fs.write"c); return 0; }\n' "$K" | nein nicht_erklaert "nicht in @capabilities"
printf '%s\nfn main(): int64 { cap_drop("fs.read"c); return 0; }\n' "$K" | nein nicht_trennbar "cap_drop:"
printf '%s\nfn main(): int64 { var s: pchar := "fs.delete"c; cap_drop(s); return 0; }\n' "$K" | nein kein_literal "Zeichenkettenliteral"
printf '@capabilities([fs.delete, network.tcp.connect])\nfn main(): int64 { cap_drop("fs.delete"c); return 0; }\n' | nein mit_proxy "Proxy"
for t in arm64 riscv64 win64 lyxos; do
  printf '%s\nfn main(): int64 { cap_drop("fs.delete"c); return 0; }\n' "$K" > "$T/z.lyx"
  if (ulimit -v 8000000; timeout 120 "$LYXC" --std-path="$ROOT" --target=$t "$T/z.lyx" -o "$T/z_$t") >"$T/log" 2>&1; then bad "$t: uebersetzt"; else ok "$t abgewiesen"; fi
done

echo "cap_drop: $F FAIL"
[ "$F" -eq 0 ]
