#!/usr/bin/env bash
# tests/pc_bilanz_3732_test.sh -- #3731/#3732/#3733/#3734: @performance wird am
# fertigen Code geprueft. Je Metrik: Grenze = Wert besteht, Wert-1 ist ein
# Fehler ohne Erzeugnis, offene Huelle ist nie PASS. Gegenrechnung am
# Disassemblat (objdump).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { printf '%s\n' "$1" > c.lyx; rm -f c c.map ev.json; "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o c ${2:-} > log 2>&1; }
# wert <programm> <id-Endung>: gemessener Wert aus dem Belegbericht
wert() {
  lauf "$1" "--evidence-report ev.json --map-file" || { echo "-1"; return; }
  python3 -c 'import json,sys
for o in json.load(open("ev.json"))["obligations"]:
  if o["id"].endswith(sys.argv[1]): print(o["value"] if o["status"]=="PASS" else -1)' "$2"
}
# fehler <name> <programm> <text>: Uebersetzung scheitert mit text, kein Erzeugnis
fehler() {
  lauf "$2"
  if [ $? != 0 ] && [ ! -e c ] && grep -qF -- "$3" log; then ok; else no "$1" "$(grep -m3 -E 'PERF|error' log)"; fi
}
gut() { # name, programm
  lauf "$2"
  if [ $? = 0 ] && [ -x c ]; then ok; else no "$1" "$(grep -m3 -E 'PERF|error' log)"; fi
}

M='fn main(): int64 { return f(1) * 0; }'
BIG=1000000

