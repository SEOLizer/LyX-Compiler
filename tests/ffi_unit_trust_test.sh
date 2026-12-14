#!/usr/bin/env bash
# tests/ffi_unit_trust_test.sh — FFI-Trust-Grenze von --compile-unit.
#
# Beim Import gelten std.*/src.*-Units als Binding-Layer (TCB): ihre Externs
# dürfen FFI_CLASS_UNKNOWN sein. Als ROOT-Modul war dieselbe Unit dagegen
# untrusted — dadurch ließen sich 15 stdlib-Units nicht mehr zu .lyu
# vorkompilieren, was `make package` betraf, nicht nur den Compile-Sweep.
#
# Das Vertrauen kommt vom PFAD (std/, src/, data/), nicht aus einer
# Selbstauskunft der Datei — und seit #2202 zusaetzlich von der HERKUNFT: die
# Datei muss kanonisch im massgeblichen Baum liegen (--std-path, sonst die
# Installation). Ein Segment `std/` in $TMP reicht nicht mehr. Dieser Test
# haelt beide Seiten fest: die stdlib-Unit compiliert mit genanntem Baum,
# Code ausserhalb bleibt fail-closed — auch mit `unit std.x;` und auch in
# einem Verzeichnis namens std/.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"
# #3182: Die Sonde liegt in einem EIGENEN Baum ($TMP/baum/std/), nicht in
# $ROOT/std/. Bis 1.3.3B legte dieser Test sie in den GETEILTEN Baum, waehrend
# andere Tests darin uebersetzen; der Messpunkt hing damit an einem Zustand,
# den der Test nicht allein herstellt. Was geprueft wird, aendert sich nicht:
# das Vertrauen kommt vom GENANNTEN Baum (--std-path), nicht davon, welcher
# Baum es ist.
BAUM="$TMP/baum"; mkdir -p "$BAUM/std"
SONDE="$BAUM/std/_ffi_trust_probe.lyx"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# --- 1. stdlib-Unit im std-Baum: unbekanntes FFI-Symbol erlaubt (TCB) ---
cat > "$SONDE" <<'EOF'
unit std._ffi_trust_probe;
extern fn some_unknown_probe_symbol(a: int64): int64 link "libprobe.so";
pub fn probe(): int64 { return some_unknown_probe_symbol(1); }
EOF
rm -f "$TMP/probe.lyu"
out=$("$LYXC" --std-path="$BAUM" --compile-unit "$SONDE" -o "$TMP/probe.lyu" 2>&1); rc=$?
if [ -f "$TMP/probe.lyu" ]; then ok "std_tree_unit_trusted"
elif lyxc_guard_abgebrochen "$rc" "$out"; then no "std_tree_unit_trusted" "$(lyxc_guard_grund "$rc")"
else no "std_tree_unit_trusted" "stdlib-Unit ließ sich nicht vorkompilieren"; fi

