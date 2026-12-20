#!/usr/bin/env bash
# tests/con_compilezeit_3174_test.sh -- #3174: Funktionsaufruf in `con` wird zur
# Uebersetzungszeit ausgewertet.
#
# Gemessen wird am WERT gegen die Laufzeit (jede Operation einzeln, x86, arm64,
# riscv64), am ERZEUGNIS (die Tabelle steht als Bytefolge darin) und an der
# Ablehnung dessen, was nicht zur Uebersetzungszeit laufen darf.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# name, erwartete Ausgabe, Ziele (Quelle in $TMP/p.lyx)
lauf() {
  local name="$1" soll="$2" z q got
  shift 2
  for z in "$@"; do
    q=""
    [ "$z" = arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}
    [ "$z" = riscv64 ] && q=${QEMU_RISCV64:-qemu-fehlt}
    if [ -n "$q" ] && ! command -v "$q" >/dev/null; then echo "SKIP $name/$z: $q fehlt"; continue; fi
    rm -f "$TMP/p"
    if [ "$z" = x86_64 ]; then "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/log" 2>&1
    else "$LYXC" --std-path="$ROOT" --target="$z" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/log" 2>&1; fi
    if [ ! -f "$TMP/p" ]; then no "$name/$z" "uebersetzt nicht: $(grep -i error "$TMP/log" | head -n2)"; continue; fi
    got="$(timeout 20 $q "$TMP/p" 2>&1)"
    if [ "$got" = "$soll" ]; then ok "$name/$z"; else no "$name/$z" "'$got' erwartet '$soll'"; fi
  done
}

# --- gleich: dieselbe Rechnung als con und zur Laufzeit ----------------------
{
  i=0
  dekl=""; rumpf=""
  for paar in "-7 3" "100 65" "9223372036854775807 2"; do
    read -r a b <<<"$paar"
    for op in '+' '-' '*' '/' '%' '^' '&' '|' '<<' '>>' '**' '<<<' '>>>' '+|' '-|' '*|'; do
      y="$b"
      printf 'fn g%d(a: int64, b: int64): int64 { return a %s b; }\n' $i "$op"
      dekl+="con C$i: int64 := g$i($a, $y);"$'\n'
      rumpf+="  a := $a; b := $y; if g$i(a, b) != C$i { PrintInt($i); PrintStr(\" \"); n := n + 1; }"$'\n'
      i=$((i+1))
    done
    for op in '==' '!=' '<' '<=' '>' '>=' '&&' '||'; do
      printf 'fn g%d(a: int64, b: int64): int64 { if a %s b { return 1; } return 0; }\n' $i "$op"
      dekl+="con C$i: int64 := g$i($a, $b);"$'\n'
      rumpf+="  a := $a; b := $b; if g$i(a, b) != C$i { PrintInt($i); PrintStr(\" \"); n := n + 1; }"$'\n'
      i=$((i+1))
    done
    for op in '-' '!' '~'; do
      printf 'fn g%d(a: int64, b: int64): int64 { return %sa; }\n' $i "$op"
      dekl+="con C$i: int64 := g$i($a, $b);"$'\n'
      rumpf+="  a := $a; b := $b; if g$i(a, b) != C$i { PrintInt($i); PrintStr(\" \"); n := n + 1; }"$'\n'
      i=$((i+1))
    done
  done
  printf '%sfn main(): int64 {\n  var a: int64 := 0; var b: int64 := 0; var n: int64 := 0;\n%s  PrintInt(n); PrintStr(" von %d\\n");\n  return 0;\n}\n' "$dekl" "$rumpf" "$i"
} > "$TMP/p.lyx"
lauf gleich "0 von $(grep -c '^con C' "$TMP/p.lyx")" x86_64 arm64 riscv64

