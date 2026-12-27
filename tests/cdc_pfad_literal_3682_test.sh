#!/bin/bash
# #3682: ein woertlicher Pfad ausserhalb path: ist in strict ein Buildfehler
# (audit: Bericht, legacy unveraendert). Beide Seiten: innen und berechnete
# Pfade bleiben frei.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
T=$(mktemp -d)
F=0
ok()  { echo "PASS $1"; }
bad() { echo "FAIL $1"; F=$((F+1)); tail -12 "$T/log"; }

bau() { # name erwartete-rc muster profil -- rumpf auf stdin
  { printf 'unit p;\n@capabilities([fs.read(path: "/etc/myapp"), fs.write(path: "/var/lib/myapp/"), fs.create(path: "/var/lib/myapp"), system.exit, system.memory.heap, system.memory.stack])\nimport std.fs;\n'; cat; } > "$T/p.lyx"
  timeout 120 "$LYXC" --std-path=. --capability-profile="$4" "$T/p.lyx" -o "$T/p" >"$T/log" 2>&1
  local rc=$?
  if [ "$rc" = "$2" ] && { [ -z "$3" ] || grep -q -- "$3" "$T/log"; }; then ok "$1"; else bad "$1 (rc=$rc, erwartet $2 '$3')"; fi
}

bau "ReadFile ausserhalb (ueber std.fs)" 1 'CDC003: Pfad ausserhalb path: fs.read "/etc/passwd"' strict <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); return ReadFile("/etc/passwd"c, b as pchar, 7); }
EOF
bau "Praefix ist keine Komponente" 1 '"/etc/myapp2/a"' strict <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); return ReadFile("/etc/myapp2/a"c, b as pchar, 7); }
EOF
bau "open lesend ausserhalb" 1 'fs.read "/etc/shadow"' strict <<'EOF'
fn main(): int64 { return open("/etc/shadow"c, 0, 0); }
EOF
bau "eigene Huellfunktion" 1 'fs.write "/tmp/x"' strict <<'EOF'
fn speichere(wohin: pchar) { var b: int64 := alloc(8); WriteFile(wohin, b as pchar, 1); }
fn main(): int64 { speichere("/tmp/x"c); return 0; }
EOF
{ printf '@capabilities([fs.read(path: "/etc")])\nfn main(): int64 { return open("/etc/hostname"c, 0, 0) - 3; }\n'; } > "$T/c.lyx"
if timeout 120 "$LYXC" --std-path=. --capability-profile=strict "$T/c.lyx" -o "$T/c" >"$T/log" 2>&1; then ok "path: auf c endend"; else bad "path: auf c endend"; fi
bau "innen ist frei" 0 "" strict <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); ReadFile("/etc/myapp/a"c, b as pchar, 7); WriteFile("/var/lib/myapp/z"c, b as pchar, 1); return 0; }
EOF
bau "relativer Pfad bleibt ungeklaert" 0 "statisch ungeklaert" strict <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); ReadFile("a/b"c, b as pchar, 7); ReadFile("/etc/myapp/../passwd"c, b as pchar, 7); return 0; }
EOF
bau "neu belegter Parameter" 0 "" strict <<'EOF'
fn f(p: pchar) { p := "/etc/myapp/a"c; var x: int64 := open(p, 0, 0); }
fn main(): int64 { f("/etc/passwd"c); return 0; }
EOF
bau "eigene Funktion wie ein Builtin" 0 "" strict <<'EOF'
fn stat(s: pchar): int64 { return StrLen(s); }
fn main(): int64 { return stat("/etc/passwd"c) - 11; }
EOF
bau "verdeckter Parameter" 0 "" strict <<'EOF'
fn f(p: pchar) { if (1 == 1) { var p: pchar := "/etc/myapp/a"c; var x: int64 := open(p, 0, 0); } }
fn main(): int64 { f("/etc/passwd"c); return 0; }
EOF
bau "audit meldet nur" 0 'audit: CDC003: Pfad ausserhalb' audit <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); return ReadFile("/etc/passwd"c, b as pchar, 7); }
EOF
{ printf 'unit p;\n@capabilities([fs.read(path: "/etc/myapp"), fs.meta])\nfn main(): int64 { var f: int64 := stat("/tmp/x"c, 0); return 0; }\n'; } > "$T/u.lyx"
timeout 120 "$LYXC" --std-path=. --capability-profile=audit "$T/u.lyx" -o "$T/u" >"$T/log" 2>&1
if grep -q "ausserhalb path" "$T/log"; then bad "Recht ohne path: ist nicht beschraenkt"; else ok "Recht ohne path: ist nicht beschraenkt"; fi
bau "legacy unveraendert" 0 "" legacy <<'EOF'
fn main(): int64 { var b: int64 := alloc(8); ReadFile("/etc/passwd"c, b as pchar, 7); return 0; }
EOF
grep -q 'ausserhalb path' "$T/log" && bad "legacy meldet" || ok "legacy meldet nichts"

echo "cdc_pfad_literal: $F FAIL"
[ "$F" -eq 0 ]
