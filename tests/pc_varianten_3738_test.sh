#!/usr/bin/env bash
# tests/pc_varianten_3738_test.sh -- #3738: Varianten je Funktion (pc-spezifikation §4).
# Teil 1, @energy-Stufen. Belegt: verschiedener Code,
# gleiche Ergebnisse ueber Restlaengen, gepruefte Summe bleibt auf jeder Stufe
# skalar, ohne --target-cpu keine Befehle ueber SSE2.
# Die ISA-Liste nennt nur uebliche Befehle; vollstaendig prueft erst qemu64.
# Teil 2, @performance(variant): Schalter je Familie, Befehle je Familie,
# Schutzseiten vor und hinter den Feldern, Ueberlappung, NaN/-0.0, Protokoll,
# Ablehnungen und die Sperren, die die Vektorfassungen umgangen hatten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# summe(n) ueber die ersten n Elemente; Breite der int64-Vektorschleife ist 2
prog() { # stufe pruefung laengen
  printf '%s\n@energy(%s) fn summe(n: int64, erst: int64): int64 { var a: int64[64]; for i := 0 to 63 do { a[i] := i; } a[0] := erst; a[1] := 1; a[2] := 0 - 1; var s: int64 := 0; for i := 0 to n - 1 do { s := s + a[i]; } return s; }\n' "$2" "$1"
  printf 'fn main(): int64 {'; for n in $3; do printf ' PrintInt(summe(%s, %s)); PrintLn(""c);' "$n" "${4:-7}"; done; printf ' return 0; }\n'
}
baue() { "$LYXC" --std-path="$ROOT" p.lyx -o "$1" --emit-asm > log 2>&1; }
rumpf() { awk '/^summe:/{p=1;next} /^main:/{p=0} p' "$1.asm"; }

L="0 1 2 3 4 5 63 64"
for e in 1 3 5; do
  prog $e "" "$L" > p.lyx; baue e$e || no "Stufe $e" "$(grep -m2 error log)"
  ./e$e > e$e.out; rumpf e$e | sed -E 's/^ *[0-9a-f]+  ([0-9a-f]{2} )+ *//' | awk '{print $1}' > e$e.asm.txt   # nur Mnemonics
  rumpf e$e | grep -qE 'ymm|zmm|pmulld|pmulq|pcmpgtq|pcmpeqq|popcnt|pshufb' && no "ISA Stufe $e" "Befehl ueber SSE2" || ok
done
[ "$(wc -l < e1.out)" = 8 ] && ok || no Ausgabe "$(cat e1.out)"
cmp -s e1.out e3.out && cmp -s e1.out e5.out && ok || no "Differenz" "$(paste e1.out e3.out e5.out)"
cmp -s e1.asm.txt e5.asm.txt && no "zwei Varianten" "Stufe 1 und 5 erzeugen denselben Code" || ok

# gepruefte Summe [INT64_MAX, 1, -1]: jede Stufe bricht gleich ab, ohne Vektorbefehle
for e in 1 3 5; do
  prog $e "@overflow_check(true);" 3 9223372036854775807 > p.lyx; baue c$e || no "geprueft $e" "$(grep -m2 error log)"
  ./c$e > c.out 2>&1; rc=$?
  [ $rc = 1 ] && grep -q "integer overflow" c.out && ok || no "Ueberlauf Stufe $e" "rc=$rc $(cat c.out)"
  rumpf c$e | grep -q 'paddq' && no "geprueft vektorisiert $e" "paddq trotz @overflow_check" || ok
done
# Gegenprobe: ungeprueft ist die Summe vektorisiert (sonst sagt die Zeile oben nichts)
rumpf e5 | grep -q 'paddq' && ok || no "Gegenprobe" "Stufe 5 ohne Vektorbefehl"

# nie ein Befehl, den die Ziel-CPU nicht hat
if command -v qemu-x86_64 >/dev/null; then
  qemu-x86_64 -cpu qemu64 ./e5 > q.out 2>&1 && cmp -s q.out e1.out && ok || no "qemu64" "$(head -3 q.out)"
else echo "HINWEIS: qemu-x86_64 fehlt, CPU ohne AVX nicht gefahren"; fi

# ── Teil 2: @performance(variant) ────────────────────────────────────────
cat > g.lyx <<'EOF'
import std.alloc;
import std.mmap_ext;

