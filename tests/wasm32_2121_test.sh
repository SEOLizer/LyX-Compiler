#!/bin/bash
# #2121 — das wasm32-Ziel: dasselbe IR, dasselbe Ergebnis, im Browser.
#
# WAS HIER GEMESSEN WIRD, und warum gerade das:
#
#  1. Das Erzeugnis ist ein GUELTIGES wasm-Modul. Geprueft wird nicht die
#     Magic (die kann auch ein kaputtes Modul tragen), sondern
#     WebAssembly.validate() plus die Instanziierung — der Pruefer der
#     Laufzeit liest jede Signatur, jede Blocktiefe und jeden Typ nach.
#
#  2. Das Modul RECHNET RICHTIG, nicht nur "laeuft". Jeder Fall wird
#     zusaetzlich mit --target=x86_64 uebersetzt, nativ ausgefuehrt und die
#     AUSGABE VERGLICHEN (Differenztest). Ein Ergebnistest gegen fest
#     notierte Zahlen haette dieselbe Aussage nur fuer die Zahlen, die
#     jemand aufgeschrieben hat; der Differenztest trifft auch die Faelle,
#     an die niemand gedacht hat — und er ist genau die Frage aus #2121:
#     liefert die Lyx-Kryptografie im Browser dasselbe wie auf dem Server?
#
#  3. Die SHA-256-Summe wird zusaetzlich gegen den bekannten Testvektor
#     gehalten. Sonst waere ein auf BEIDEN Zielen gleich falscher Hash
#     gruen (dieselbe Falle wie ein Invariantentest, vgl. #1829).
#
#  4. Die Luecken sind LAUT. Ein Programm, das eine Datei oeffnet, muss beim
#     Uebersetzen scheitern und die Builtin-Nummer nennen — nicht ein Modul
#     erzeugen, das im Browser still nichts tut (#839, #867).
#
#  5. Das Modul braucht KEIN WASI (Punkt 5 des Wunschs): die Importliste
#     wird gelesen und darf ausser env.write/env.random/env.exit nichts
#     enthalten.
#
# Ohne Node ist der Test SKIP und nicht gruen: ein Modul, das niemand
# ausgefuehrt hat, belegt nichts (vgl. #1789 — `MOVI T0, 0` ueberstand jede
# Pruefung ausser der Ausfuehrung).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then
  echo "SKIP: kein node gefunden — ein wasm-Modul ohne Ausfuehrung belegt nichts."
  exit 0
fi
if ! "$NODE" -e 'process.exit(WebAssembly.validate(new Uint8Array([0,97,115,109,1,0,0,0])) ? 0 : 1)' 2>/dev/null; then
  echo "SKIP: node ohne WebAssembly-Unterstuetzung ($NODE)."
  exit 0
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS: $1"; P=$((P+1)); }
bad() { echo "FAIL: $1${2:+ — $2}"; F=$((F+1)); }

# ---------------------------------------------------------------------------
# Wirt: genau die drei Importe, die das Backend erzeugt. Mehr darf ein
# wasm32-Modul nicht brauchen.
# ---------------------------------------------------------------------------
cat > "$TMP/wirt.mjs" <<'EOF'
import fs from 'fs';
const [file, fn, ...rest] = process.argv.slice(2);
const bytes = fs.readFileSync(file);
if (!WebAssembly.validate(bytes)) { console.error("VALIDATE-FEHLER"); process.exit(3); }
const mod = new WebAssembly.Module(bytes);
let mem;
const dec = new TextDecoder();
class ExitError extends Error { constructor(c) { super("exit"); this.code = c; } }
const env = {
  write: (fd, ptr, len) => {
    const s = dec.decode(new Uint8Array(mem.buffer, ptr, len));
    if (fd === 2) process.stderr.write(s); else process.stdout.write(s);
  },
  random: (ptr, len) => {
    globalThis.crypto.getRandomValues(new Uint8Array(mem.buffer, ptr, len));
    return len;
  },
  exit: (code) => { throw new ExitError(code); },
};
const inst = new WebAssembly.Instance(mod, { env });
mem = inst.exports.memory;
try {
  const r = inst.exports[fn](...rest.map(BigInt));
  if (process.env.WASM_ZEIGE_ERGEBNIS === "1") console.log("ERGEBNIS " + r);
  // Ein wasm-Modul hat keinen Exit-Code: `main` GIBT seinen Wert zurueck, und
  // was daraus wird, entscheidet der Wirt. Damit der Differenztest gegen das
  // native Erzeugnis dieselbe Groesse vergleicht, bildet dieser Wirt den
  // Rueckgabewert von main auf den Prozessstatus ab -- so wie es ein
  // Kommandozeilen-Wirt tun wuerde.
  if (fn === "main") process.exit(Number(BigInt(r) & 0xFFn));
} catch (e) {
  if (e instanceof ExitError) process.exit(e.code & 0xFF);
  throw e;
}
EOF

