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

# --- die Konstantenauswerter rechnen gleich (eine Tabelle, LyxKonstBinop) ----
# Dieselbe Rechnung dreimal: `con` ohne Aufruf (cg_evalConExpr bzw. _constWert),
# `con` mit Aufruf (Parser) und zur Laufzeit.
{
  i=0; dekl=""; rumpf=""
  for paar in "-7 3" "100 65" "9223372036854775807 2"; do
    read -r a b <<<"$paar"
    for op in '+' '-' '*' '/' '%' '^' '&' '|' '<<' '>>' '**' '<<<' '>>>' '+|' '-|' '*|' '==' '!=' '<' '<=' '>' '>='; do
      typ=int64; case "$op" in '=='|'!='|'<'|'<='|'>'|'>=') typ=bool ;; esac
      dekl+="con D$i: $typ := ($a) $op $b;"$'\n'
      rumpf+="  a := $a; b := $b; if (a $op b) != D$i { PrintInt($i); PrintStr(\" \"); n := n + 1; }"$'\n'
      i=$((i+1))
    done
  done
  printf '%sfn main(): int64 {\n  var a: int64 := 0; var b: int64 := 0; var n: int64 := 0;\n%s  PrintInt(n); PrintStr(" von %d\\n");\n  return 0;\n}\n' "$dekl" "$rumpf" "$i"
} > "$TMP/p.lyx"
lauf gleich-ohne-aufruf "0 von 66" x86_64 arm64 riscv64

# --- Konstantenfeld: pub, fremde Unit, Datenbereich auf den IR-Zielen --------
cat > "$TMP/kfu.lyx" <<'LYX'
unit kfu;
fn q(x: int64): int64 { return x * x; }
pub con K_T: [3]int64 := [q(2), q(3), q(4)];
pub con K_D: [2]int64 := [0x1122334455667788, 0x1122334455667789];
con P: [2]int64 := [1, 2];
pub fn priv(i: int64): int64 { return P[i]; }
LYX
cat > "$TMP/kfm.lyx" <<'LYX'
import kfu;
var spaet: int64 := K_T[2];
fn main(): int64 {
  var i: int64 := 1;
  PrintInt(K_T[0]); PrintStr(" "); PrintInt(K_T[i]); PrintStr(" "); PrintInt(len(K_T)); PrintStr(" ");
  PrintInt(spaet); PrintStr(" "); PrintInt(priv(1)); PrintStr(" "); PrintInt(K_D[1] - K_D[0]); PrintStr("\n");
  return 0;
}
LYX
# Die `pub var` fremder Units in einer eigenen Quelle -- ohne `pub con`, damit
# der Vorstand hier am Versatz scheitert und nicht an der Ablehnung.
cat > "$TMP/kfv.lyx" <<'LYX'
unit kfv;
pub var U_T: [3]int64 := [10, 20, 30];
pub var U_N := [7, 8];
pub fn lies(i: int64): int64 { return U_T[i]; }
LYX
cat > "$TMP/kfw.lyx" <<'LYX'
import kfv;
fn main(): int64 {
  var i: int64 := 1;
  PrintInt(U_T[0]); PrintStr(" "); PrintInt(U_T[i]); PrintStr(" ");
  U_T[1] := 99; U_T[2] += 1; PrintInt(lies(1)); PrintStr(" "); PrintInt(lies(2)); PrintStr(" ");
  PrintInt(U_N[1]);PrintStr("\n");
  return 0;
}
LYX
FREMD="4 9 3 16 2 1"
VERSATZ="10 20 99 31 8"
# Wirt fuer wasm32: die Importe des Backends, mehr nicht.
cat > "$TMP/wirt.mjs" <<'JS'
import fs from 'fs';
let mem;
const env = { write: (fd, p, n) => process.stdout.write(new TextDecoder().decode(new Uint8Array(mem.buffer, p, n))),
              random: (p, n) => n, exit: (c) => process.exit(c) };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), { env });