@performance(variant: "V") fn map1(a: int64, b: int64, c: int64, n: int64) { var i: int64 := 0; while (i < n) { poke8(c + i, (peek8(a + i) + peek8(b + i)) & 255); i := i + 1; } }
@performance(variant: "V") fn map4(a: int64, b: int64, c: int64, n: int64) { var i: int64 := 0; while (i < n) { poke32(c + i * 4, (peek32(a + i * 4) + peek32(b + i * 4)) & 4294967295); i := i + 1; } }
@performance(variant: "V") fn red1(a: int64, n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := s + peek8(a + i); i := i + 1; } return s; }
@performance(variant: "V") fn red4(a: int64, n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := s + peek32(a + i * 4); i := i + 1; } return s; }
@performance(variant: "V") fn such(a: int64, b: int64, n: int64): int64 { var i: int64 := 0; var t: int64 := 0; while (i < n) { if (peek8(a + i) != peek8(b + i)) { t := t + i + 1; } i := i + 1; } return t; }
@performance(variant: "V") fn fmal(a: int64, b: int64, c: int64, n: int64) { var i: int64 := 0; while (i < n) { pokef64(c + i * 8, peekf64(a + i * 8) * peekf64(b + i * 8)); i := i + 1; } }
fn nachbar(a: int64, n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := s + peek8(a + i); i := i + 1; } return s; }

@performance(variant: "V") @fp_reassoc(true) fn fsum(a: int64, n: int64): int64 { var i: int64 := 0; var s: f64 := 0.0; while (i < n) { s := s + peekf64(a + i * 8); i := i + 1; } return s as int64; }
@performance(variant: "V") fn runter(a: int64, b: int64, c: int64, n: int64) { for i := n - 1; i >= 0; i := i - 1 do { pokef64(c + i * 8, peekf64(a + i * 8) + peekf64(b + i * 8)); } }