# Liest die Importe eines Moduls als "modul.feld"-Zeilen.
cat > "$TMP/importe.mjs" <<'EOF'
import fs from 'fs';
const mod = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
for (const i of WebAssembly.Module.imports(mod)) console.log(i.module + "." + i.name);
EOF

# Liest die Exportnamen.
cat > "$TMP/exporte.mjs" <<'EOF'
import fs from 'fs';
const mod = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
for (const e of WebAssembly.Module.exports(mod)) console.log(e.kind + " " + e.name);
EOF

# ---------------------------------------------------------------------------
# gleich <name> <quelldatei>
#   uebersetzt nach wasm32 UND x86_64, fuehrt beides aus, vergleicht die
#   Ausgabe. Leere Ausgabe auf beiden Seiten ist KEIN Beleg und faellt durch.
# ---------------------------------------------------------------------------
gleich() {
  local name="$1"; local src="$2"
  if ! timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$src" -o "$TMP/m.wasm" >"$TMP/cw.log" 2>&1; then
    bad "$name (uebersetzen wasm32)" "$(grep -iE 'error|fehler' "$TMP/cw.log" | head -1)"
    return
  fi
  if ! timeout 200 "$LYXC" --std-path="$ROOT" "$src" -o "$TMP/m.x86" >"$TMP/cx.log" 2>&1; then
    bad "$name (uebersetzen x86_64)" "$(grep -iE 'error' "$TMP/cx.log" | head -1)"
    return
  fi
  timeout 120 "$TMP/m.x86"  > "$TMP/a.txt" 2>/dev/null
  local rcx=$?
  timeout 120 "$NODE" "$TMP/wirt.mjs" "$TMP/m.wasm" main > "$TMP/b.txt" 2>"$TMP/b.err"
  local rcw=$?
  if [ ! -s "$TMP/a.txt" ]; then
    bad "$name" "das x86-Erzeugnis hat nichts ausgegeben — der Vergleich wuerde nichts belegen"
    return
  fi
  if ! cmp -s "$TMP/a.txt" "$TMP/b.txt"; then
    bad "$name" "Ausgaben weichen ab: $(diff "$TMP/a.txt" "$TMP/b.txt" | head -3 | tr '\n' ' ')"
    return
  fi
  if [ "$rcx" != "$rcw" ]; then
    bad "$name" "Rueckgabecode x86=$rcx wasm=$rcw"
    return
  fi
  ok "$name (Ausgabe und rc gleich, rc=$rcx)"
}

# ===========================================================================
# 1. Rechnen, Steuerfluss, Aufrufe
# ===========================================================================
cat > "$TMP/f1.lyx" <<'EOF'
import std.io;

fn summe(n: int64): int64 {
  var s: int64 := 0;
  var i: int64 := 1;
  while i <= n { s := s + i; i := i + 1; }
  return s;
}

fn fak(n: int64): int64 {
  if n <= 1 { return 1; }
  return n * fak(n - 1);
}

fn klasse(n: int64): int64 {
  switch (n) {
    case 0: { return 100; }
    case 1: { return 101; }
    default: { return 999; }
  }
  return -1;
}