echo "--- gueltig ---"
# --- gueltig: CRC32-Tabelle als con gegen dieselbe zur Laufzeit gebaut -------
cat > "$TMP/p.lyx" <<'LYX'
fn crcTab(): [256]int64 {
  var t: [256]int64;
  var i: int64 := 0;
  while i < 256 {
    var c: int64 := i;
    var k: int64 := 0;
    while k < 8 {
      if (c & 1) != 0 { c := 0xEDB88320 ^ (c >> 1); } else { c := c >> 1; }
      k := k + 1;
    }
    t[i] := c;
    i := i + 1;
  }
  return t;
}
fn q(x: int64): int64 { return x * x; }
con TAB: [256]int64 := crcTab();
con LIT: [4]int64 := [1, q(2), 3, 4];
con QUADRAT: int64 := q(3) + 1;
fn main(): int64 {
  con L: int64 := q(7);
  var alt: [256]int64 := crcTab();
  var i: int64 := 0; var n: int64 := 0;
  while i < 256 { if TAB[i] != alt[i] { n := n + 1; } i := i + 1; }
  i := 1;
  PrintInt(n); PrintStr(" "); PrintInt(TAB[i]); PrintStr(" "); PrintInt(TAB[255]); PrintStr(" ");
  PrintInt(LIT[i]); PrintStr(" "); PrintInt(QUADRAT); PrintStr(" "); PrintInt(L); PrintStr("\n");
  return 0;
}
LYX
lauf gueltig "0 1996959894 755167117 4 10 49" x86_64 arm64 riscv64

# CRC32 ueber die con-Tabelle gegen std.zlib (dort die Tabelle zur Laufzeit)
{
  echo 'import std.zlib;'
  sed -n '/^fn crcTab/,/^}/p' "$TMP/p.lyx"
  cat <<'LYX'
con TAB: [256]int64 := crcTab();
fn main(): int64 {
  var s: pchar := "123456789"c;
  var c: int64 := 0xFFFFFFFF; var i: int64 := 0;
  while i < 9 { var x: int64 := (c ^ peek8((s as int64) + i)) & 0xFF; c := TAB[x] ^ (c >> 8); i := i + 1; }
  c := (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  PrintInt(c); PrintStr(" "); PrintInt(CRC32(s, 9)); PrintStr("\n");
  return 0;
}
LYX
} > "$TMP/q.lyx"; cp "$TMP/q.lyx" "$TMP/p.lyx"
lauf crc-gegen-zlib "3421780262 3421780262" x86_64 arm64 riscv64

# lokales Literal-Feld ohne Aufruf bleibt, wie es war
printf 'fn main(): int64 { con T: [4]int64 := [1,2,3,4]; var i: int64 := 2; PrintInt(T[i]); PrintStr("\\n"); return 0; }\n' > "$TMP/p.lyx"
lauf lokal-literal "3" x86_64

# --- Erzeugnis: die Tabelle steht in den Daten, der Erzeuger nicht mehr ------
cat > "$TMP/erz.lyx" <<'LYX'
unit erz;
fn bauen(): [2]int64 { var t: [2]int64; var m: int64 := 0x1122334455667788; t[0] := m; t[1] := m + 1; return t; }
con T: [2]int64 := bauen();
pub fn lies(i: int64): int64 { return T[i]; }
LYX
printf 'import erz;\nfn main(): int64 { PrintInt(lies(1) - lies(0)); PrintStr("\\n"); return 0; }\n' > "$TMP/haupt.lyx"
( cd "$TMP" && "$LYXC" --std-path="$ROOT" --gc-functions haupt.lyx -o e1 >log 2>&1 && "$LYXC" --std-path="$ROOT" --gc-functions haupt.lyx -o e2 >log 2>&1 )
if [ "$(timeout 10 "$TMP/e1" 2>&1)" = 1 ]; then ok erzeugnis-wert; else no erzeugnis-wert "$(grep -i error "$TMP/log" | head -n2)"; fi
r="$(python3 -I - "$TMP/e1" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
a = (0x1122334455667788).to_bytes(8, 'little'); b = (0x1122334455667789).to_bytes(8, 'little')
print(int(a + b in d), d.count(a))
PY
)"
if [ "$r" = "1 1" ]; then ok erzeugnis-tabelle; else no erzeugnis-tabelle "'$r' erwartet '1 1' (Tabelle da, Konstante nur dort)"; fi
if cmp -s "$TMP/e1" "$TMP/e2"; then ok determinismus; else no determinismus "zwei Laeufe, zwei Erzeugnisse"; fi