# --- 1b. #2202: dieselbe Datei in einem FREMDEN Verzeichnis namens std/ ---
# Hat das Segment `std/`, liegt aber nicht im genannten Baum: fail-closed.
mkdir -p "$TMP/fremd/std"
cp "$SONDE" "$TMP/fremd/std/_ffi_trust_probe.lyx"
rm -f "$TMP/fremd.lyu"
out=$("$LYXC" --std-path="$BAUM" --compile-unit "$TMP/fremd/std/_ffi_trust_probe.lyx" -o "$TMP/fremd.lyu" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then no "foreign_std_dir_fail_closed" "$(lyxc_guard_grund "$rc")"
elif [ ! -f "$TMP/fremd.lyu" ] && echo "$out" | grep -q "Fail-Closed"; then ok "foreign_std_dir_fail_closed"
else no "foreign_std_dir_fail_closed" "Verzeichnisname std/ reichte fuer Vertrauen — Bypass (#2202)"; fi

# --- 2. Gleiche Datei AUSSERHALB des Baums: fail-closed, trotz `unit std.*` ---
cp "$SONDE" "$TMP/outside.lyx"
rm -f "$TMP/outside.lyu"
out=$("$LYXC" --compile-unit "$TMP/outside.lyx" -o "$TMP/outside.lyu" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then no "outside_tree_fail_closed" "$(lyxc_guard_grund "$rc")"
elif [ ! -f "$TMP/outside.lyu" ] && echo "$out" | grep -q "Fail-Closed"; then ok "outside_tree_fail_closed"
else no "outside_tree_fail_closed" "Selbstauskunft 'unit std.*' reichte für Vertrauen — Bypass"; fi

# --- 3. Normales Programm bleibt fail-closed ---
cat > "$TMP/prog.lyx" <<'EOF'
extern fn some_unknown_probe_symbol(a: int64): int64 link "libprobe.so";
fn main(): int64 { return some_unknown_probe_symbol(1); }
EOF
rm -f "$TMP/prog"
out=$("$LYXC" "$TMP/prog.lyx" -o "$TMP/prog" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then no "program_fail_closed" "$(lyxc_guard_grund "$rc")"
elif [ ! -f "$TMP/prog" ] && echo "$out" | grep -q "Fail-Closed"; then ok "program_fail_closed"
else no "program_fail_closed" "User-Programm durfte unbekanntes FFI-Symbol deklarieren"; fi

# --- 4. Blacklist gilt auch im std-Baum (execve bleibt verboten) ---
# #1179: Die Sonde trug bis 1.0.16J keine link-Klausel. Das Symbol waere also
# ohnehin nie gebunden worden; geprueft wurde die Blacklist an einer
# Deklaration, die gar nichts bewirkt haette. Jetzt mit link — so trifft der
# Test die Sperre und nicht den Nebeneffekt.
cat > "$SONDE" <<'EOF'
unit std._ffi_trust_probe;
extern fn execve(path: pchar, argv: pchar, envp: pchar): int64 link "libc.so.6";
pub fn f(): int64 { return 0; }
EOF
rm -f "$TMP/bl.lyu"
out=$("$LYXC" --std-path="$BAUM" --compile-unit "$SONDE" -o "$TMP/bl.lyu" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then no "blacklist_still_enforced" "$(lyxc_guard_grund "$rc")"
elif [ ! -f "$TMP/bl.lyu" ] && echo "$out" | grep -q "Blacklist"; then ok "blacklist_still_enforced"
else no "blacklist_still_enforced" "Vertrauen hat die FFI-Blacklist ausgehebelt"; fi

# --- 5. Compiler-eigene Symbole brauchen keine extern-Deklaration ---
#
# #1179: Hier stand die Erwartung, dass eine link-LOSE extern-Deklaration im
# std-Baum zulaessig bleibt ("stdlib-interne Builtins"). Nachgemessen traegt
# diese Konvention nichts: `extern fn fork(): int64;` band nie ein Symbol, der
# Aufruf war ein No-op. Belegt mit 1.0.16F — ein Programm mit `fork()` und
# einer Ausgabe danach druckte EINE Zeile statt zwei, das Kind entstand also
# nie. Die Deklaration liess sich uebersetzen; gewirkt hat sie nicht.
#
# Was der Compiler wirklich bereitstellt, heisst `sys_fork` und braucht GAR
# KEINE Deklaration. Genau das haelt dieser Test jetzt fest, dazu die
# Gegenprobe, dass die link-lose Form auch im std-Baum gemeldet wird.
cat > "$SONDE" <<'EOF'
unit std._ffi_trust_probe;
pub fn f(): int64 { return sys_fork(); }
EOF
rm -f "$TMP/fk.lyu"
out=$("$LYXC" --std-path="$BAUM" --compile-unit "$SONDE" -o "$TMP/fk.lyu" 2>&1); rc=$?
if [ -f "$TMP/fk.lyu" ]; then ok "stdlib_builtin_no_decl_needed"
elif lyxc_guard_abgebrochen "$rc" "$out"; then no "stdlib_builtin_no_decl_needed" "$(lyxc_guard_grund "$rc")"
else no "stdlib_builtin_no_decl_needed" "Builtin sys_fork wurde im std-Baum abgelehnt"; fi

cat > "$SONDE" <<'EOF'
unit std._ffi_trust_probe;
extern fn fork(): int64;
pub fn f(): int64 { return fork(); }
EOF
rm -f "$TMP/nl.lyu"
out=$("$LYXC" --std-path="$BAUM" --compile-unit "$SONDE" -o "$TMP/nl.lyu" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then no "stdlib_linkless_extern_rejected" "$(lyxc_guard_grund "$rc")"
elif [ ! -f "$TMP/nl.lyu" ] && echo "$out" | grep -q "link-Klausel"; then ok "stdlib_linkless_extern_rejected"
else no "stdlib_linkless_extern_rejected" "link-lose Deklaration im std-Baum blieb unbeanstandet"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
