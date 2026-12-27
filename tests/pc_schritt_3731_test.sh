#!/usr/bin/env bash
# tests/pc_schritt_3731_test.sh -- #3731/#3732/#3733: der Befehlsschritt der
# Huelle (pc_maschine) hat keinen stillen Default, und die Bilanz haelt gegen
# eine unabhaengige Messung: gdb fuehrt f Befehl fuer Befehl aus.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# ── Befehlsschritt an Bytemustern ─────────────────────────────────────────
# fall: Bytes (hex), Tiefe vorher, erwartete Laenge (-1 = offen), Tiefe nachher, rax vorher, rax nachher
cat > s.lyx <<'LYX'
import src.std.alloc;
import src.tools.disasm.x86;
import src.frontend.pc_maschine;
var fehler: int64 := 0;
fn fall(nr: int64, bytes: int64, n: int64, d: int64, lgSoll: int64, dSoll: int64, raxVor: int64, raxSoll: int64) {
  var code: int64 := alloc(32);
  var i: int64 := 0;
  while (i < 32) { poke8(code + i, 0x90); i := i + 1; }
  i := 0;
  while (i < n) { poke8(code + i, (bytes >> ((n - 1 - i) * 8)) & 255); i := i + 1; }
  var zs: int64 := alloc(PC_ST_GROSS);
  poke64(zs + PC_ST_D, d); poke64(zs + PC_ST_GES, 0); poke64(zs + PC_ST_RAX, raxVor);
  var aus: DisAus := new DisAus();
  var lg: int64 := PcSchritt(code, 0, 32, aus, zs);
  if (lg != lgSoll || (lg > 0 && (peek64(zs + PC_ST_D) != dSoll || peek64(zs + PC_ST_RAX) != raxSoll))) {
    PrintStr("FAIL Schritt "c); PrintInt(nr); PrintStr(": lg="c); PrintInt(lg);
    PrintStr(" d="c); PrintInt(peek64(zs + PC_ST_D)); PrintStr(" rax="c); PrintInt(peek64(zs + PC_ST_RAX)); PrintLn(""c);
    fehler := fehler + 1;
  }
}
fn main(): int64 {
  var u: int64 := 0 - 1;
  fall(1, 0x4829CC, 3, 16, 0 - 1, 0, u, u);        // sub rsp, rcx
  fall(2, 0x482BE1, 3, 16, 0 - 1, 0, u, u);        // sub rsp, rcx (Form 2B)
  fall(3, 0x4881E4F0FFFFFF, 7, 16, 0 - 1, 0, u, u); // and rsp, imm32
  fall(4, 0x488B2500000000, 7, 16, 0 - 1, 0, u, u); // mov rsp, [abs]
  fall(5, 0x4883E4F0, 4, 16, 4, 24, u, u);         // and rsp, -16
  fall(6, 0x4883E4E0, 4, 16, 4, 40, u, u);         // and rsp, -32
  fall(7, 0x488D642408, 5, 16, 5, 8, u, u);        // lea rsp, [rsp+8]
  fall(8, 0x488D6424F0, 5, 16, 5, 32, u, u);       // lea rsp, [rsp-16]
  fall(9, 0x4829C1, 3, 16, 3, 16, u, u);           // sub rcx, rax: kein rsp
  fall(10, 0x66B80900, 4, 0, 4, 0, u, u);          // mov ax, 9: rax bleibt unbekannt
  fall(11, 0x6631C0, 3, 0, 3, 0, u, u);            // xor ax, ax
  fall(12, 0xB809000000, 5, 0, 5, 0, u, 9);        // mov eax, 9
  fall(14, 0x663DFFFF, 4, 0, 4, 0, u, u);          // cmp ax, imm16
  fall(15, 0x66C7000100, 5, 0, 5, 0, u, u);        // mov word [rax], imm16
  fall(16, 0x6681C00100, 5, 0, 5, 0, u, u);        // add ax, imm16
  fall(17, 0x4889E5, 3, 8, 3, 8, u, u);             // mov rbp, rsp im Prolog
  fall(18, 0x4889E5, 3, 24, 0 - 1, 0, u, u);       // mov rbp, rsp tiefer: offen
  fall(13, 0xE900FFFFFF, 5, 0, 0 - 1, 0, u, u);    // jmp vor den Codeanfang
  return fehler;
}
LYX
if "$LYXC" --std-path="$ROOT" -I "$ROOT" s.lyx -o s > log 2>&1; then
  if ./s > s.out 2>&1; then ok; else no Befehlsschritt "$(cat s.out)"; fi