# --- ungueltig / grenz: wird gemeldet, haengt nicht --------------------------
echo "--- ungueltig --- grenz ---"
meldet() { # name, meldungsteil, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"; rm -f "$TMP/n"
  msg="$(timeout 60 "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n" 2>&1)"; rc=$?
  if [ -f "$TMP/n" ] || [ "$rc" != 1 ]; then no "$1" "rc=$rc"; return; fi
  case "$msg" in *"$2"*) ok "$1" ;; *) no "$1" "Meldung ohne '$2'" ;; esac
}
M='fn main(): int64 { return 0; }'
meldet grenz-schleife  "Schrittgrenze"   "fn f(): int64 { while true { } return 1; } con A: int64 := f(); $M"
meldet grenz-rekursion "zu tief"         "fn f(n: int64): int64 { return f(n + 1); } con A: int64 := f(0); $M"
meldet grenz-zyklus    "zu tief"         "fn f(n: int64): int64 { return n; } con A: int64 := f(B); con B: int64 := f(A); $M"
meldet grenz-speicher  "Speichergrenze"  "fn f(): int64 { var t: [2000000]int64; return 1; } con A: int64 := f(); $M"
meldet grenz-index     "ausserhalb"      "fn f(): int64 { var t: [2]int64; t[2] := 1; return 1; } con A: int64 := f(); $M"
meldet ungueltig-alloc    "keine Builtins"  "fn f(): int64 { return alloc(8); } con A: int64 := f(); $M"
meldet ungueltig-syscall  "keine Builtins"  "fn f(): int64 { sys_write(1, 0, 0); return 1; } con A: int64 := f(); $M"
meldet ungueltig-builtin  "keine Builtins"  "con A: int64 := len(\"abc\"c); $M"
meldet ungueltig-asm      "Anweisung"       "fn f(): int64 { asm { \"nop\" } return 1; } con A: int64 := f(); $M"
meldet ungueltig-f64      "Rueckgabetyp"    "fn f(): f64 { return 1.5; } con A: int64 := f(); $M"
meldet ungueltig-global   "dieser Unit"     "var g: int64 := 1; fn f(): int64 { return g; } con A: int64 := f(); $M"
meldet ungueltig-ungesetzt "bevor sie"      "fn f(): int64 { var x: int64; return x; } con A: int64 := f(); $M"
meldet ungueltig-luecke   "nicht alle"      "fn f(): [2]int64 { var t: [2]int64; t[0] := 1; return t; } con A: [2]int64 := f(); $M"
meldet ungueltig-laenge   "Laenge"          "con A: [3]int64 := [1, 2]; $M"
meldet ungueltig-div0     "Division durch 0" "fn f(a: int64): int64 { return 1 / a; } con A: int64 := f(0); $M"
meldet ungueltig-ueberlauf "overflow"       "@overflow_check(true); fn f(a: int64): int64 { return a + 1; } con A: int64 := f(9223372036854775807); $M"
meldet ungueltig-verdeckt "mehrfach"        "con K: int64 := 1; fn f(x: int64): int64 { return x; } fn main(): int64 { con K: int64 := 5; con L: int64 := f(K); return L; }"
meldet ungueltig-generisch "generische"     "fn f<T>(x: int64): int64 { return x; } con A: int64 := f<int64>(1); $M"
meldet ungueltig-pub-feld "nicht \`pub\`"   "pub con A: [2]int64 := [1, 2]; $M"
meldet ungueltig-lokales-feld "oberster Ebene" "fn f(): [1]int64 { var t: [1]int64 := [1]; return t; } fn main(): int64 { con A: [1]int64 := f(); return 0; }"
for t in f64 pchar int8 int32 uint64 Unbekannt; do
  meldet "ungueltig-typ-$t" "Typ muss int64" "fn f(): int64 { return 3; } con A: $t := f(); $M"
done
meldet ungueltig-element  "assignment to con" "con T: [2]int64 := [1, 2]; fn main(): int64 { T[0] := 5; return 0; }"
meldet ungueltig-verbund  "assignment to con" "con T: [2]int64 := [1, 2]; fn main(): int64 { T[1] += 5; return 0; }"
meldet ungueltig-ganz     "assignment to"     "con T: [2]int64 := [1, 2]; fn main(): int64 { var u: [2]int64 := [1, 2]; T := u; return 0; }"
meldet ungueltig-offsetstelle "not allowed in const expression" "fn f(): int64 { return 0; } struct S { a: int64 at(f()); } $M"

echo "con_compilezeit_3174: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
