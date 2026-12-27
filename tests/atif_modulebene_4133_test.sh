#!/usr/bin/env bash
# tests/atif_modulebene_4133_test.sh -- #4133: Deklarationen in @if-Bloecken auf
# Modulebene gehoeren zum Modul: fuer Effektanalyse, Audit, Linter und .lyu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { timeout 120 "$LYXC" --std-path="$ROOT" "$@" > log 2>&1; }

F='fn g(): int64 { PrintLn("x"c); return 0; }\nfn f(a: int64): int64 { return g(); }'
M='fn main(): int64 { return f(1); }'
for w in if else nested; do
  case $w in
    if)     printf "@if (TARGET_LINUX) {\n$F\n}\n$M\n" > $w.lyx;;
    else)   printf "@if (TARGET_WINDOWS) {\n} @else {\n$F\n}\n$M\n" > $w.lyx;;
    nested) printf "@if (TARGET_LINUX) {\n@if (TARGET_IS_X86_64) {\n$F\n}\n}\n$M\n" > $w.lyx;;
  esac
  if bau --effects $w.lyx -o $w && grep -aqF "Effektergebnis: PASS" log && grep -aqF "PrintLn" log; then ok effekte_$w; else nok effekte_$w; fi
done

# Vertraege an Funktionen im @if: vorher still ohne Pruefung bzw. DEC002.
A='var p: int64 := alloc(8); return a;'
for k in '@no_heap' '@performance(max_heap: 0)'; do
  printf "import std.alloc;\n@if (TARGET_LINUX) {\n$k\nfn f(a: int64): int64 { $A }\n}\n$M\n" > h.lyx
  if ! bau h.lyx -o h && grep -aqF 'LYX-PERF-002' log; then ok "vertrag $k"; else nok "vertrag $k: $(head -2 log)"; fi
done
printf 'type Raw = int64 range -1000..1000;\n@if (TARGET_LINUX) {\n@accuracy(abs: 0.000001, rel: 0.0)\n@numeric(mode: precision, bits: 53)\nfn d(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }\nfn f(raw: Raw): int64 {\n  @decision(exact) if (d(raw) >= 20.3) { return 1; }\n  return 0; }\n}\nfn main(): int64 { return f(1); }\n' > dc.lyx
if bau dc.lyx -o dc; then ok decision_atif; else nok "decision_atif: $(grep -a DEC log | head -2)"; fi

# SpawnWithPipes ruft Funktionen aus dem @if-Block von std/process.lyx.
CAPS='system.exit, system.memory.heap, fs.write, network.tcp.bind, network.tcp.connect, network.udp.bind, network.udp.connect, network.unix, network.raw, process.fork, process.exec, io.fd'
printf 'import std.process;\n@capabilities([%s])\nfn main(): int64 {\n  var a: int64 := alloc(8); var b: int64 := alloc(8);\n  SpawnWithPipes("/bin/cat"c, a, b);\n  return 0;\n}\n' "$CAPS" > sp.lyx
if bau --capability-profile=audit sp.lyx -o sp && grep -aqF "CDC-Ergebnis: PASS" log; then ok spawn_audit; else nok "spawn_audit: $(grep -a UNPROVEN log | head -3)"; fi

# Linter: jeder Zweig genau einmal (gewaehlt und verworfen).
printf '@if (TARGET_LINUX) {\nfn a(): int64 { var y: int64 := 2; return 0; }\n} @else {\nfn b(): int64 { var q: int64 := 3; return 0; }\n}\nfn main(): int64 { return a(); }\n' > l.lyx
bau --lint-only --warn-all l.lyx -o l
if [ "$(grep -ac "W001 unused variable 'y'" log)" = 1 ] && [ "$(grep -ac "W001 unused variable 'q'" log)" = 1 ]; then ok linter_einmal; else nok "linter: $(grep -a W001 log)"; fi

# .lyu: auch die Deklarationen im @if werden exportiert.
mkdir lu
printf 'unit lu.u;\n@if (TARGET_LINUX) {\npub fn a(): int64 { return 1; }\npub var v: int64 := 2;\n} @else {\npub fn a(): int64 { return 9; }\n}\npub fn b(): int64 { return a(); }\n' > lu/u.lyx
printf 'import lu.u;\nfn main(): int64 { return b() + v; }\n' > lm.lyx
if bau --compile-unit --target=arm64 lu/u.lyx -o lu/u.lyu && rm lu/u.lyx && bau --target=arm64 lm.lyx -o lm; then
  ok lyu_export
  if [ -n "$QEMU_ARM64" ]; then timeout 20 "$QEMU_ARM64" ./lm; rc=$?; [ $rc = 3 ] && ok lyu_lauf || nok "lyu_lauf rc=$rc"; else echo "HINWEIS qemu-aarch64 fehlt"; fi
else nok "lyu_export: $(grep -a error log | head -3)"; fi
exit $FAIL