else no "Befehlsschritt uebersetzen" "$(grep -m3 error log)"; fi

# ── Orakel: gemessene Stapeltiefe und Systemaufrufe gegen die Bilanz ──────
if ! command -v gdb >/dev/null; then echo "HINWEIS: gdb fehlt, Orakel nicht gefahren"; else
cat > o.py <<'PY'
import gdb, re
f = None
for l in open("c.map"):
    m = re.match(r'\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+\d+\s+f$', l)
    if m: f = int(m.group(1), 16)
gdb.execute("set pagination off"); gdb.execute("set disable-randomization on")
gdb.execute("break *%d" % f); gdb.execute("run > out")
rsp = lambda: int(gdb.parse_and_eval("$rsp"))
ein = tief = rsp()
ret = int(gdb.parse_and_eval("*(unsigned long*)$rsp"))
sys = []
for i in range(400000):
    pc = int(gdb.parse_and_eval("$pc"))
    if pc == ret and rsp() == ein + 8: break
    if bytes(gdb.selected_inferior().read_memory(pc, 2)) == b"\x0f\x05": sys.append(int(gdb.parse_and_eval("$rax")))
    gdb.execute("stepi", to_string=True)
    tief = min(tief, rsp())
else:
    ein = None
print("MESS", -1 if ein is None else ein + 8 - tief, sum(1 for n in sys if n in (9, 12, 25, 29)))
PY
# orakel <name> <rumpf von f> [vorab]: Bilanz >= Messung; bei max_heap 0 keine Anforderung
orakel() {
  local heap="max_heap: 0, "
  printf '%s\n@performance(%smax_stack: 1000000) fn f(x: int64): int64 { %s }\nfn main(): int64 { return f(1) * 0; }\n' "${3:-}" "$heap" "$2" > c.lyx
  rm -f c c.map ev.json
  if ! "$LYXC" --std-path="$ROOT" c.lyx -o c --map-file --evidence-report ev.json > log 2>&1; then
    # Anforderung oder offene Huelle: dann nur den Stapel pruefen
    heap=""; sed -i 's/max_heap: 0, //' c.lyx
    "$LYXC" --std-path="$ROOT" c.lyx -o c --map-file --evidence-report ev.json > log 2>&1 || { no "Orakel $1" "$(grep -m2 error log)"; return; }
  fi
  local soll ist sys
  soll=$(python3 -c 'import json
for o in json.load(open("ev.json"))["obligations"]:
  if o["id"].endswith("/max_stack"): print(o["value"])')
  read -r _ ist sys < <(timeout 120 gdb -q -batch -x o.py ./c 2>&1 | grep '^MESS')
  if [ -n "$ist" ] && [ "$ist" -gt 0 ] && [ "$soll" -ge "$ist" ] && { [ -z "$heap" ] || [ "$sys" = 0 ]; }; then ok
  else no "Orakel $1" "Bilanz $soll, gemessen ${ist:-?}, Anforderungen ${sys:-?}"; fi
}
orakel leer      'return x;'
orakel feld      'var a: int64[8]; a[x] := 1; return a[x];'
orakel feldlit   'var a: int64[3] := [1,2,3]; return a[x];'
orakel grossfeld 'var a: int64[600]; a[x] := 1; return a[x];'
orakel print     'PrintLn(x); PrintFloat(1.5); return 0;'
orakel floattext 'var s: pchar := FloatToStr(1.5); PrintStr(s); return 0;'
orakel inttext   'var s: pchar := IntToStr(x); return StrLen(s);'
orakel verkettet 'var s: pchar := "a"c + "b"c; return StrLen(s);'
orakel achtargs  'return x + (h(1,2,3,4,5,6,7,x) + 1);' 'fn h(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, i: int64): int64 { return a+b+c+d+e+f+g+i; }'
orakel defer     'defer PrintInt(x); return 0;'
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