// eine Seite mit unabgebildeten Nachbarn
fn seite(): int64 {
  var p: int64 := mmap(0, 12288, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  munmap(p, 4096);
  munmap(p + 8192, 4096);
  return p + 4096;
}
fn fuell(p: int64, len: int64, x: int64) { var i: int64 := 0; while (i < len) { poke8(p + i, (i * 7 + x) & 255); i := i + 1; } }

fn lauf(A: int64, B: int64, C: int64, n: int64, ende: int64) {
  var a1: int64 := A; var b1: int64 := B; var c1: int64 := C;
  var a4: int64 := A; var b4: int64 := B; var c4: int64 := C;
  var a8: int64 := A; var b8: int64 := B; var c8: int64 := C;
  if (ende != 0) {
    a1 := A + 4096 - n; b1 := B + 4096 - n; c1 := C + 4096 - n;
    a4 := A + 4096 - n * 4; b4 := B + 4096 - n * 4; c4 := C + 4096 - n * 4;
    a8 := A + 4096 - n * 8; b8 := B + 4096 - n * 8; c8 := C + 4096 - n * 8;
  }
  fuell(a1, n, 1); fuell(b1, n, 1); map1(a1, b1, c1, n);
  PrintInt(red1(c1, n)); PrintStr(" "c); PrintInt(such(a1, b1, n)); PrintStr(" "c);
  if (n > 0) { poke8(b1 + n - 1, 0); PrintInt(such(a1, b1, n)); PrintStr(" "c); }
  fuell(a4, n * 4, 3); fuell(b4, n * 4, 5); map4(a4, b4, c4, n);
  PrintInt(red4(c4, n)); PrintStr(" "c);
  var i: int64 := 0;
  while (i < n) { pokef64(a8 + i * 8, i as f64); pokef64(b8 + i * 8, (i + 1) as f64); i := i + 1; }
  fmal(a8, b8, c8, n);
  i := 0; var x: int64 := 0;
  while (i < n) { x := x * 31 + peek64(c8 + i * 8); i := i + 1; }
  PrintInt(fsum(a8, n)); PrintStr(" "c);
  runter(a8, b8, c8, n);
  i := 0;
  while (i < n) { x := x * 31 + peek64(c8 + i * 8); i := i + 1; }
  PrintInt(x); PrintLn(""c);
}

fn main(argc: int64, argv: pchar): int64 {
  var A: int64 := seite(); var B: int64 := seite(); var C: int64 := seite();
  if (argc > 1) { PrintInt(red1(A + 1, 4096)); return 0; }   // Gegenprobe: ein Byte zu weit
  var n: int64 := 0;
  while (n <= 34) { lauf(A, B, C, n, 1); lauf(A, B, C, n, 0); n := n + 1; }
  // Ueberlappung: Ziel = Quelle + 1, Ziel = Quelle
  n := 0;
  while (n <= 34) {
    fuell(A, 64, 2); fuell(B, 64, 9); map1(A, B, A + 1, n); PrintInt(red1(A, 64)); PrintStr(" "c);
    fuell(A, 64, 2); map1(A, B, A, n); PrintInt(red1(A, 64)); PrintStr(" "c);
    fuell(A, 160, 2); fuell(B, 160, 9); map4(A, B, A + 4, n); PrintInt(red4(A, 40)); PrintStr(" "c);
    fuell(A, 320, 2); fuell(B, 320, 9); fmal(A, B, A + 8, n);
    var i: int64 := 0; var x: int64 := 0;
    while (i < 40) { x := x * 31 + peek64(A + i * 8); i := i + 1; }
    PrintInt(x); PrintLn(""c);
    n := n + 1;
  }
  PrintInt(nachbar(A, 40)); PrintLn(""c);
  return 0;
}
EOF
cat > n.lyx <<'EOF'
import std.alloc;
@performance(variant: "V") fn mul(a: int64, b: int64, c: int64, n: int64) { var i: int64 := 0; while (i < n) { pokef64(c + i * 8, peekf64(a + i * 8) * peekf64(b + i * 8)); i := i + 1; } }
@performance(variant: "V") @fp_reassoc(true) fn sum(a: int64, n: int64, s0: int64): int64 { var i: int64 := 0; var s: f64 := 0.0; pokef64(s0, -0.0); s := peekf64(s0); while (i < n) { s := s + peekf64(a + i * 8); i := i + 1; } pokef64(s0, s); return peek64(s0); }
fn main(): int64 {
  var a: int64 := alloc(256); var b: int64 := alloc(256); var c: int64 := alloc(256); var h: int64 := alloc(8);
  var i: int64 := 0;
  while (i < 9) { poke64(a + i*8, 0x7FF8000000000001 + i); poke64(b + i*8, 0x7FF8000000000100 + i); i := i + 1; }
  pokef64(a + 24, -0.0); pokef64(b + 24, 5.0); pokef64(b + 32, 0.0); pokef64(a + 32, -3.0);
  mul(a, b, c, 9); i := 0; while (i < 9) { PrintInt(peek64(c + i*8)); PrintStr(" "c); i := i + 1; } PrintLn(""c);
  i := 0; while (i < 9) { pokef64(a + i*8, -0.0); i := i + 1; }
  i := 0; while (i <= 9) { PrintInt(sum(a, i, h)); PrintStr(" "c); i := i + 1; } PrintLn(""c);
  poke64(a + 32, 0x7FF8000000000007);
  PrintInt(sum(a, 9, h)); PrintLn(""c);
  return 0;
}
EOF
# Befehle einer Funktion, nur Mnemonics
fnasm() { awk -v f="^$2:" '$0~f{p=1;next} /^[A-Za-z_][A-Za-z_0-9]*:/{p=0} p' "$1" | sed -E 's/^ *[0-9a-f]+  ([0-9a-f]{2} )+ *//' | awk '{print $1}'; }
# addps: der Listendecoder liest 66 0F 58 (addpd) als addps
SIMD='^(movdq|padd|psad|pcmp|mulpd|addpd|addps|movupd|punpck)'
FNS="map1 map4 red1 red4 such fmal fsum runter"
for v in scalar unroll2 unroll4 vector; do
  sed "s/\"V\"/\"$v\"/" g.lyx > g_$v.lyx
  "$LYXC" --std-path="$ROOT" g_$v.lyx -o g_$v --emit-asm --explain-performance > g_$v.log 2>&1 || no "bau $v" "$(grep -m3 error g_$v.log)"
  (ulimit -v 8000000; timeout 20 ./g_$v > g_$v.out 2>&1); rc=$?
  [ $rc = 0 ] && [ "$(wc -l < g_$v.out)" = 106 ] && ok || no "Schutzseite $v" "rc=$rc $(tail -2 g_$v.out)"
  cmp -s g_scalar.out g_$v.out && ok || no "Differenz $v" "$(diff g_scalar.out g_$v.out | head -3)"
  { ./g_$v x >/dev/null 2>&1; } 2>/dev/null; [ $? = 139 ] && ok || no "Gegenprobe Schutzseite $v" "ein Byte zu weit blieb ohne SIGSEGV"
  for f in $FNS; do
    fnasm g_$v.asm $f > $v.$f
    if [ $v = vector ]; then grep -qE "$SIMD" $v.$f && ok || no "vector $f" "keine gepackten Befehle"
    else grep -qE "$SIMD" $v.$f && no "$v $f" "gepackte Befehle trotz Schalter" || ok; fi
    grep -q "^performance: $f Zeile [0-9]*: variant $v \[Herkunft @performance(variant)\]" g_$v.log && ok || no "Protokoll $v $f" "fehlt"
  done
  fnasm g_$v.asm nachbar > $v.nachbar
  cmp -s scalar.nachbar $v.nachbar && ok || no "Nachbar $v" "Funktion ohne Schalter geaendert"
done
grep -q "fsum .*VF_APPLIED_SUM" g_vector.log && grep -q "runter .*SIMD angewendet" g_vector.log && ok || no "Summe/Streupfad" "$(grep -E 'fsum|runter' g_vector.log)"
# keine Einbettung: lauf ruft jede geschaltete Funktion an ihrer Adresse
for f in map1 red1 runter; do
  adr="$(awk -v f="^$f:" '$0~f{p=1;next} p{print $1; exit}' g_vector.asm)"
  awk '/^lauf:/{p=1;next} /^[A-Za-z_][A-Za-z_0-9]*:/{p=0} p' g_vector.asm | grep -q "call 0x$adr" && ok || no "Aufruf $f" "lauf ruft $f nicht (eingebettet?)"
done
if grep -q avx2 /proc/cpuinfo; then
  "$LYXC" --std-path="$ROOT" g_vector.lyx -o g_avx2 --target-cpu=avx2 --emit-asm > a2.log 2>&1 || no "bau avx2" "$(grep -m3 error a2.log)"
  ./g_avx2 > avx2.out 2>&1 && cmp -s avx2.out g_scalar.out && ok || no "AVX2" "$(diff g_scalar.out avx2.out | head -3)"
  { ./g_avx2 x >/dev/null 2>&1; } 2>/dev/null; [ $? = 139 ] && ok || no "Gegenprobe AVX2" "kein SIGSEGV"
  grep -q ymm g_avx2.asm && ok || no "AVX2" "kein ymm"
else echo "HINWEIS: CPU ohne AVX2"; fi
# Entrollen 2/4: so viele Kopien der Elementlesung
z() { grep -cE '^(movzx|movsxd)$' $1; }
[ "$(z scalar.red4) $(z unroll2.red4) $(z unroll4.red4)" = "1 2 4" ] && ok || no "Kopien red4" "$(z scalar.red4)/$(z unroll2.red4)/$(z unroll4.red4)"
if command -v qemu-x86_64 >/dev/null; then
  qemu-x86_64 -cpu qemu64 ./g_vector > q.out 2>&1 && cmp -s q.out g_scalar.out && ok || no "qemu64 vector" "$(head -3 q.out)"
fi

# NaN/-0.0: bitgleich ueber alle Familien
for v in scalar unroll2 unroll4 vector; do
  sed "s/\"V\"/\"$v\"/" n.lyx > n_$v.lyx
  "$LYXC" --std-path="$ROOT" n_$v.lyx -o n_$v > n.log 2>&1 || no "bau NaN $v" "$(grep -m3 error n.log)"
  ./n_$v > n_$v.out 2>&1; [ $? = 0 ] && cmp -s n_scalar.out n_$v.out && ok || no "NaN/-0.0 $v" "$(diff n_scalar.out n_$v.out | head -3)"
done
grep -q -- "-9223372036854775808" n_scalar.out && ok || no "-0.0" "kein negatives Null-Bitmuster im Lauf"

# Protokoll im Bericht, gegen das Erzeugnis geprueft
"$LYXC" --std-path="$ROOT" g_vector.lyx -o gv --perf-report=rep.json > rp.log 2>&1
V="$(sed -n 's/.*"compiler": {"name": "lyxc", "version": "\([^"]*\)".*/\1/p' rep.json)"
python3 -I "$ROOT/tools/evidence_check.py" rep.json gv --freigabe "$V" > ec.log 2>&1 && ok || no "evidence_check" "$(head -3 ec.log)"
grep -q "VR_APPLIED_SUM" rep.json && ok || no "Bericht" "Regelprotokoll fehlt"

# Gleitkomma-Summe ohne @fp_reassoc: kein Umklammern
sed 's/"V"/"vector"/; s/@fp_reassoc(true) //' n.lyx | sed 's/"V"/"vector"/g' > nr.lyx
"$LYXC" --std-path="$ROOT" nr.lyx -o nr --explain-performance > nr.log 2>&1 && no "ohne fp_reassoc" "uebersetzt" || { grep -q FP_REDUCTION_NOT_PERMITTED nr.log && grep -q LYX-PERF-005 nr.log && ok || no "ohne fp_reassoc" "$(head -4 nr.log)"; }
# Abnahme woertlich: int64-Feld [INT64_MAX, 1, -1]
for v in vector scalar unroll2 unroll4; do
  printf '@performance(variant: "%s") fn f(n: int64): int64 { @overflow_check(true); var a: int64[3]; a[0] := 9223372036854775807; a[1] := 1; a[2] := 0 - 1; var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + a[i]; i := i + 1; } return s; }\nfn main(): int64 { PrintInt(f(3)); return 0; }\n' $v > w.lyx
  "$LYXC" --std-path="$ROOT" w.lyx -o w --explain-performance > w.log 2>&1; rc=$?
  if [ $v = vector ]; then [ $rc != 0 ] && grep -q VF_OVERFLOW_CHECK w.log && grep -q LYX-PERF-005 w.log && ok || no "int64-Feld vector" "$(head -4 w.log)"
  else ./w > w.out 2>&1; [ $? = 1 ] && grep -q "integer overflow" w.out && ok || no "int64-Feld $v" "$(cat w.out w.log | head -3)"; fi
done
# Bereichspruefung bleibt in jeder Familie
for v in scalar unroll4 vector; do
  printf '@performance(variant: "%s") fn f(n: int64): int64 { @bounds_check(true); var a: int64[8]; var c: int64[8]; for i := 0 to 7 do { a[i] := i; } var i: int64 := 0; while (i < n) { c[i] := a[i] + a[i]; i := i + 1; } return c[3]; }\nfn main(): int64 { PrintInt(f(8)); PrintLn(""c); PrintInt(f(40)); return 0; }\n' $v > bc.lyx
  "$LYXC" --std-path="$ROOT" bc.lyx -o bc > bc.log 2>&1; rc=$?
  if [ $v = vector ]; then [ $rc != 0 ] && grep -q LYX-PERF-005 bc.log && ok || no "bounds vector" "$(head -4 bc.log)"
  else ./bc > bc.out 2>&1; [ $? = 1 ] && grep -q "index out of bounds" bc.out && ok || no "bounds $v" "$(cat bc.out)"; fi
done

# gepruefte Summe mit Startwert: SIMD-Plan verworfen, Fehlerreihenfolge gleich
B='var i: int64 := 0; var s: int64 := start; while (i < n) { PrintInt(i); s := s + peek32(p + i * 4); i := i + 1; } return s; }'
B2='var i: int64 := 0; var s: int64 := start; while (i < n) { s := s + peek32(p + i * 4); i := i + 1; } return s; }'
mk() { printf 'import std.alloc;\n%s\nfn main(): int64 { var p: int64 := alloc(64); poke32(p, 1); poke32(p + 4, 0 - 1); PrintInt(f(p, 2, 9223372036854775807)); PrintLn(""c); return 0; }\n' "$1" > t.lyx; "$LYXC" --std-path="$ROOT" t.lyx -o t --explain-performance > t.log 2>&1; }
F='fn f(p: int64, n: int64, start: int64): int64'
mk "@performance(variant: \"vector\") $F { @overflow_check(true); $B2" && no "gepruefte Summe vector" "uebersetzt" || ok
grep -q "VR_OVERFLOW_CHECK" t.log && grep -q "LYX-PERF-005" t.log && ok || no "Ablehnungsgrund" "$(head -3 t.log)"
for v in scalar unroll2 unroll4; do
  mk "@performance(variant: \"$v\") $F { @overflow_check(true); $B" || no "bau geprueft $v" "$(grep -m3 error t.log)"
  ./t > t_$v.out 2>&1; rc=$?
  [ $rc = 1 ] && grep -q "integer overflow" t_$v.out && cmp -s t_scalar.out t_$v.out && ok || no "Fehlerreihenfolge $v" "rc=$rc $(cat t_$v.out)"
done

# Ablehnungen: kein stiller Rueckfall
nein() { mk "$2" && no "$1" "uebersetzt" || { grep -q "$3" t.log && ok || no "$1" "$(head -3 t.log)"; }; }
nein "@energy danach" "@performance(variant: \"scalar\") @energy(2) $F { $B2" "widersprechen"
nein "@energy im Rumpf" "@performance(variant: \"scalar\") $F { @energy(2); $B2" "widersprechen"
nein "@energy davor" "@energy(2) @performance(variant: \"scalar\") $F { $B2" "widersprechen"
mk "@energy(2);
@performance(variant: \"unroll2\") $F { $B2" && ok || no "@energy; als Bereich" "$(head -3 t.log)"
nein "@flight_crit Methode" "type K = class { a: int64; @flight_crit @performance(variant: \"scalar\") fn g(n: int64): int64 { return n; } }; $F { return n; }" "flight_crit nicht erlaubt"
nein "@flight_crit" "@flight_crit @performance(variant: \"scalar\") $F { $B2" "LYX-PERF-001"
nein "Wert" "@performance(variant: \"avx\") $F { $B2" "LYX-PERF-001"
nein "ohne Schleife" "@performance(variant: \"unroll2\") $F { return n; }" "LYX-PERF-005"
nein "keine Vektorform" "@performance(variant: \"vector\") $F { var i: int64 := 0; while (i < n) { start := start * 3; i := i + 1; } return start; }" "LYX-PERF-005"
"$LYXC" --std-path="$ROOT" g_vector.lyx -o ga --target=arm64 > a.log 2>&1 && no "arm64" "uebersetzt" || { grep -q "LYX-PERF-001" a.log && ok || no "arm64" "$(head -3 a.log)"; }
# Methode
mk "type K = class { a: int64; @performance(variant: \"unroll2\") fn g(n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := s + i; i := i + 1; } return s; } }; $F { var k: K := new K(); return k.g(start); }" || no "Methode" "$(head -3 t.log)"
grep -q "^performance: g Zeile .*Kopien: 2" t.log && ok || no "Methode Protokoll" "$(head -3 t.log)"

# Sperren ohne Schalter: die Vektorfassung hatte Pruefung, Bereich, Breite und limit(N) uebergangen
cat > s.lyx <<'EOF'
import std.alloc;
type Klein = int64 range 0..100;
fn ovf(p: int64, n: int64): int64 { @overflow_check(true); var i: int64 := 0; var s: int64 := 9223372036854775807; while (i < n) { s := s + peek8(p + i); i := i + 1; } return s; }
fn ber(p: int64, n: int64): int64 { var i: int64 := 0; var s: Klein := 0; while (i < n) { s := s + peek8(p + i); i := i + 1; } return s; }
fn schmal(p: int64, n: int64): int64 { var i: int64 := 0; var s: int8 := 0; while (i < n) { s := s + peek8(p + i); i := i + 1; } return s; }
fn lim(p: int64, q: int64, n: int64) { var i: int64 := 0; while (i < n) limit(4) { poke8(q + i, peek8(p + i)); i := i + 1; } }
fn main(): int64 { var p: int64 := alloc(128); var i: int64 := 0; while (i < 40) { poke8(p + i, 10); i := i + 1; } PrintInt(schmal(p, 40)); PrintLn(""c); WHICH return 0; }
EOF
sperre() { sed "s/WHICH/$1/" s.lyx > s1.lyx; "$LYXC" --std-path="$ROOT" s1.lyx -o s1 > s.log 2>&1 || no "bau Sperre" "$(grep -m3 error s.log)"; ./s1 > s.out 2>&1; rc=$?; [ $rc = 1 ] && grep -q -- "$2" s.out && ok || no "Sperre $2" "rc=$rc $(cat s.out)"; }
sperre 'PrintInt(ovf(p, 40));' "integer overflow"
sperre 'PrintInt(ber(p, 40));' "ausserhalb von 0..100"
sperre 'lim(p, p + 64, 20);' "limit(4)"
[ "$(head -1 s.out)" = "-112" ] && ok || no "int8-Sammler" "$(head -1 s.out)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
