#!/usr/bin/env bash
# tests/cdc_profil_3669_test.sh -- #3669: Profilschalter, Widerspruch, strenger Umgang mit Unbekanntem, Landlock-ABI 3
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

# Schalter
schlecht p_wert     "erwartet =legacy"                "$M" --capability-profile=scharf
schlecht p_zwei     "zwei verschiedene"               "$M" $S $A
gut      p_gleich   "$M" $S $S
schlecht p_compat   "nicht --capabilities=compat"     "$M" $S --capabilities=compat
schlecht p_compat2  "nicht --capabilities=compat"     "$M" --capabilities=compat $S
schlecht p_arm      "CDC006"                          "$M" $S --target=arm64
schlecht p_forbid_arm "CDC006"                        "@forbid([fs.write])\n$M" --target=arm64
for t in lyxos win64 riscv64 wasm32; do schlecht p_forbid_$t "CDC006" "@forbid([fs.write])\n$M" --target=$t; done
# #3685: auf lyxos nennt die Ablehnung je verbotenem Recht den Grund; andere Ziele nicht.
hat p_forbid_lyxos "lyxos fs.write: grob: CAPS-Bit 1/2"
schlecht p_strict_lyxos "lyxos fs.read: grob"      "@capabilities([fs.read])\n$M" $S --target=lyxos
for t in linux-arm64 arm_cm macos-x86_64 windows-x86_64 macos-arm64 windows-arm64 linux-riscv64 i386 arm32 esp32 android-arm64 android-x86_64 macosx64 riscv lyxos-kernel; do schlecht p_z_$t "CDC006" "@forbid([fs.write])\n$M" --target=$t; done
for f in pe macho; do schlecht p_f_$f "CDC006" "@forbid([fs.write])\n$M" --format=$f; done
# stablehlo nimmt nur Graph-Funktionen an und weist vorher ab; belegt ist: kein Erzeugnis.
schlecht p_z_stablehlo "stablehlo" "@forbid([fs.write])\n$M" --target=stablehlo
if grep -aq "lyxos fs" "$TMP/p_forbid_riscv64.o"; then nok "lyxos-Zeile auf riscv64"; else ok "lyxos-Zeile nur auf lyxos"; fi
# Widerspruch nach Gruppenexpansion, in jedem Profil
schlecht w_direkt   "CDC002: fs.write"                "@capabilities([fs.write])\n@forbid([fs.write])\n$M"
schlecht w_gruppe   "CDC002: network.raw"             "@capabilities([network.raw])\n@forbid([network])\n$M"
schlecht w_gruppe2  "CDC002: fs.write"                "@capabilities([fs.mutate])\n@forbid([fs.write])\n$M"
gut      w_frei     "@capabilities([fs.read])\n@forbid([network, fs.mutate])\n$M"
# Unbekanntes und nicht Durchsetzbares: strict Fehler, legacy wie bisher
gut      u_meta_legacy   '@capabilities([fs.meta(path: "/etc")])\n'"$M"
schlecht u_meta     "fs.meta(path:)"                  '@capabilities([fs.meta(path: "/etc")])\n'"$M" $S
gut      u_exec_legacy   '@capabilities([fs.read(path: "/etc"), fs.exec])\n'"$M"
schlecht u_exec     "nicht durchsetzbare Angabe"      '@capabilities([fs.read(path: "/etc"), fs.exec])\n'"$M" $S
gut      u_extern_legacy '@cap(netz) extern fn f(): int64 link "libc.so.6";\n'"$M"
schlecht u_extern   "unbekannte Capability an extern" '@cap(netz) extern fn f(): int64 link "libc.so.6";\n'"$M" $S
gut      u_grant_legacy  "import std.io grant [netz];\n$M"
schlecht u_grant    "unbekannte Capability"           "import std.io grant [netz];\n$M" $S
schlecht u_dyn      "keine pruefbare Menge"           "@capabilities(dynamic)\n$M" $S

# Ohne Schalter und mit legacy bytegleich
bau b0 "@capabilities([fs.read])\nimport std.fs;\n$R"; cp "$TMP/b0" "$TMP/b0.ohne"
bau b0 "@capabilities([fs.read])\nimport std.fs;\n$R" --capability-profile=legacy
if cmp -s "$TMP/b0" "$TMP/b0.ohne"; then ok "legacy bytegleich"; else nok "legacy bytegleich"; fi

# strict installiert die Sandbox auch ohne @capabilities und verlangt ABI 3
printf 'import std.io;\nfn main(): int64 { PrintStrLn("lief"c); return 0; }\n' > "$TMP/ll.src"
gut s_ohne_decl "$(cat "$TMP/ll.src")" $S
if command -v strace >/dev/null 2>&1; then
  (cd "$TMP" && strace -f -o st.txt -e trace=prctl,landlock_restrict_self ./s_ohne_decl >/dev/null 2>&1)
  if grep -q PR_SET_SECCOMP "$TMP/st.txt" && grep -q landlock_restrict_self "$TMP/st.txt"; then ok "seccomp und landlock ohne Deklaration"; else nok "Sandbox fehlt: $(cat "$TMP/st.txt")"; fi
  for inj in retval=2 error=ENOSYS error=EOPNOTSUPP; do
    (cd "$TMP" && strace -f -o st.txt -e trace=landlock_create_ruleset -e inject=landlock_create_ruleset:$inj:when=1 ./s_ohne_decl > out.txt 2> err.txt); rc=$?
    if [ "$rc" = 126 ] && grep -q 'Landlock-ABI 3' "$TMP/err.txt" && ! grep -q lief "$TMP/out.txt"; then ok "Abbruch bei $inj"; else nok "$inj: rc $rc"; fi
  done
else
  echo "HINWEIS: strace fehlt, Landlock-Faelle nicht geprueft"
fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