# ── max_stack (#3732) ─────────────────────────────────────────────────────
H='fn h1(x: int64): int64 { var a: int64[10]; a[0] := x; return a[0]; }
fn h2(x: int64): int64 { var a: int64[18]; a[0] := x; return a[0]; }'
sp() { echo "$H"$'\n'"@performance(max_stack: $1) fn f(x: int64): int64 { var a: int64[8]; a[0] := $2; return $3; }"$'\n'"$M"; }
V=$(wert "$(sp $BIG 'h1(x)' 'h2(a[0])')" /max_stack)
[ "$V" -gt 200 ] 2>/dev/null && ok || no "Stapelwert" "$V"
gut    "Grenze genau erreicht" "$(sp $V 'h1(x)' 'h2(a[0])')"
fehler "ein Byte darueber"     "$(sp $((V-1)) 'h1(x)' 'h2(a[0])')" "LYX-PERF-002: f: max_stack $((V-1)) B ueberschritten: Bedarf $V B (um 1 B), Pfad f -> h2"
# zwei Helfer nacheinander: Maximum, nicht Summe
V2=$(wert "$(sp $BIG 'x' 'h2(a[0])')" /max_stack)
[ "$V" = "$V2" ] && ok || no "Maximum statt Summe" "$V (h1+h2) gegen $V2 (nur h2)"
# Gegenrechnung am Disassemblat: je Funktion push/sub linear, Rufe + Maximum
lauf "$(sp $BIG 'h1(x)' 'h2(a[0])')" --map-file
O=$(python3 - <<'EOF'
import re,subprocess
fn={}
for l in open("c.map"):
    m=re.match(r'\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+\d+\s+(\S+)$',l)
    if m: fn[m.group(2)]=int(m.group(1),16)
adr=sorted(set(fn.values()))
def tiefe(a):
    e=next((x for x in adr if x>a),a+4096)
    out=subprocess.run(["objdump","-b","binary","-m","i386:x86-64","-M","intel","-D","-z","--no-show-raw-insn",
        "--adjust-vma=0x400000",f"--start-address={a}",f"--stop-address={e}","c"],capture_output=True,text=True).stdout
    d=best=0
    for l in out.splitlines():
        p=l.split("\t")
        if len(p)<2: continue
        t=p[1].split()
        if t[0]=="push": d+=8
        elif t[0]=="pop": d-=8
        elif t[0]=="sub" and t[1].startswith("rsp,"): d+=int(t[1][4:],16)
        elif t[0]=="add" and t[1].startswith("rsp,"): d-=int(t[1][4:],16)
        elif t[0]=="call":
            z=int(t[1],16)
            if z in adr: best=max(best,d+tiefe(z))
        elif t[0]=="ret": break   # erster Ausgang: danach folgt nur der zweite Epilog
        best=max(best,d)
    return best+8
print(tiefe(fn["f"]))
EOF
)
[ "$O" = "$V" ] && ok || no "objdump-Gegenrechnung" "Compiler $V, objdump $O"
# Beispiel aus Konzept 3.2: 64 B lebend + 8 B Uebergang + max(80, 144) = 216 B.
# Der Eintrittsuebergang von f selbst (8 B) zaehlt hier zum Wert: 224.
B='fn h1(x: int64): int64 { var a: int64[1]; return a[0]; }
fn h2(x: int64): int64 { var a: int64[9]; return a[0]; }
@performance(max_stack: 224) fn f(x: int64): int64 { var y: int64 := x; return h1(y) + h2(y); }'
gut "216-Byte-Beispiel" "$B
$M"
W=$(wert "$B
$M" /max_stack)
[ "$W" = 224 ] && ok || no "216-Byte-Beispiel Wert" "$W"
lauf "$B
$M" --emit-asm
cat > t.py <<'PY'
import re
fn=None; d={}; peak={}; ruf={}; fertig=set()
for l in open("c.asm"):
    m=re.match(r'^(\w+):',l)
    if m: fn=m.group(1); d[fn]=0; peak[fn]=0; ruf[fn]=[]; continue
    if not fn or fn in fertig: continue
    t=l.split('  ')[-1].strip().replace(',',' ').split()
    if not t: continue
    if t[0]=="push": d[fn]+=8
    elif t[0]=="pop": d[fn]-=8
    elif t[0]=="sub" and t[1]=="rsp": d[fn]+=int(t[2],0)
    elif t[0]=="call": ruf[fn].append(d[fn])
    elif t[0]=="ret": fertig.add(fn)
    peak[fn]=max(peak[fn],d[fn])
print(peak["h1"], peak["h2"], ruf["f"][-1])
PY
R=$(python3 t.py)
[ "$R" = "80 144 64" ] && ok || no "216: Rahmen laut Disassemblat (h1 h2 f-lebend)" "$R"
# zwei Stapelargumente (7. und 8.) getrennt ausgewiesen
lauf "@performance(max_stack: $BIG) fn f(a: int64, b: int64, c: int64, d: int64, e: int64, g: int64, h: int64, i: int64): int64 { return a+b+c+d+e+g+h+i; }
fn main(): int64 { return f(1,2,3,4,5,6,7,8) * 0; }" "--evidence-report ev.json"
grep -q "Stapelargumente 16 B (nicht im Wert)" ev.json && ok || no "Aufruferargumente" "$(grep -m2 -E 'Stapel|error' ev.json log)"

# Laufzeithelfer zaehlen mit (#3731: eingefuegte Aufrufe)
p() { echo "@performance(max_stack: $BIG) fn f(x: int64): int64 { $1 return x; }"$'\n'"$M"; }
L=$(wert "$(p '')" /max_stack); P=$(wert "$(p 'PrintInt(x);')" /max_stack)
[ "$P" -gt "$L" ] 2>/dev/null && ok || no "Helferstapel" "leer $L, PrintInt $P"
# @stack_limit gilt zusaetzlich, gegen dieselbe Bilanz
fehler "stack_limit strenger" "$H
@stack_limit($((V-1))) @performance(max_stack: $BIG) fn f(x: int64): int64 { var a: int64[8]; a[0] := h1(x); return h2(a[0]); }
$M" "stack_limit"

# ── offene Huelle ist nie PASS (#3731) ────────────────────────────────────
C="@performance(max_stack: $BIG, max_heap: 0, max_code_size: $BIG)"
offen() { fehler "$1" "$2" "LYX-PERF-003"; }
offen Rekursion     "$C fn f(x: int64): int64 { if (x > 5) { return f(x - 1); } return 0; }
$M"
offen Funktionszeiger "fn g(): int64 { return 1; }
$C fn f(x: int64): int64 { var p: fn(): int64 := g; return p(); }
$M"
offen asm           "$C fn f(x: int64): int64 { asm { nop; } return 0; }
$M"
offen FFI           "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
$C fn f(x: int64): int64 { return getpid() as int64; }
$M"
offen geschachtelt  "fn main(): int64 { $C fn f(x: int64): int64 { return x; } return f(1) * 0; }"
# Unit ohne Quelltext, mit Objektcode: aufrufbar, aber nie PASS
printf 'unit hid;\npub fn h(x: int64): int64 { return x; }\n' > hid.lyx
"$LYXC" --std-path="$ROOT" --compile-unit --with-objcode hid.lyx -o hid.lyu > log 2>&1; mv hid.lyx hid.weg
fehler "lyu ohne Quelle" "import hid;
$C fn f(x: int64): int64 { return h(x); }
$M" "unbekanntes Ziel 'h'"
offen mehrfassung "@cpu(baseline, avx2)
$C fn f(x: int64): int64 { return x; }
$M"

# ── max_heap: 0 (#3733) ───────────────────────────────────────────────────
hp() { echo "${2:-}"$'\n'"@performance(max_heap: 0) fn f(x: int64): int64 { $1 }"$'\n'"$M"; }
fehler "alloc(0) im Fehlerpfad" "$(hp 'if (x > 100) { var q: int64 := alloc(0); return q; } return 0;' 'import src.std.alloc;')" "Pfad f -> alloc"
fehler "Stringverkettung" "$(hp 'var c: pchar := "a"c + "b"c; return StrLen(c);')" "LYX-PERF-002"
fehler "grosses Feld"     "$(hp 'var a: int64[512]; a[0] := x; return a[0];')" "LYX-PERF-002"
fehler "new"              "$(hp 'var k: K := new K(); return k.x;' 'type K = class { x: int64; };')" "LYX-PERF-002"
fehler "im Helfer"        "$(hp 'return g(x);' 'fn g(x: int64): int64 { var a: int64[512]; a[0] := x; return a[0]; }')" "Pfad f -> g"
fehler "nie gerufen"      "@performance(max_heap: 0) fn tot(): int64 { var c: pchar := \"a\"c + \"b\"c; return StrLen(c); }
fn main(): int64 { return 0; }" "LYX-PERF-002: tot"
gut    "positive Grenze"  "@performance(max_heap: 80) fn f(x: int64): int64 { return x; }
$M"
gut    "Lesen erlaubt"    "@performance(max_heap: 0) fn f(x: int64): int64 { return StrLen(\"abc\"c) + peek8(\"abc\"c as int64); }
$M"
gut    "Feld im Rahmen"   "$(hp 'var a: int64[8]; a[0] := x; return a[0];')"

# ── max_code_size (#3734) ─────────────────────────────────────────────────
cs() { echo "fn g(x: int64): int64 { var y: int64 := 0; while (y < x) { y := y + 3; } return y; }
@performance(max_code_size: $1${2:-}) fn f(x: int64): int64 { return g(x) + g(x + 1); }
@performance(max_code_size: $BIG) fn e(x: int64): int64 { return g(x); }
fn main(): int64 { return (f(1) + e(1)) * 0; }"; }
S=$(wert "$(cs $BIG)" .f/max_code_size); E=$(wert "$(cs $BIG)" .e/max_code_size)
gut    "Code genau"  "$(cs $S)"
fehler "Code +1"     "$(cs $((S-1)))" "max_code_size $((S-1)) B ueberschritten: Bedarf $S B (um 1 B)"
# Gegenrechnung: f + g laut Karte/Dateibytes; der gemeinsame Helfer je Vertrag einmal
lauf "$(cs $BIG)" --map-file
read -r G F EE MN < <(python3 - <<'EOF'
import re
a={}
for l in open("c.map"):
    m=re.match(r'\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+\d+\s+(\S+)$',l)
    if m: a[m.group(2)]=int(m.group(1),16)
print(a["f"]-a["g"], a["e"]-a["f"], a["main"]-a["e"], 0)
EOF
)
[ "$S" = $((F+G)) ] && [ "$E" = $((EE+G)) ] && ok || no "closure = Funktion + Helfer" "f=$S ($F+$G) e=$E ($EE+$G)"
# objdump: f und g dekodieren lueckenlos, die naechste Marke ist Befehlsgrenze
O=$(python3 - <<'EOF'
import re,subprocess
a={}
for l in open("c.map"):
    m=re.match(r'\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+\d+\s+(\S+)$',l)
    if m: a[m.group(2)]=int(m.group(1),16)
for v,n in (("g","f"),("f","e")):
    out=subprocess.run(["objdump","-b","binary","-m","i386:x86-64","-D","-z","--no-show-raw-insn","--adjust-vma=0x400000",
        f"--start-address={a[v]}",f"--stop-address={a[n]+16}","c"],capture_output=True,text=True).stdout
    ad=[int(x,16) for x in re.findall(r'^\s*([0-9a-f]+):\t',out,re.M)]
    bad=[l for l in out.splitlines() if "(bad)" in l and int(l.split(":")[0],16)<a[n]]
    if a[n] not in ad or bad: print("Grenze",v,n)
EOF
)
[ -z "$O" ] && ok || no "objdump-Grenzen" "$O"
grep -qE "f scope=closure $S Byte" c.map && ok || no "Bereichskarte" "$(grep -A3 Vertragsbereiche c.map)"
LO=$(wert "$(cs $BIG ', scope: "local"')" .f/max_code_size)
[ "$LO" = "$F" ] && ok || no "scope local" "$LO statt $F"
# Unabhaengig von der Karte (#3734): Funktionen aus objdump -z finden (f an
# seinem Direktwert), Huelle selbst ablaufen. Die Zahl des Compilers ist die
# Summe der Funktionsbereiche; abgelaufen sind davon alle Bytes bis auf tote
# (zweiter Epilog, Fuellbytes).
OB='fn g(x: int64): int64 { var y: int64 := 0; while (y < x) { y := y + 3; } return y; }
@performance(max_code_size: 1000000) fn f(x: int64): int64 { return g(x) + 987654321; }
fn main(): int64 { return f(1) * 0; }'
OS=$(wert "$OB" .f/max_code_size)
lauf "$OB"
cat > u.py <<'PY'
import re,subprocess,struct
b=open("c","rb").read()
entry=struct.unpack_from("<Q",b,24)[0]
out=subprocess.run(["objdump","-b","binary","-m","i386:x86-64","-M","intel","-D","-z","--insn-width=15",
    "--adjust-vma=0x400000","c"],capture_output=True,text=True).stdout
ins={}
for l in out.splitlines():
    p=l.split("\t")
    if len(p)==3: ins[int(p[0].strip()[:-1],16)]=(len(p[1].split()),p[2].split())
ziele=sorted({int(t[1],16) for n,t in ins.values() if t[:1]==["call"] and len(t)==2 and t[1].startswith("0x")})
def nach(a): return next(z for z in ziele+[len(b)+0x400000] if z>a)
def lauf(a):
    seen=set(); fns=set(); st=[a]
    while st:
        a=st.pop()
        while a in ins and a not in seen:
            seen.add(a); n,t=ins[a]
            if a in ziele: fns.add(a)
            if t[0]=="call": st.append(int(t[1],16))
            elif t[0].startswith("j") or t[0].startswith("loop"):
                st.append(int(t[1],16))
                if t[0]=="jmp": break
            elif t[0] in ("ret","ud2"): break
            a+=n
    return seen,fns
def bytes_(seen): return sum(ins[a][0] for a in seen)
f=[z for z in ziele if any("0x3ade68b1" in " ".join(ins[a][1]) for a in ins if z<=a<nach(z))]
assert len(f)==1, f
seen,fns=lauf(f[0])
bereiche=sum(nach(z)-z for z in fns)
print(bytes_(seen), bereiche, len(fns))
PY
read -r AB BE NF < <(python3 u.py)
# Kein Byte zu wenig; ueberzaehlt wird nur Totes (hoechstens 64 B je Funktion)
[ "$OS" = "$BE" ] && [ "$NF" = 2 ] && [ "$AB" -le "$OS" ] && [ $((OS - AB)) -le $((64 * NF)) ] && ok || no "objdump ohne Karte" "Compiler $OS, Bereiche ${BE:-?} ($NF Funktionen), abgelaufen ${AB:-?}"
# local braucht keine geschlossene Huelle
gut "local mit FFI" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
@performance(max_code_size: $BIG, scope: \"local\") fn f(x: int64): int64 { return getpid() as int64; }
$M"

# Heap-Stelle ohne Eintrag des Codegens: der Systemaufruf im Helfer zaehlt
fehler "mmap im Helfer" "$(hp 'var s: pchar := StrSub("abc"c, 0, 1); return 0;' 'import std.io;')" "__lyx_h_bumpalloc"

# ── Methode, Generik, importierte Unit: Wert besteht, Wert-1 scheitert ────
beide() { # name, vorlage mit GRENZE, id-Endung
  local w; w=$(wert "${2//GRENZE/$BIG}" "$3")
  [ "$w" -gt 0 ] 2>/dev/null || { no "$1" "Wert $w: $(grep -m2 -E 'PERF|error' log)"; return; }
  gut "$1 genau" "${2//GRENZE/$w}"
  fehler "$1 -1" "${2//GRENZE/$((w-1))}" "LYX-PERF-002"
}
beide Methode 'type K = class { a: int64; @performance(max_stack: GRENZE) fn m(v: int64): int64 { var b: int64[8]; b[0] := v; return b[0] + self.a; } };
fn main(): int64 { var k: K := new K(); return k.m(0); }' K.m/max_stack
beide Generik 'type P = struct { a: int64; b: int64; c: int64; d: int64; };
@performance(max_code_size: GRENZE) fn id<T>(x: T): T { var y: T := x; return y; }
fn main(): int64 { var p: P; p.a := 1; var q: P := id<P>(p); return id<int64>(0) + q.a - 1; }' id/max_code_size
printf 'unit iu;\n@performance(max_stack: 8) pub fn h(x: int64): int64 { return x; }\n' > iu.lyx
fehler "importierte Unit" 'import iu;
fn main(): int64 { return h(0); }' "iu.lyx:2: LYX-PERF-002: h: max_stack 8"

# ── nur das statische Programm wird geprueft ──────────────────────────────
printf '@performance(max_heap: 0) pub fn h(): int64 { return 0; }\nfn main(): int64 { return h(); }\n' > w.lyx
for s in --emit=obj --shared; do
  rm -f w.out; "$LYXC" --std-path="$ROOT" $s w.lyx -o w.out > log 2>&1
  [ $? != 0 ] && [ ! -e w.out ] && grep -q 'LYX-PERF-001' log && ok || no "$s" "$(grep -m2 -E 'PERF|rror' log)"
done
# #3745: eine oeffentliche Funktion darf den Vertrag in die .lyu tragen, eine
# private nicht (er ginge verloren).
printf 'unit u;\n@performance(max_heap: 0) fn p(): int64 { return 0; }\npub fn h(): int64 { return p(); }\n' > u.lyx
"$LYXC" --std-path="$ROOT" --compile-unit u.lyx -o u_priv.lyu > log 2>&1
[ $? != 0 ] && [ ! -e u_priv.lyu ] && grep -q 'LYX-PERF-001.*compile-unit' log && ok || no "compile-unit privat" "$(grep -m2 error log)"

# gemeinsamer Helfer: der Wert je Vertrag haengt nicht an der Reihenfolge
H='fn h(x: int64): int64 { var a: int64[4]; a[0] := x; return a[0]; }'
A='@performance(max_stack: 4096) fn p(x: int64): int64 { return h(x); }'
B='@performance(max_stack: 4096) fn q(x: int64): int64 { var b: int64[20]; b[0] := h(x); return b[0]; }'
werte() { printf '%s\n%s\n%s\nfn main(): int64 { return p(0) + q(0); }\n' "$1" "$2" "$H" > o.lyx; "$LYXC" --std-path="$ROOT" o.lyx -o o --explain-performance 2>&1 | grep '^performance:' | sed 's/,.*B, Grenze/ G/' | sort; }
AB="$(werte "$A" "$B")"; BA="$(werte "$B" "$A")"
[ "$(printf '%s\n' "$AB" | grep -c performance)" = 2 ] && [ "$AB" = "$BA" ] && ok || no "Reihenfolge" "$AB / $BA"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
