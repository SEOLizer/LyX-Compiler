#!/usr/bin/env bash
# tests/stubs_3353_3354_test.sh — #3353 / #3354: tote Stubs weg, echte Defekte hinter ihnen behoben.
#
# Gemessen wird die WIRKUNG, jeweils beide Seiten:
#   * HashMap (src/std/map.lyx): 100 Eintraege in map_new(32) kommen alle zurueck, ein
#     doppelter Schluessel bleibt EIN Eintrag, ein fehlender liefert nichts.
#     Wurzel war nicht nur "Put verwirft bei vollem Verzeichnis": `hash and mask` ist in
#     Lyx die LOGISCHE Verknuepfung (0 oder 1) -- die Tabelle nutzte genau zwei Slots,
#     also gingen schon Eintrag 3 und folgende verloren.
#   * IsFile (src/std/fs.lyx): Verzeichnis false, Datei true, fehlend false; IsLink war
#     ein `return false` und erkennt jetzt den Symlink, nicht die Datei.
#   * AppendFloat (src/std/string.lyx): fuehrende Nullen im Bruchteil, Vorzeichen einmal.
#   * Writer (ELF/PE) melden einen Oeffnungsfehler (rc 1 + Meldung statt stummem Verlust)
#     und legen die Datei mit Modus 0755 an (vorher 000).
# Dazu ein Wachter, dass die entfernten Attrappen nicht wiederkommen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
[ -n "${KEEPTMP:-}" ] && trap - EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# bau name -> uebersetzt $TMP/name.lyx
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1); }
# lauf name erwarteter_rc beschreibung
lauf() {
  if ! bau "$1"; then no "$3" "uebersetzt nicht: $(grep -i error "$TMP/$1.log" | head -2 | tr '\n' ' ')"; return; fi
  ( ulimit -c 0; ulimit -v 4000000; cd "$TMP" && timeout 60 "$TMP/$1" >"$TMP/$1.out" 2>"$TMP/$1.err" ); rc=$?
  if [ "$rc" = "$2" ]; then ok "$3"; else no "$3" "rc $rc erwartet $2 ($(head -c 200 "$TMP/$1.err"))"; fi
}

# --- 1. HashMap ----------------------------------------------------------
cat > "$TMP/map.lyx" <<'LYX'
import src.std.map;
import src.std.alloc;
fn key(i: int64): int64 {
  var k: int64 := alloc(8);
  poke8(k, 107); poke8(k + 1, 48 + i / 10); poke8(k + 2, 48 + i % 10); poke8(k + 3, 0);
  return k;
}
fn main(): int64 {
  var m: int64 := map_new(32);
  var bad: int64 := 0;
  var i: int64 := 0;
  while (i < 100) { map_set(m, key(i), 3, i + 1000); i += 1; }
  if (map_len(m) != 100) { bad += 1; }
  i := 0;
  while (i < 100) { if (map_get(m, key(i), 3) != i + 1000) { bad += 2; } i += 1; }
  map_set(m, key(99), 3, 7);
  if (map_len(m) != 100) { bad += 4; }
  if (map_get(m, key(99), 3) != 7) { bad += 8; }
  if (map_contains(m, "x"c as int64, 1)) { bad += 16; }
  if (map_get(m, key(5), 3) != 1005) { bad += 32; }
  return bad;
}
LYX
lauf map 0 "HashMap: 100 Eintraege in map_new(32) kommen alle zurueck (#3353)"

# --- 2. IsFile / IsLink --------------------------------------------------
mkdir "$TMP/d"; : > "$TMP/d/datei"; ln -s datei "$TMP/d/link"
cat > "$TMP/fs.lyx" <<LYX
import src.std.fs;
fn main(): int64 {
  var bad: int64 := 0;
  if (IsFile("$TMP/d"c)) { bad += 1; }
  if (!IsFile("$TMP/d/datei"c)) { bad += 2; }
  if (IsFile("$TMP/d/gibtsnicht"c)) { bad += 4; }
  if (!IsDirectory("$TMP/d"c)) { bad += 8; }
  if (!IsLink("$TMP/d/link"c)) { bad += 16; }
  if (IsLink("$TMP/d/datei"c)) { bad += 32; }
  if (IsLink("$TMP/d/gibtsnicht"c)) { bad += 64; }
  return bad;
}
LYX
lauf fs 0 "src/std/fs: IsFile(Verzeichnis) false, IsLink erkennt den Symlink (#3353)"

# --- 3. AppendFloat ------------------------------------------------------
cat > "$TMP/str.lyx" <<'LYX'
import src.std.string;
import src.std.alloc;
fn chk(v: f64, want: pchar): int64 {
  var sb: StringBuilder := StringBuilder.Create(64);
  sb.AppendFloat(v);
  var got: int64 := sb.ToString();
  var n: int64 := StrLen(want);
  var i: int64 := 0;
  var bad: int64 := 0;
  if (peek8(got + n) != 0) { bad := 1; }
  while (i < n) { if (peek8(got + i) != peek8(want as int64 + i)) { bad := 1; } i += 1; }
  return bad;
}
fn main(): int64 {
  var bad: int64 := 0;
  if (chk(1.05, "1.050"c) != 0) { bad += 1; }
  if (chk(0 - 1.5, "-1.500"c) != 0) { bad += 2; }
  if (chk(0.0, "0.000"c) != 0) { bad += 4; }
  if (chk(2.9996, "3.000"c) != 0) { bad += 8; }
  if (chk(0.007, "0.007"c) != 0) { bad += 16; }
  if (chk(0 - 0.25, "-0.250"c) != 0) { bad += 32; }
  if (chk(12.5, "12.500"c) != 0) { bad += 64; }
  return bad;
}
LYX
lauf str 0 "StringBuilder.AppendFloat: Nullen im Bruchteil, Vorzeichen einmal (#3353)"