fn main(): int64 {
  PrintInt(summe(100));   PrintStrLn(""c);
  PrintInt(fak(20));      PrintStrLn(""c);
  PrintInt(klasse(0));    PrintStrLn(""c);
  PrintInt(klasse(5));    PrintStrLn(""c);
  PrintInt(0 - 7);        PrintStrLn(""c);
  PrintInt(-9223372036854775807 - 1);  PrintStrLn(""c);
  PrintInt(7 / 2);        PrintStrLn(""c);
  PrintInt(0 - 7 / 2);    PrintStrLn(""c);
  PrintInt(0 - 7 % 2);    PrintStrLn(""c);
  return 3;
}
EOF
gleich "#2121 Rechnen, Rekursion, switch, Vorzeichen" "$TMP/f1.lyx"

# ===========================================================================
# 2. Bitbefehle und 128-Bit-Produkt — das Handwerkszeug der Kryptografie.
#    bswap64, mulhi und umulhi gibt es in wasm NICHT als Befehl; sie sind
#    hier von Hand gerechnet und muessen deshalb Zeichen fuer Zeichen
#    dasselbe liefern wie BSWAP/IMUL auf x86.
# ===========================================================================
cat > "$TMP/f2.lyx" <<'EOF'
import std.io;

fn main(): int64 {
  PrintInt(rotl(1, 63));                       PrintStrLn(""c);
  PrintInt(rotl(0x0123456789ABCDEF, 17));      PrintStrLn(""c);
  PrintInt(rotr(0x0123456789ABCDEF, 17));      PrintStrLn(""c);
  PrintInt(rotl32(0x89ABCDEF, 7));             PrintStrLn(""c);
  PrintInt(rotr32(0x89ABCDEF, 7));             PrintStrLn(""c);
  PrintInt(bswap64(0x1122334455667788));       PrintStrLn(""c);
  PrintInt(popcount(0x0F0F0F0F0F0F0F0F));      PrintStrLn(""c);
  PrintInt(clz(1));                            PrintStrLn(""c);
  PrintInt(clz(0));                            PrintStrLn(""c);
  PrintInt(ctz(0));                            PrintStrLn(""c);
  PrintInt(ctz(0x8000000000000000));           PrintStrLn(""c);
  PrintInt(umulhi(0xFFFFFFFFFFFFFFFF, 2));     PrintStrLn(""c);
  PrintInt(umulhi(0x0123456789ABCDEF, 0xFEDCBA9876543210)); PrintStrLn(""c);
  PrintInt(mulhi(0 - 5, 3));                   PrintStrLn(""c);
  PrintInt(mulhi(0 - 5, 0 - 3));               PrintStrLn(""c);
  PrintInt(mulhi(0x4000000000000000, 4));      PrintStrLn(""c);
  return 0;
}
EOF
gleich "#2121 Bitbefehle, Rotationen, 128-Bit-Produkt" "$TMP/f2.lyx"

# ===========================================================================
# 3. Speicher: Haufen, peek/poke in allen Breiten, memcpy/memset.
#    peek32 erweitert VORZEICHENBEHAFTET, peek8/16 nicht — genau diese
#    Unterscheidung war auf anderen Zielen schon einmal falsch.
# ===========================================================================
cat > "$TMP/f3.lyx" <<'EOF'
import std.io;

fn main(): int64 {
  var p: int64 := alloc(256);
  poke64(p, 0x8899AABBCCDDEEFF);
  PrintInt(peek64(p));   PrintStrLn(""c);
  PrintInt(peek8(p));    PrintStrLn(""c);
  PrintInt(peek16(p));   PrintStrLn(""c);
  PrintInt(peek32(p));   PrintStrLn(""c);
  poke8(p + 16, 200);
  poke16(p + 18, 60000);
  poke32(p + 20, 0xFFFFFFFF);
  PrintInt(peek8(p + 16));  PrintStrLn(""c);
  PrintInt(peek16(p + 18)); PrintStrLn(""c);
  PrintInt(peek32(p + 20)); PrintStrLn(""c);
  var q: int64 := alloc(256);
  MemSet(q, 65, 32);
  MemCopy(q + 32, q, 32);
  var i: int64 := 0;
  var s: int64 := 0;
  while i < 64 { s := s + peek8(q + i); i := i + 1; }
  PrintInt(s); PrintStrLn(""c);
  // frischer Speicher ist genullt — darauf stuetzt sich Lyx-Code, der auf
  // mmap gebaut ist
  var r: int64 := alloc(64);
  var z: int64 := 0;
  var zs: int64 := 0;
  while z < 64 { zs := zs + peek8(r + z); z := z + 1; }
  PrintInt(zs); PrintStrLn(""c);
  return 0;
}
EOF
gleich "#2121 Haufen, peek/poke aller Breiten, memcpy/memset" "$TMP/f3.lyx"

