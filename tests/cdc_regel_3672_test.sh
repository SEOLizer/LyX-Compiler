#!/usr/bin/env bash
# tests/cdc_regel_3672_test.sh -- #3672: E in A∪R, E ∩ F leer, CDC001/003/004 mit Aufrufpfad
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
S=--capability-profile=strict
A=--capability-profile=audit
M='fn main(): int64 { return 0; }'
R='fn main(): int64 { var b: int64 := alloc(64); if (ReadFile("/etc/hostname"c, b as pchar, 63) > 0) { return 0; } return 1; }'
bau() { local n="$1"; printf '%b\n' "$2" > "$TMP/$n.lyx"; shift 2; rm -f "$TMP/$n"
  (cd "$TMP" && timeout 120 "$LYXC" "$n.lyx" -I . --std-path="$ROOT" "$@" -o "$n" > "$n.o" 2>&1); }
gut() { local n="$1"; if ! bau "$@"; then nok "$n: $(grep -a error "$TMP/$n.o" | head -3)"; return 1; fi
  if (cd "$TMP" && "./$n" >/dev/null 2>&1); then ok "$n"; else nok "$n: Lauf rc $?"; fi; }
schlecht() { local n="$1" text="$2"; shift 2
  if bau "$n" "$@"; then nok "$n: uebersetzt"; return; fi
  if grep -aqF -- "$text" "$TMP/$n.o" && [ ! -e "$TMP/$n" ]; then ok "$n"; else nok "$n: $(grep -a 'error\|CDC' "$TMP/$n.o" | head -3)"; fi; }
hat() { if grep -aqF -- "$2" "$TMP/$1.o"; then ok "$1 meldet: $2"; else nok "$1: fehlt '$2'"; fi; }

W='fn save() { var b: int64 := alloc(64); WriteFile("cdc.tmp"c, b as pchar, 1); }'
# CDC001 in jedem Profil, mit Pfad; kein Erzeugnis
for p in legacy strict audit; do
  schlecht f_$p "error: CDC001" "@forbid([fs.write])\nimport std.fs;\n$W\nfn main(): int64 { save(); return 0; }" --capability-profile=$p
  hat f_$p "-> save (f_$p.lyx:3) -> WriteFile ("
  hat f_$p "Verbot: @forbid([fs.write])"
done
gut f_unbenutzt "@forbid([fs.write])\nimport std.fs;\n$R"
schlecht f_heap "CDC001" '@forbid([system.memory.heap])\nfn main(): int64 { var a: int64[512]; a[0] := 1; return a[0] - 1; }'
gut f_rahmen '@forbid([system.memory.heap])\nfn main(): int64 { var a: int64[4]; a[0] := 1; return a[0] - 1; }'
# Verbot aus einer importierten Unit, als Quelle und als .lyu
mkdir -p "$TMP/u"
printf 'unit u.q;\n@forbid([fs.write])\npub fn F(): int64 { return 1; }\n' > "$TMP/u/q.lyx"
schlecht f_unit "CDC001" "import u.q;\nimport std.fs;\n$W\nfn main(): int64 { save(); return F(); }"
(cd "$TMP" && "$LYXC" u/q.lyx --compile-unit --with-objcode -o u/q.lyu > q.o 2>&1) || nok "compile-unit: $(cat "$TMP/q.o")"
mv "$TMP/u/q.lyx" "$TMP/u/q.quelle"
schlecht f_lyu "CDC001" "import u.q;\nimport std.fs;\n$W\nfn main(): int64 { save(); return F(); }"

# CDC003: strict Fehler, audit Bericht, legacy wie bisher
Q="import std.fs;\n$R"
gut r_legacy "$Q"
schlecht r_strict "error: CDC003: Effekt ohne Recht: fs.read" "$Q" $S
gut r_audit "$Q" $A; hat r_audit "audit: CDC003"; hat r_audit "CDC-Ergebnis: FAIL"
gut r_pilot '@capabilities([fs.read(path: "/etc")])\n'"$Q" $S; hat r_pilot "CDC-Ergebnis: PASS"
gut r_ungenutzt "@capabilities([fs.read, fs.delete])\n$Q" $S; hat r_ungenutzt "ungenutztes Recht: fs.delete"
gut r_konsole 'import std.io;\nfn main(): int64 { PrintStrLn("x"c); return 0; }' $S

# CDC004: Funktionszeiger
Z='fn h(f: fn(): int64, k: int64): int64 { if (k > 0) { return f(); } return 0; }\nfn main(): int64 { var n: int64 := 4096; return h(n, 0); }'
gut z_legacy "$Z"
schlecht z_strict "CDC004" "$Z" $S
gut z_verbot "@forbid([fs.write])\n$Z"; hat z_verbot "warning: CDC004"; hat z_verbot "UNPROVEN"

# grant/restrict: strict prueft die erreichbaren Effekte des Imports
G='@capabilities([fs.read])\nimport std.fs grant [fs.read];\n'"$R"
schlecht g_legacy "grant fuehrt nicht" "$G"
gut g_strict "$G" $S
gut g_restrict '@capabilities([fs.read])\nimport std.fs restrict [fs.read];\n'"$R" $S
schlecht g_ueber "erreicht einen Effekt ausserhalb von grant/restrict: fs.write" "@capabilities([fs.read, fs.write, fs.create])\nimport std.fs grant [fs.read];\nfn main(): int64 { var b: int64 := alloc(64); WriteFile(\"cdc.tmp\"c, b as pchar, 1); return 0; }" $S
schlecht g_eskaliert "nicht in Parent" "@capabilities([fs.read])\nimport std.fs grant [fs.read, fs.write];\n$R" $S
schlecht g_argument "Argument in grant/restrict" '@capabilities([fs.read])\nimport std.fs grant [fs.read(path: "/etc")];\n'"$R" $S
schlecht m_heap "CDC001" '@forbid([system.memory.heap])\nfn f(): int64 { var a: int64[512]; a[0] := 1; return a[0] - 1; }\nfn main(): int64 { return f(); }' --gc-functions --effects --evidence-report ev.json
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