mem = inst.exports.memory;
inst.exports.main();
JS
NODE="$(command -v node || command -v nodejs)"
for z in x86_64 arm64 riscv64 wasm32 lyxos; do
  t=""; [ "$z" = x86_64 ] || t="--target=$z"
  [ "$z" = lyxos ] || {
    rm -f "$TMP/w"
    ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $t kfw.lyx -o w >log 2>&1 )
    got=""
    case "$z" in
      x86_64)  got="$(timeout 20 "$TMP/w" 2>&1)" ;;
      arm64)   command -v "${QEMU_ARM64:-qemu-fehlt}" >/dev/null && got="$(timeout 20 "$QEMU_ARM64" "$TMP/w" 2>&1)" ;;
      riscv64) command -v "${QEMU_RISCV64:-qemu-fehlt}" >/dev/null && got="$(timeout 20 "$QEMU_RISCV64" "$TMP/w" 2>&1)" ;;
      wasm32)  [ -n "$NODE" ] && got="$(timeout 20 "$NODE" "$TMP/wirt.mjs" "$TMP/w" 2>&1)" ;;
    esac
    if [ ! -f "$TMP/w" ]; then no "versatz/$z" "uebersetzt nicht: $(grep -i error "$TMP/log" | head -n2)"
    elif [ -z "$got" ]; then echo "SKIP versatz/$z: kein Ausfuehrer"
    elif [ "$got" = "$VERSATZ" ]; then ok "versatz/$z"
    else no "versatz/$z" "'$got' erwartet '$VERSATZ'"; fi
  }
  rm -f "$TMP/k"
  ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $t kfm.lyx -o k >log 2>&1 )
  if [ ! -f "$TMP/k" ]; then no "fremd/$z" "uebersetzt nicht: $(grep -i error "$TMP/log" | head -n2)"; continue; fi
  got=""
  case "$z" in
    x86_64)  got="$(timeout 20 "$TMP/k" 2>&1)" ;;
    arm64)   command -v "${QEMU_ARM64:-qemu-fehlt}" >/dev/null && got="$(timeout 20 "$QEMU_ARM64" "$TMP/k" 2>&1)" ;;
    riscv64) command -v "${QEMU_RISCV64:-qemu-fehlt}" >/dev/null && got="$(timeout 20 "$QEMU_RISCV64" "$TMP/k" 2>&1)" ;;
    wasm32)  [ -n "$NODE" ] && got="$(timeout 20 "$NODE" "$TMP/wirt.mjs" "$TMP/k" 2>&1)" ;;
  esac
  if [ "$z" = lyxos ]; then :   # laeuft nur im Kernel; der LBF-Lader unten misst den Rueckgabewert
  elif [ -z "$got" ]; then echo "SKIP fremd/$z: kein Ausfuehrer"
  elif [ "$got" = "$FREMD" ]; then ok "fremd/$z"
  else no "fremd/$z" "'$got' erwartet '$FREMD'"; fi
  # Erzeugnis: der Block {cap, len, Elemente} steht fertig in den Daten.
  r="$(python3 -I -c 'import sys
d=open(sys.argv[1],"rb").read(); q=lambda v:v.to_bytes(8,"little")
print(int(q(2)+q(2)+q(0x1122334455667788)+q(0x1122334455667789) in d))' "$TMP/k")"
  if [ "$r" = 1 ]; then ok "daten/$z"; else no "daten/$z" "Feld steht nicht als Block im Erzeugnis"; fi
done
printf 'con T: [3]int64 := [1, 2, 40];\nfn main(): int64 { var i: int64 := 2; return T[i] + len(T); }\n' > "$TMP/lx.lyx"
"$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/lx.lyx" -o "$TMP/lx.lbf" >"$TMP/log" 2>&1
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/lx.lbf"c); return 111; }\n' "$TMP" > "$TMP/lr.lyx"
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/lr.lyx" -o "$TMP/lr" >"$TMP/log" 2>&1 )
timeout 10 "$TMP/lr" >/dev/null 2>&1; rc=$?
if [ "$rc" = 43 ]; then ok lyxos-wert; else no lyxos-wert "rc=$rc erwartet 43"; fi