# ===========================================================================
# 4. Gleitkomma. Die Slots halten das Bitmuster; gerechnet wird mit f64.*.
# ===========================================================================
cat > "$TMP/f4.lyx" <<'EOF'
import std.io;

fn main(): int64 {
  var a: f64 := 2.5;
  var b: f64 := 4.0;
  PrintInt((a * b) as int64);        PrintStrLn(""c);
  PrintInt((a + b) as int64);        PrintStrLn(""c);
  PrintInt((b / a) as int64);        PrintStrLn(""c);
  PrintInt((0.0 - a) as int64);      PrintStrLn(""c);
  var c: f64 := 2.0;
  PrintInt((c * c * c) as int64);    PrintStrLn(""c);
  if a < b { PrintStrLn("kleiner"c); } else { PrintStrLn("nicht kleiner"c); }
  var n: int64 := 7;
  var f: f64 := n as f64;
  PrintInt((f / 2.0) as int64);      PrintStrLn(""c);
  return 0;
}
EOF
gleich "#2121 Gleitkomma: Rechnen, Vergleich, Wandlung" "$TMP/f4.lyx"

# ===========================================================================
# 5. Zeichenketten und Klassen. @x (Adresse eines Locals) ist auf wasm nur
#    moeglich, weil die Slots im linearen Speicher liegen.
# ===========================================================================
cat > "$TMP/f5.lyx" <<'EOF'
import std.io;

type Punkt = class {
  x: int64;
  y: int64;
  fn summe(): int64 { return self.x + self.y; }
}

fn verdoppeln(a: int64) {
  poke64(a, peek64(a) * 2);
}

fn main(): int64 {
  var p: Punkt := new Punkt();
  p.x := 30; p.y := 12;
  PrintInt(p.summe()); PrintStrLn(""c);
  var s: pchar := StrConcat("Hallo "c, "wasm"c);
  PrintStrLn(s);
  PrintInt(StrLen(s)); PrintStrLn(""c);
  PrintStrLn(StrSub(s, 6, 4));
  PrintInt(StrCharAt(s, 0)); PrintStrLn(""c);
  var lokal: int64 := 21;
  verdoppeln(@lokal);
  PrintInt(lokal); PrintStrLn(""c);
  var txt: pchar := IntToStr(123456);
  PrintStrLn(txt);
  return 0;
}
EOF
gleich "#2121 Klassen, Zeichenketten, Adresse eines Locals" "$TMP/f5.lyx"

# ===========================================================================
# 6. Die Kryptografie aus #2121: derselbe Lyx-Code, derselbe Hash.
#    Zusaetzlich gegen den bekannten Testvektor, damit ein auf beiden Zielen
#    gleich falscher Hash nicht gruen wird.
# ===========================================================================
cat > "$TMP/f6.lyx" <<'EOF'
import std.io;
import std.crypto.sha256;
import std.crypto.sha512;
import std.crypto.hmac;

fn main(): int64 {
  var hex: int64 := alloc(160);
  SHA256Hex("abc"c as int64, 3, hex);
  PrintStrLn(hex as pchar);
  var lang: int64 := alloc(1024);
  var i: int64 := 0;
  while i < 1000 { poke8(lang + i, 97 + (i % 26)); i := i + 1; }
  SHA256Hex(lang, 1000, hex);
  PrintStrLn(hex as pchar);
  var roh: int64 := alloc(64);
  Sha512(lang, 1000, roh);
  var s: int64 := 0;
  var k: int64 := 0;
  while k < 64 { s := s + peek8(roh + k); k := k + 1; }
  PrintInt(s); PrintStrLn(""c);
  var mac: int64 := alloc(32);
  HMAC_SHA256("schluessel"c as int64, 10, "nachricht"c as int64, 9, mac);
  var ms: int64 := 0;
  k := 0;
  while k < 32 { ms := ms + peek8(mac + k); k := k + 1; }
  PrintInt(ms); PrintStrLn(""c);
  return 0;
}
EOF
gleich "#2121 SHA-256, SHA-512, HMAC: gleiches Ergebnis auf beiden Zielen" "$TMP/f6.lyx"