# --- 4. Writer: Datei und Fehlermeldung ----------------------------------
wr() { # name import fn entry
  cat > "$TMP/w_$1.lyx" <<LYX
import $2;
import src.std.alloc;
fn main(): int64 {
  var code: int64 := alloc(16);
  poke8(code, 0xC3);
  $3("$TMP/out_$1.bin"c, ${#TMP}+9+${#1}, code, 1, $4);
  return 0;
}
LYX
  cat > "$TMP/wb_$1.lyx" <<LYX
import $2;
import src.std.alloc;
fn main(): int64 {
  var code: int64 := alloc(16);
  poke8(code, 0xC3);
  $3("$TMP/nixda/out.bin"c, ${#TMP}+14, code, 1, $4);
  return 0;
}
LYX
}
wr elf src.backend.elf.write_elf WriteElf64 0x401000
wr pe src.backend.pe.write_pe WritePE64 0x1000
for n in elf pe; do
  lauf "w_$n" 0 "$n-Writer schreibt die Datei"
  f="$TMP/out_$n.bin"
  if [ "$(stat -c %a "$f" 2>/dev/null)" = "755" ]; then ok "$n-Writer: Modus 0755 (war 000)"; else no "$n-Writer Modus" "$(stat -c %a "$f" 2>&1)"; fi
done
[ "$(od -An -tu2 -j18 -N2 "$TMP/out_elf.bin" | tr -d ' ')" = "62" ] && [ "$(head -c4 "$TMP/out_elf.bin" | od -An -tx1 | tr -d ' ')" = "7f454c46" ] \
  && ok "ELF-Writer: Magic und e_machine == 62" || no "ELF-Writer Erzeugnis" "Magic/e_machine falsch"
[ "$(head -c2 "$TMP/out_pe.bin")" = "MZ" ] && ok "PE-Writer: MZ-Kopf" || no "PE-Writer Erzeugnis" "kein MZ"
# #3422: nicht nur MZ -- die Struktur des PE-Kopfs, am Erzeugnis gelesen.
pef="$TMP/out_pe.bin"
u16() { od -An -tu2 -j"$2" -N2 "$1" | tr -d ' '; }
u32() { od -An -tu4 -j"$2" -N4 "$1" | tr -d ' '; }
lf=$(u32 "$pef" 60)
[ "$(dd if="$pef" bs=1 skip="$lf" count=4 2>/dev/null | od -An -tx1 | tr -d ' ')" = "50450000" ] \
  && ok "PE-Writer: PE-Signatur bei e_lfanew" || no "PE-Writer" "keine PE-Signatur bei e_lfanew=$lf"
[ "$(u16 "$pef" $((lf+4)))" = "34404" ] && ok "PE-Writer: Machine == 0x8664" || no "PE-Writer Machine" "$(u16 "$pef" $((lf+4)))"
nsec=$(u16 "$pef" $((lf+6))); sopt=$(u16 "$pef" $((lf+20)))
[ "$nsec" -ge 1 ] && ok "PE-Writer: $nsec Abschnitt(e)" || no "PE-Writer Abschnitte" "$nsec"
oh=$((lf+24))
[ "$(u16 "$pef" $oh)" = "523" ] && ok "PE-Writer: Optional-Header-Magic PE32+ (0x20B)" || no "PE-Writer Magic" "$(u16 "$pef" $oh)"
[ "$(u32 "$pef" $((oh+16)))" = "4096" ] && ok "PE-Writer: AddressOfEntryPoint == 0x1000" || no "PE-Writer Einstieg" "$(u32 "$pef" $((oh+16)))"
[ $(( $(u32 "$pef" $((oh+56))) % 4096 )) = 0 ] && ok "PE-Writer: SizeOfImage durch SectionAlignment teilbar" || no "PE-Writer SizeOfImage" "$(u32 "$pef" $((oh+56)))"
sh1=$((oh+sopt)); raw=$(u32 "$pef" $((sh1+20)))
[ "$(od -An -tx1 -j"$raw" -N1 "$pef" | tr -d ' ')" = "c3" ] && ok "PE-Writer: Code liegt am PointerToRawData des ersten Abschnitts" || no "PE-Writer Code" "kein 0xC3 bei $raw"
for n in elf pe; do
  lauf "wb_$n" 1 "$n-Writer: Oeffnungsfehler beendet mit rc 1 (#3354)"
  if grep -q "kann die Datei nicht oeffnen" "$TMP/wb_$n.err" && grep -q "nixda" "$TMP/wb_$n.err"; then ok "$n-Writer: Meldung nennt Grund und Pfad"; else no "$n-Writer Meldung" "$(cat "$TMP/wb_$n.err")"; fi
done

# --- 5. Die entfernten Attrappen kommen nicht wieder -----------------------
for d in src/backend/elf/dynamic_linker.lyx src/backend/macho/dynamic_linker.lyx src/backend/pe/dynamic_linker.lyx \
         src/backend/macho/write_macho.lyx src/codegen.lyx src/ir/ir_analyze.lyx src/std/json.lyx; do
  if [ -e "$ROOT/$d" ]; then no "tote Datei $d" "ist wieder da"; else ok "tote Datei $d bleibt weg"; fi
done
for n in dumpCallGraph runStaticAnalysis instrumentMCDC printMCDCReport emitASMFile shouldRebuild initIRHelper \
         wxb_emitStub isNullSafe _collectCaptures _analyzeCaptures _addCapturedVar; do
  if git -C "$ROOT" grep -qw -e "$n" -- 'src/*.lyx' 'src/**/*.lyx'; then no "Attrappe $n" "steht wieder im Quelltext"; else ok "Attrappe $n bleibt weg"; fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