printf 'import kfv;\nfn main(): int64 { return len(U_T) * 10 + len(U_N); }\n' > "$TMP/kfl.lyx"
for z in x86_64 arm64 riscv64; do
  t=""; [ "$z" = x86_64 ] || t="--target=$z"
  q=""; [ "$z" = arm64 ] && q="${QEMU_ARM64:-qemu-fehlt}"; [ "$z" = riscv64 ] && q="${QEMU_RISCV64:-qemu-fehlt}"
  if [ -n "$q" ] && ! command -v "$q" >/dev/null; then echo "SKIP fremd-len/$z: $q fehlt"; continue; fi
  rm -f "$TMP/l"; ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $t kfl.lyx -o l >log 2>&1 )
  timeout 20 $q "$TMP/l" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 32 ]; then ok "fremd-len/$z"; else no "fremd-len/$z" "rc=$rc erwartet 32"; fi
done

# sema rechnet `@if` mit derselben Tabelle: ~ und +| ergaben dort still 0.
cat > "$TMP/p.lyx" <<'LYX'
@if ((~0) == -1) { fn a(): int64 { return 1; } } @else { fn a(): int64 { return 2; } }
@if ((1 +| 2) == 3) { fn b(): int64 { return 1; } } @else { fn b(): int64 { return 2; } }
fn main(): int64 { PrintInt(a() * 10 + b()); PrintStr("\n"); return 0; }
LYX
# Nur x86-64: die IR-Ziele finden Funktionen aus einem @if-Block nicht (auch vorher).
lauf atif-rechnet "11" x86_64

# Eine .lyu ohne Quelltext beschreibt die Feld-`var` nicht: melden, nicht raten.
mkdir -p "$TMP/lyu"; cp "$TMP/kfv.lyx" "$TMP/lyu/"
printf 'import kfv;\nfn main(): int64 { var i: int64 := 1; return U_T[i]; }\n' > "$TMP/lyu/m.lyx"
( cd "$TMP/lyu" && "$LYXC" --std-path="$ROOT" --target=arm64 --compile-unit kfv.lyx -o kfv.lyu >log 2>&1 && rm -f kfv.lyx && "$LYXC" --std-path="$ROOT" --target=arm64 m.lyx -o m >log 2>&1 )
rc=$?
if [ "$rc" != 0 ] && [ ! -f "$TMP/lyu/m" ] && grep -q "ihren Typ nicht beschreibt" "$TMP/lyu/log"; then ok lyu-ohne-typ; else no lyu-ohne-typ "rc=$rc $(grep -i error "$TMP/lyu/log" | head -n2)"; fi

# --- die std-Tabellen stehen in den Daten ------------------------------------
cat > "$TMP/st.lyx" <<'LYX'
import std.zlib;
import std.crypto.sha256;
import std.crypto.sha512;
import std.crypto.aescore;
fn main(): int64 {
  var out: int64 := alloc(64); var rk: int64 := alloc(240);
  SHA256("abc"c as int64, 3, out); Sha512("abc"c as int64, 3, out);
  AesCoreKeyExpand(out, 16, rk);
  PrintInt(CRC32("123456789"c, 9)); PrintStr("\n");
  return 0;
}
LYX
for z in x86_64 arm64 riscv64; do
  t=""; [ "$z" = x86_64 ] || t="--target=$z"
  rm -f "$TMP/st"
  "$LYXC" --std-path="$ROOT" $t "$TMP/st.lyx" -o "$TMP/st" >"$TMP/log" 2>&1
  r="$(python3 -I -c 'import sys
d=open(sys.argv[1],"rb").read(); q=lambda *v:b"".join(x.to_bytes(8,"little") for x in v)
print(int(q(0,0x77073096,0xee0e612c,0x990951ba) in d),            # CRC32
      int(q(0x71374491428a2f98,0xe9b5dba5b5c0fbcf) in d),         # SHA-256 K
      int(q(0x428a2f98d728ae22,0x7137449123ef65cd) in d),         # SHA-512 K
      int(q(0xc56f6bf27b777c63,0x76abd7fe2b670130) in d))' "$TMP/st")"   # AES-S-Box
  if [ "$r" = "1 1 1 1" ]; then ok "std-tabellen/$z"; else no "std-tabellen/$z" "'$r' erwartet '1 1 1 1'"; fi
done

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