# Derselbe Fall gegen den Testvektor aus FIPS 180-4.
if timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/f6.lyx" -o "$TMP/m6.wasm" >/dev/null 2>&1; then
  ERSTE=$(timeout 120 "$NODE" "$TMP/wirt.mjs" "$TMP/m6.wasm" main 2>/dev/null | head -1)
  if [ "$ERSTE" = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" ]; then
    ok "#2121 SHA-256(\"abc\") im wasm-Modul trifft den FIPS-180-4-Vektor"
  else
    bad "#2121 SHA-256(\"abc\") im wasm-Modul" "bekam '$ERSTE'"
  fi
else
  bad "#2121 SHA-256-Vektor" "uebersetzen scheiterte"
fi

# ===========================================================================
# 7. Zufall vom Wirt (Punkt 3 des Wunschs): std.crypto.rand laeuft ohne
#    getrandom-Syscall, weil sys_getrandom auf env.random abgebildet ist.
#    Geprueft wird die WIRKUNG — der Puffer ist danach nicht mehr null —
#    und nicht, dass der Aufruf etwas zurueckgab.
# ===========================================================================
cat > "$TMP/f7.lyx" <<'EOF'
import std.io;
import std.crypto.rand;

fn main(): int64 {
  var puffer: int64 := alloc(64);
  var geholt: int64 := RandBytesExact(puffer, 64);
  if geholt != 64 { PrintStrLn("FEHLER: Zufall nicht vollstaendig"c); return 1; }
  var verschieden: int64 := 0;
  var i: int64 := 0;
  while i < 64 {
    if peek8(puffer + i) != 0 { verschieden := verschieden + 1; }
    i := i + 1;
  }
  // 64 Nullbytes sind moeglich, aber mit 2^-512; weniger als acht Nullbytes
  // ist die Erwartung und ein sicherer Test gegen "gar nichts geschrieben".
  if verschieden < 32 { PrintStrLn("FEHLER: Puffer sieht nicht zufaellig aus"c); return 1; }
  PrintStrLn("Zufall vom Wirt angekommen"c);
  return 0;
}
EOF
if timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/f7.lyx" -o "$TMP/m7.wasm" >"$TMP/c7.log" 2>&1; then
  AUS=$(timeout 120 "$NODE" "$TMP/wirt.mjs" "$TMP/m7.wasm" main 2>&1)
  if [ "$AUS" = "Zufall vom Wirt angekommen" ]; then
    ok "#2121 std.crypto.rand ueber env.random (crypto.getRandomValues)"
  else
    bad "#2121 std.crypto.rand ueber env.random" "Ausgabe: $AUS"
  fi
else
  bad "#2121 std.crypto.rand uebersetzen" "$(grep -iE 'error|fehler' "$TMP/c7.log" | head -1)"
fi

# ===========================================================================
# 8. Kein WASI. Das Modul darf nur die drei env-Importe brauchen.
# ===========================================================================
IMP=$("$NODE" "$TMP/importe.mjs" "$TMP/m6.wasm" 2>/dev/null | sort | tr '\n' ' ')
if [ "$IMP" = "env.exit env.random env.write " ]; then
  ok "#2121 genau drei Importe, kein WASI ($IMP)"
else
  bad "#2121 Importliste" "erwartet 'env.exit env.random env.write', bekam '$IMP'"
fi

# ===========================================================================
# 9. Exporte: der Speicher und jede Funktion unter ihrem Lyx-Namen
#    (Punkt 1 des Wunschs). Geprueft wird zusaetzlich der AUFRUF von aussen
#    mit int64-Argumenten — ein Name in der Tabelle ist noch keine Funktion.
# ===========================================================================
cat > "$TMP/f9.lyx" <<'EOF'
pub fn quadrat(n: int64): int64 { return n * n; }
pub fn gemisch(a: int64, b: int64, c: int64): int64 { return a * 100 + b * 10 + c; }
fn main(): int64 { return 0; }
EOF
if timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/f9.lyx" -o "$TMP/m9.wasm" >/dev/null 2>&1; then
  EXP=$("$NODE" "$TMP/exporte.mjs" "$TMP/m9.wasm" 2>/dev/null)
  if echo "$EXP" | grep -q "^memory memory$" \
     && echo "$EXP" | grep -q "^function quadrat$" \
     && echo "$EXP" | grep -q "^function gemisch$"; then
    ok "#2121 Exporte: memory, quadrat, gemisch"
  else
    bad "#2121 Exporte" "$(echo "$EXP" | tr '\n' ' ')"
  fi
  R1=$(WASM_ZEIGE_ERGEBNIS=1 "$NODE" "$TMP/wirt.mjs" "$TMP/m9.wasm" quadrat 123456789 2>/dev/null)
  if [ "$R1" = "ERGEBNIS 15241578750190521" ]; then
    ok "#2121 Export mit int64 aufrufbar: quadrat(123456789)"
  else
    bad "#2121 quadrat(123456789) vom Wirt" "bekam '$R1'"
  fi
  R2=$(WASM_ZEIGE_ERGEBNIS=1 "$NODE" "$TMP/wirt.mjs" "$TMP/m9.wasm" gemisch 1 2 3 2>/dev/null)
  if [ "$R2" = "ERGEBNIS 123" ]; then
    ok "#2121 Export mit drei Argumenten: gemisch(1,2,3)"
  else
    bad "#2121 gemisch(1,2,3) vom Wirt" "bekam '$R2'"
  fi
else
  bad "#2121 Exporte" "uebersetzen scheiterte"
fi

# ===========================================================================
# 10. Die Luecken sind LAUT. Beides muss beim Uebersetzen scheitern und die
#     Nummer bzw. den Opcode nennen; ein Modul darf dabei NICHT entstehen.
# ===========================================================================
laut_ab() {
  local name="$1"; local src="$2"; local muster="$3"
  printf '%s\n' "$src" > "$TMP/l.lyx"
  rm -f "$TMP/l.wasm"
  if timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/l.lyx" -o "$TMP/l.wasm" >"$TMP/l.log" 2>&1; then
    bad "$name" "uebersetzte klaglos — die Luecke waere im Browser still"
    return
  fi
  if [ -s "$TMP/l.wasm" ]; then
    bad "$name" "trotz Fehler ein Modul geschrieben"
    return
  fi
  if ! grep -q "$muster" "$TMP/l.log"; then
    bad "$name" "Meldung nennt '$muster' nicht: $(head -2 "$TMP/l.log" | tr '\n' ' ')"
    return
  fi
  ok "$name"
}

laut_ab "#2121 Dateizugriff wird laut abgewiesen" \
  'import std.io;
fn main(): int64 { var fd: int64 := sys_open("/tmp/x"c, 0, 0); return fd; }' \
  "Builtin"

laut_ab "#2121 Prozess-Syscall wird laut abgewiesen" \
  'fn main(): int64 { return sys_getpid(); }' \
  "Builtin"

# ===========================================================================
# 11. Zusicherungen wirken: ein Index ausserhalb bricht ab, statt zu lesen.
#     Gemessen an der WIRKUNG (Trap, rc != 0), nicht an einer Meldung.
# ===========================================================================
cat > "$TMP/f11.lyx" <<'EOF'
import std.io;

fn main(): int64 {
  var n: int64 := 0;
  PrintStrLn("vor der Division"c);
  var x: int64 := 10 / n;
  PrintInt(x);
  return 0;
}
EOF
if timeout 200 "$LYXC" --std-path="$ROOT" --target=wasm32 "$TMP/f11.lyx" -o "$TMP/m11.wasm" >/dev/null 2>&1; then
  AUS=$(timeout 120 "$NODE" "$TMP/wirt.mjs" "$TMP/m11.wasm" main 2>/dev/null)
  RC=$?
  if [ "$RC" != "0" ] && [ "$AUS" = "vor der Division" ]; then
    ok "#2121 Division durch Null bricht ab (rc=$RC), nach der Ausgabe davor"
  else
    bad "#2121 Division durch Null" "rc=$RC, Ausgabe '$AUS'"
  fi
else
  bad "#2121 Division durch Null" "uebersetzen scheiterte"
fi

echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" -eq 0 ] || exit 1
