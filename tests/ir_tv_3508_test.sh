#!/usr/bin/env bash
# tests/ir_tv_3508_test.sh -- #3508: Translation Validation der IR-Passe (src/ir_tv.lyx).
#
# Zwei Teile, beide messen WIRKUNG:
#
#  A. Der Pruefer gegen Paare von Befehlsstroemen, die der Test selbst baut --
#     gleichwertige UND absichtlich falsche (`x*8` zu `x<<2`, entferntes
#     Laden/Schreiben/Dividieren, falsch gefaltete Verzweigung, Speicher-CSE
#     ueber einen Aufruf). Er muss die falschen mit Gegenbeispiel melden UND die
#     richtigen durchlassen: ein Pruefer, der nur "ungleich" kennt, waere von
#     jedem Pass-Fehler erfuellt und von jeder Umformung geschlagen (#1823).
#     Ein nicht modellierter Opcode ergibt "nicht geprueft" (2), nie "bestanden".
#
#  B. `lyxc --validate-ir` an echten Programmen auf arm64 und riscv64 (und dem
#     x86-Diagnoseweg): je Pass wirkt er (Spalte "wirksam"), nichts wird
#     beanstandet, der Exit-Code ist 0; ein nicht modellierter Opcode steht in
#     der Zaehlung, nicht unter "geprueft".
#
# Grenze (nicht Teil des Tests): x86-64 erzeugt sein Erzeugnis ohne Stage 6
# (#3144); geprueft wird die IR, die die IR-Ziele bekaemen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# ---------------------------------------------------------------- Teil A
cat > "$TMP/u.lyx" <<'EOF'
unit main;
import src.ir;
import src.ir_tv;

// Befehl i in buf: op dest src1 src2 imm (callmode 0)
fn I(buf: int64, i: int64, op: int64, d: int64, s1: int64, s2: int64, imm: int64) {
  var p: int64 := buf + i * IR_INSTR_SIZE;
  poke64(p, op); poke64(p + 8, d); poke64(p + 16, s1); poke64(p + 24, s2); poke64(p + 32, 0 - 1);
  poke64(p + 40, imm); poke64(p + 48, 0); poke64(p + 56, 0); poke64(p + 64, 0); poke64(p + 72, 0);
}

// Ergebnis NACH den Meldungen des Pruefers, auf einer eigenen Zeile
fn P(name: pchar, r: int64) {
  PrintStr("\n"c); PrintStr(name); PrintStr("="c); PrintInt(r); PrintStr("\n"c);
}

// Entscheider gegen Sollwert: x op y (Konstanten) gegen CONST soll. Gezaehlt
// wird nur ein BEWEIS; rechnet _sym anders als _lauf, bleibt er aus.
var gFaelle: int64 := 0;
var gBewiesen: int64 := 0;
fn T(tv: IrTv, m: IRModule, a: int64, b: int64, op: int64, x: int64, y: int64, soll: int64) {
  I(a, 0, IRO_CONST_INT, 20, 0 - 1, 0 - 1, x);
  I(a, 1, IRO_CONST_INT, 21, 0 - 1, 0 - 1, y);
  I(a, 2, op, 0, 20, 21, 0);
  I(b, 0, IRO_CONST_INT, 0, 0 - 1, 0 - 1, soll);
  var vor: int64 := peek64(tv.sBew + TV_P_FALTEN * 8);
  var r: int64 := tv.vergleiche(m, TV_P_FALTEN, "f"c, a, 3, b, 1);
  gFaelle += 1;
  if r == 0 && peek64(tv.sBew + TV_P_FALTEN * 8) == vor + 1 { gBewiesen += 1; }
  else { PrintStr("\nabweichend: op="c); PrintInt(op); PrintStr(" x="c); PrintInt(x); PrintStr(" y="c); PrintInt(y); PrintStr("\n"c); }
}

fn B(w: bool): int64 { if w { return 1; } return 0; }

fn main(): int64 {
  var m: IRModule := new IRModule();
  m.init();
  var tv: IrTv := new IrTv();
  tv.init();
  var a: int64 := alloc(80 * 40);
  var b: int64 := alloc(80 * 40);
  var N: int64 := 0 - 1;
  var r: int64 := 0;

  // x = Slot 8, y = Slot 9, p = Slot 10; Rueckgabe = Slot 0.
  // 1/2: x * 8  gegen  x << 3 (gleich)  und  x << 2 (falsch)
  I(a, 0, IRO_CONST_INT, 20, N, N, 8);
  I(a, 1, IRO_MUL, 0, 8, 20, 0);
  I(b, 0, IRO_CONST_INT, 20, N, N, 3);
  I(b, 1, IRO_SHL, 0, 8, 20, 0);
  P("shl3"c, tv.vergleiche(m, TV_P_STAERKE, "f"c, a, 2, b, 2));
  I(b, 0, IRO_CONST_INT, 20, N, N, 2);
  P("shl2"c, tv.vergleiche(m, TV_P_STAERKE, "f"c, a, 2, b, 2));

  // 3/4: ungenutztes Laden. p als Eingabe: Eckwert 0 laesst das Laden abbrechen.
  //   falsch: entfernt (der Abbruch verschwindet, #3461); richtig: nur ein Laden
  //   ohne Abbruchmoeglichkeit entfaellt -- hier die Basis ist ein Alloc-Ergebnis.
  I(a, 0, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(a, 1, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 0, N, N, 5);
  P("ladenWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 2, b, 1));
  I(a, 0, IRO_CONST_INT, 22, N, N, 16);
  I(a, 1, IRO_ALLOC, 10, 22, N, 0);
  I(a, 2, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(a, 3, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 22, N, N, 16);
  I(b, 1, IRO_ALLOC, 10, 22, N, 0);
  I(b, 2, IRO_CONST_INT, 0, N, N, 5);
  P("ladenOkWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 4, b, 3));

  // 5/6: ungenutzte Division: durch y (kann 0 sein) darf nicht fallen, durch 3 darf.
  I(a, 0, IRO_DIV, 21, 8, 9, 0);
  I(a, 1, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 0, N, N, 5);
  P("divWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 2, b, 1));
  I(a, 0, IRO_CONST_INT, 22, N, N, 3);
  I(a, 1, IRO_DIV, 21, 8, 22, 0);
  I(a, 2, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 22, N, N, 3);
  I(b, 1, IRO_CONST_INT, 0, N, N, 5);
  P("divKonstWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 3, b, 2));

  // 7: ein Schreibzugriff (STORE_FIELD) entfaellt
  I(a, 0, IRO_STORE_FIELD, 8, 9, 10, 0);   // Wert y -> [p + 8]
  I(a, 1, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 0, N, N, 5);
  P("storeWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 2, b, 1));

  // 8/9: Verzweigung. x < x ist nie wahr, also gilt der Sonst-Zweig (7).
  //   0: CMP_LT t20 = x,x   1: BR_FALSE t20 L1   2: ret=5  3: JMP L2  4: L1  5: ret=7  6: L2
  I(a, 0, IRO_CMP_LT, 20, 8, 8, 0);
  I(a, 1, IRO_BR_FALSE, N, 20, N, 1);
  I(a, 2, IRO_CONST_INT, 0, N, N, 5);
  I(a, 3, IRO_JMP, N, N, N, 2);
  I(a, 4, IRO_LABEL, N, N, N, 1);
  I(a, 5, IRO_CONST_INT, 0, N, N, 7);
  I(a, 6, IRO_LABEL, N, N, N, 2);
  I(b, 0, IRO_CONST_INT, 0, N, N, 7);
  P("foldRichtig"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 7, b, 1));
  I(b, 0, IRO_CONST_INT, 0, N, N, 5);
  P("foldFalsch"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 7, b, 1));

  // 10/11: Schleife s = sum(2*i, i<3) = 6 gegen Konstante 6 und 7
  //   t30 = 0 (i)  t31 = 0 (s)  L1: t32 = i < 3  BR_FALSE L2  s += 2*i  i += 1  JMP L1  L2: ret = s
  I(a, 0, IRO_CONST_INT, 30, N, N, 0);
  I(a, 1, IRO_CONST_INT, 31, N, N, 0);
  I(a, 2, IRO_LABEL, N, N, N, 1);
  I(a, 3, IRO_CONST_INT, 33, N, N, 3);
  I(a, 4, IRO_CMP_LT, 32, 30, 33, 0);
  I(a, 5, IRO_BR_FALSE, N, 32, N, 2);
  I(a, 6, IRO_ADD, 34, 30, 30, 0);
  I(a, 7, IRO_ADD, 31, 31, 34, 0);
  I(a, 8, IRO_CONST_INT, 35, N, N, 1);
  I(a, 9, IRO_ADD, 30, 30, 35, 0);
  I(a, 10, IRO_JMP, N, N, N, 1);
  I(a, 11, IRO_LABEL, N, N, N, 2);
  I(a, 12, IRO_STORE_LOCAL, 0, 31, N, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 6);
  P("schleife6"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 13, b, 1));
  I(b, 0, IRO_CONST_INT, 0, N, N, 7);
  P("schleife7"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 13, b, 1));

  // 12/13: Speicher-CSE. l1 + l2 mit zwei Lesezugriffen derselben Stelle:
  // ohne Aufruf dazwischen darf l2 durch l1 ersetzt werden, MIT Aufruf nicht.
  //   0: l1 = [p+0]  1: (CALL f)  2: l2 = [p+0]  3: ret = l1 + l2
  I(a, 0, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(a, 1, IRO_LOAD_FIELD, 22, 10, 0, 0);
  I(a, 2, IRO_ADD, 0, 21, 22, 0);
  I(b, 0, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(b, 1, IRO_ADD, 0, 21, 21, 0);
  P("cseOhneRuf"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 3, b, 2));
  I(a, 0, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(a, 1, IRO_CALL, 23, 7, 24, 0);
  I(a, 2, IRO_LOAD_FIELD, 22, 10, 0, 0);
  I(a, 3, IRO_ADD, 0, 21, 22, 0);
  I(b, 0, IRO_LOAD_FIELD, 21, 10, 0, 0);
  I(b, 1, IRO_CALL, 23, 7, 24, 0);
  I(b, 2, IRO_ADD, 0, 21, 21, 0);
  P("cseUeberRuf"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 4, b, 3));

  // 14: zwei Aufrufe vertauscht (Reihenfolge ist beobachtbar)
  I(a, 0, IRO_CALL, 23, 1, 24, 0);
  I(a, 1, IRO_CALL, 25, 2, 24, 0);
  I(b, 0, IRO_CALL, 25, 2, 24, 0);
  I(b, 1, IRO_CALL, 23, 1, 24, 0);
  P("rufTausch"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 2, b, 2));

  // 15/16: vorzeichenlos gegen vorzeichenbehaftet: x <u 3 ist fuer negatives x falsch
  I(a, 0, IRO_CONST_INT, 20, N, N, 3);
  I(a, 1, IRO_CMP_ULT, 0, 8, 20, 0);
  I(b, 0, IRO_CONST_INT, 20, N, N, 3);
  I(b, 1, IRO_CMP_LT, 0, 8, 20, 0);
  P("vzFalsch"c, tv.vergleiche(m, TV_P_STAERKE, "f"c, a, 2, b, 2));
  P("vzGleich"c, tv.vergleiche(m, TV_P_STAERKE, "f"c, a, 2, a, 2));

  // 17: nicht modellierter Opcode (inline asm): 2, nie 0
  I(a, 0, IRO_ASM, 23, N, N, 1);
  P("unmodelliert"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 1, a, 1));
  P("histogramm167"c, peek64(tv.hist + IRO_ASM * 8));

  // #4031 @-Adresse: b := 5; p := @b; peek64(p). Entfernt ein Pass den
  // Schreibzugriff auf b, sieht der Leser ueber den Zeiger etwas anderes.
  I(a, 0, IRO_CONST_INT, 30, N, N, 5);
  I(a, 1, IRO_LOAD_LOCAL_ADDR, 23, 30, N, 0);
  I(a, 2, IRO_CALL_BUILTIN, 20, 23, N, 202);
  I(a, 3, IRO_CONST_INT, 0, N, N, 1);
  I(b, 0, IRO_LOAD_LOCAL_ADDR, 23, 30, N, 0);
  I(b, 1, IRO_CALL_BUILTIN, 20, 23, N, 202);
  I(b, 2, IRO_CONST_INT, 0, N, N, 1);
  P("adrGleich"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 4, a, 4));
  P("adrStoreWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 4, b, 3));
  // Schreiben ueber den Zeiger aendert den Slot: die alte Konstante waere falsch
  I(a, 0, IRO_CONST_INT, 30, N, N, 5);
  I(a, 1, IRO_LOAD_LOCAL_ADDR, 23, 30, N, 0);
  I(a, 2, IRO_CONST_INT, 24, N, N, 9);
  I(a, 3, IRO_STORE_FIELD, 0, 24, 23, 0);
  I(a, 4, IRO_LOAD_LOCAL, 0, 30, N, 0);
  I(b, 0, IRO_CONST_INT, 30, N, N, 5);
  I(b, 1, IRO_LOAD_LOCAL_ADDR, 23, 30, N, 0);
  I(b, 2, IRO_CONST_INT, 24, N, N, 9);
  I(b, 3, IRO_STORE_FIELD, 0, 24, 23, 0);
  I(b, 4, IRO_CONST_INT, 0, N, N, 9);
  P("adrZeigerRichtig"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 5, b, 5));
  I(b, 4, IRO_CONST_INT, 0, N, N, 5);
  P("adrZeigerFalsch"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 5, b, 5));

  // #4031 weitere Opcodes: f32-Wandlung (0.1 gerundet), Wurzel, extern-Aufruf
  I(a, 0, IRO_CONST_INT, 20, N, N, 4591870180066957722);   // 0.1
  I(a, 1, IRO_F64_ZU_F32, 21, 20, N, 0);
  I(a, 2, IRO_F32_ZU_F64, 0, 21, N, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 4591870180174331904);    // (0.1 as f32) as f64
  P("f32Richtig"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 3, b, 1));
  I(b, 0, IRO_CONST_INT, 0, N, N, 4591870180066957722);
  P("f32Falsch"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 3, b, 1));
  I(a, 0, IRO_CONST_INT, 20, N, N, 4616189618054758400);   // 4.0
  I(a, 1, IRO_FSQRT, 0, 20, N, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 4611686018427387904);    // 2.0
  P("wurzel"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 2, b, 1));
  I(a, 0, IRO_CALL_EXTERN, 23, 1, 7, 3);
  poke64(a + 32, 24);
  I(b, 0, IRO_CALL_EXTERN, 23, 1, 7, 4);
  poke64(b + 32, 24);
  P("externGleich"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 1, a, 1));
  P("externName"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 1, b, 1));

  // #4031 Entscheider. x == <64-Bit-Zahl> gegen 0: keine Stichprobe trifft die Zahl
  I(a, 0, IRO_CONST_INT, 20, N, N, 1311768467294899695);
  I(a, 1, IRO_CMP_EQ, 0, 8, 20, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 0);
  P("nurEineZahl"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 2, b, 1));
  // (x & y) + (x | y) == x + y: wahr fuer alle Eingaben, nur ueber den Loeser
  I(a, 0, IRO_BITAND, 20, 8, 9, 0);
  I(a, 1, IRO_OR, 21, 8, 9, 0);
  I(a, 2, IRO_ADD, 0, 20, 21, 0);
  I(b, 0, IRO_ADD, 0, 8, 9, 0);
  var vor: int64 := peek64(tv.sBew + TV_P_CSE * 8);
  P("undOder"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 3, b, 1));
  P("undOderBewiesen"c, peek64(tv.sBew + TV_P_CSE * 8) - vor);
  // dasselbe ohne Konfliktbudget: nicht entschieden, nie "bewiesen"
  tv.beweis.budget := 0;
  var off: int64 := peek64(tv.sOffen + TV_P_CSE * 8);
  P("budget"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 3, b, 1));
  P("budgetOffen"c, peek64(tv.sOffen + TV_P_CSE * 8) - off);
  tv.beweis.budget := 3000;
  // Verzweigung und vorzeichenloser Vergleich: x <u 3 gegen (x == 0 | x == 1 | x == 2)
  I(a, 0, IRO_CONST_INT, 20, N, N, 3);
  I(a, 1, IRO_CMP_ULT, 0, 8, 20, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 0);
  I(b, 1, IRO_CONST_INT, 21, N, N, 2);
  I(b, 2, IRO_CMP_UGT, 22, 8, 21, 0);
  I(b, 3, IRO_BR_TRUE, N, 22, N, 1);
  I(b, 4, IRO_CONST_INT, 0, N, N, 1);
  I(b, 5, IRO_LABEL, N, N, N, 1);
  vor := peek64(tv.sBew + TV_P_SCCP * 8);
  P("zweig"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 2, b, 6));
  P("zweigBewiesen"c, peek64(tv.sBew + TV_P_SCCP * 8) - vor);
  // Division: entfernt ein Pass den Abbruch bei genau einem Teiler, findet ihn der Loeser
  I(a, 0, IRO_CONST_INT, 20, N, N, 987654321012345);
  I(a, 1, IRO_SUB, 21, 8, 20, 0);
  I(a, 2, IRO_CONST_INT, 22, N, N, 100);
  I(a, 3, IRO_DIV, 23, 22, 21, 0);
  I(a, 4, IRO_CONST_INT, 0, N, N, 5);
  I(b, 0, IRO_CONST_INT, 0, N, N, 5);
  P("divEinTeiler"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 5, b, 1));

  // #4031: memset (216) ohne immFloat hat drei Argumente; die Aenderung des
  // dritten muss auffallen
  I(a, 0, IRO_CONST_INT, 30, N, N, 4096);
  I(a, 1, IRO_CONST_INT, 31, N, N, 0);
  I(a, 2, IRO_CONST_INT, 32, N, N, 8);
  I(a, 3, IRO_CALL_BUILTIN, 20, 30, N, 216);
  I(b, 0, IRO_CONST_INT, 30, N, N, 4096);
  I(b, 1, IRO_CONST_INT, 31, N, N, 0);
  I(b, 2, IRO_CONST_INT, 32, N, N, 16);
  I(b, 3, IRO_CALL_BUILTIN, 20, 30, N, 216);
  P("memsetGleich"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 4, a, 4));
  P("memsetLaenge"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 4, b, 4));

  // #4031 Entscheider-Semantik je Opcode an Eckwerten
  var min: int64 := 1 << 63;
  var max: int64 := min ^ (0 - 1);
  var werte: int64 := alloc(7 * 8);
  poke64(werte, 0); poke64(werte + 8, 1); poke64(werte + 16, 0 - 1); poke64(werte + 24, min);
  poke64(werte + 32, max); poke64(werte + 40, 65); poke64(werte + 48, 1311768467294899695);
  var i: int64 := 0;
  while i < 7 {
    var x: int64 := peek64(werte + i * 8);
    T(tv, m, a, b, IRO_NEG, x, 0, 0 - x);
    T(tv, m, a, b, IRO_NOT, x, 0, x ^ (0 - 1));
    T(tv, m, a, b, IRO_BITNOT, x, 0, x ^ (0 - 1));
    var j: int64 := 0;
    while j < 7 {
      var y: int64 := peek64(werte + j * 8);
      var n: int64 := y & 63;
      var lr: int64 := x >> n;
      if n > 0 { lr := lr & ((1 << (64 - n)) - 1); }
      T(tv, m, a, b, IRO_ADD, x, y, x + y);
      T(tv, m, a, b, IRO_SUB, x, y, x - y);
      T(tv, m, a, b, IRO_BITAND, x, y, x & y);
      T(tv, m, a, b, IRO_OR, x, y, x | y);
      T(tv, m, a, b, IRO_XOR, x, y, x ^ y);
      T(tv, m, a, b, IRO_SHL, x, y, x << n);
      T(tv, m, a, b, IRO_SHR, x, y, lr);
      T(tv, m, a, b, IRO_SAR, x, y, x >> n);
      T(tv, m, a, b, IRO_CMP_EQ, x, y, B(x == y));
      T(tv, m, a, b, IRO_CMP_NEQ, x, y, B(x != y));
      T(tv, m, a, b, IRO_CMP_LT, x, y, B(x < y));
      T(tv, m, a, b, IRO_CMP_LE, x, y, B(x <= y));
      T(tv, m, a, b, IRO_CMP_GT, x, y, B(x > y));
      T(tv, m, a, b, IRO_CMP_GE, x, y, B(x >= y));
      T(tv, m, a, b, IRO_CMP_ULT, x, y, B((x ^ min) < (y ^ min)));
      T(tv, m, a, b, IRO_CMP_UGT, x, y, B((x ^ min) > (y ^ min)));
      j += 1;
    }
    i += 1;
  }
  P("opFaelle"c, gFaelle);
  P("opBewiesen"c, gBewiesen);

  // #4031 @-Adresse und poke ueber den Zeiger (Builtin 203): b := 5; poke(@b, 9)
  I(a, 0, IRO_CONST_INT, 30, N, N, 5);
  I(a, 1, IRO_LOAD_LOCAL_ADDR, 40, 30, N, 0);
  I(a, 2, IRO_CONST_INT, 41, N, N, 9);
  I(a, 3, IRO_CALL_BUILTIN, 20, 40, N, 203);
  I(a, 4, IRO_LOAD_LOCAL, 0, 30, N, 0);
  I(b, 0, IRO_CONST_INT, 30, N, N, 5);
  I(b, 1, IRO_LOAD_LOCAL_ADDR, 40, 30, N, 0);
  I(b, 2, IRO_CONST_INT, 41, N, N, 9);
  I(b, 3, IRO_CALL_BUILTIN, 20, 40, N, 203);
  I(b, 4, IRO_CONST_INT, 0, N, N, 5);
  P("pokeAlt"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 5, b, 5));

  // #4031 SIMD: v := int32[2]; v[0] := 3; return (v + v)[0]
  I(a, 0, IRO_CONST_INT, 20, N, N, 2);
  I(a, 1, IRO_SIMD_NEW, 21, 20, N, 4);
  I(a, 2, IRO_CONST_INT, 22, N, N, 0);
  I(a, 3, IRO_CONST_INT, 23, N, N, 3);
  I(a, 4, IRO_SIMD_STORE_ELEM, 22, 23, 21, 20);
  I(a, 5, IRO_SIMD_ADD, 24, 21, 21, 20);
  I(a, 6, IRO_SIMD_LOAD_ELEM, 0, 24, 22, 20);
  I(b, 0, IRO_CONST_INT, 20, N, N, 2);
  I(b, 1, IRO_SIMD_NEW, 21, 20, N, 4);
  I(b, 2, IRO_CONST_INT, 22, N, N, 0);
  I(b, 3, IRO_CONST_INT, 23, N, N, 3);
  I(b, 4, IRO_SIMD_STORE_ELEM, 22, 23, 21, 20);
  I(b, 5, IRO_SIMD_ADD, 24, 21, 21, 20);
  I(b, 6, IRO_CONST_INT, 0, N, N, 6);
  P("simdRichtig"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 7, b, 7));
  I(b, 6, IRO_CONST_INT, 0, N, N, 3);
  P("simdFalsch"c, tv.vergleiche(m, TV_P_CSE, "f"c, a, 7, b, 7));

  // 18-22: #3875 Builtin-Argumente. Arg-Slots 0 und 1 (Stelligkeit 2 = immFloat 3):
  // gleiche Id und Reihenfolge, aber geaendertes oder vertauschtes Argument.
  I(a, 0, IRO_CONST_INT, 0, N, N, 11);
  I(a, 1, IRO_CONST_INT, 1, N, N, 22);
  I(a, 2, IRO_CALL_BUILTIN, 20, N, N, 7);
  poke64(a + 2 * 80 + 48, 3);
  memcpy(b, a, 3 * 80);
  P("bltGleich"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 3, b, 3));
  I(b, 1, IRO_CONST_INT, 1, N, N, 23);
  P("bltArgAnders"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 3, b, 3));
  I(b, 0, IRO_CONST_INT, 0, N, N, 22);
  I(b, 1, IRO_CONST_INT, 1, N, N, 11);
  P("bltArgTausch"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 3, b, 3));
  // Ein Slot AUSSERHALB der Stelligkeit darf nicht mitzaehlen (tote Nachbarn)
  I(a, 0, IRO_CONST_INT, 2, N, N, 1);
  I(a, 1, IRO_CALL_BUILTIN, 20, N, N, 7);
  poke64(a + 80 + 48, 3);
  memcpy(b, a, 2 * 80);
  I(b, 0, IRO_CONST_INT, 2, N, N, 2);
  P("bltNachbar"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 2, b, 2));
  I(a, 1, IRO_CALL_BUILTIN, 20, N, N, 999);   // unbekannte Id, keine Stelligkeit
  P("bltOhne"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 2, a, 2));

  // 23-26: indirekter Aufruf, Wandlungen, throw
  I(a, 0, IRO_CALL_INDIRECT, 23, 8, 24, 1);
  I(b, 0, IRO_CALL_INDIRECT, 23, 9, 24, 1);
  P("indGleich"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 1, a, 1));
  P("indZiel"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 1, b, 1));
  I(a, 0, IRO_CONST_INT, 20, N, N, 7);
  I(a, 1, IRO_ITOF, 21, 20, N, 0);
  I(a, 2, IRO_FTOI, 0, 21, N, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 7);
  P("wandlung"c, tv.vergleiche(m, TV_P_SCCP, "f"c, a, 3, b, 1));
  I(a, 0, IRO_THROW, N, 8, N, 0);
  I(b, 0, IRO_CONST_INT, 0, N, N, 0);
  P("throwWeg"c, tv.vergleiche(m, TV_P_TOT, "f"c, a, 1, b, 1));

  // 27: PrintStr (Id 1) liest die Laenge in Slot 1 -- auch die wird verglichen
  I(a, 0, IRO_CONST_INT, 0, N, N, 11);
  I(a, 1, IRO_CONST_INT, 1, N, N, 3);
  I(a, 2, IRO_CALL_BUILTIN, 20, N, N, 1);
  memcpy(b, a, 3 * 80);
  I(b, 1, IRO_CONST_INT, 1, N, N, 4);
  P("druckLaenge"c, tv.vergleiche(m, TV_P_GVN, "f"c, a, 3, b, 3));
  return 0;
}
EOF
( cd "$ROOT" && "$LYXC" "$TMP/u.lyx" -o "$TMP/u" > "$TMP/u.log" 2>&1 )
if [ ! -x "$TMP/u" ]; then
  no "Pruefer baut" "$(grep -v '^lyxc [0-9]' "$TMP/u.log" | head -5)"
else
  ( ulimit -v 8000000; "$TMP/u" > "$TMP/u.out" 2>&1 ); rc=$?
  [ "$rc" = 0 ] || no "Pruefer laeuft" "rc=$rc"
  w() { grep -a "^$1=" "$TMP/u.out" | tail -1 | cut -d= -f2; }
  chk() { # NAME ERWARTET BEDEUTUNG
    local g; g="$(w "$1")"
    [ "$g" = "$2" ] && ok "A: $3" || no "A: $3" "$1=$g, erwartet $2"
  }
  chk shl3 0 "x*8 zu x<<3 wird durchgelassen"
  chk shl2 1 "x*8 zu x<<2 wird mit Gegenbeispiel gemeldet"
  chk ladenWeg 1 "entferntes Laden (Abbruch bei null) wird gemeldet (#3461)"
  chk ladenOkWeg 0 "entferntes Laden ohne Abbruchmoeglichkeit wird durchgelassen"
  chk divWeg 1 "entfernte Division durch eine Variable wird gemeldet (#3460)"
  chk divKonstWeg 0 "entfernte Division durch 3 wird durchgelassen"
  chk storeWeg 1 "entfernter Schreibzugriff wird gemeldet"
  chk foldRichtig 0 "richtig gefaltete Verzweigung wird durchgelassen"
  chk foldFalsch 1 "falsch gefaltete Verzweigung wird gemeldet"
  chk schleife6 0 "Schleife gegen die richtige Konstante"
  chk schleife7 1 "Schleife gegen die falsche Konstante"
  chk cseOhneRuf 0 "Speicher-CSE ohne Aufruf dazwischen wird durchgelassen"
  chk cseUeberRuf 1 "Speicher-CSE UEBER einen Aufruf wird gemeldet"
  chk rufTausch 1 "vertauschte Aufrufe werden gemeldet"
  chk vzFalsch 1 "vorzeichenlos gegen vorzeichenbehaftet wird gemeldet"
  chk vzGleich 0 "identische Strome werden durchgelassen"
  chk unmodelliert 2 "nicht modellierter Opcode ergibt 'nicht geprueft' (2), nie 0"
  chk histogramm167 1 "der nicht modellierte Opcode steht im Histogramm"
  chk adrGleich 0 "@-Adresse ist modelliert (#4031)"
  chk adrStoreWeg 1 "entferntes Schreiben eines adressierten Slots vor peek wird gemeldet"
  chk adrZeigerRichtig 0 "Schreiben ueber den Zeiger kommt im Slot an"
  chk adrZeigerFalsch 1 "alte Konstante trotz Schreiben ueber den Zeiger wird gemeldet"
  chk f32Richtig 0 "F64->F32->F64 rechnet wie FCVT"
  chk f32Falsch 1 "uebergangene f32-Rundung wird gemeldet"
  chk wurzel 0 "FSQRT ist modelliert"
  chk externGleich 0 "externer Aufruf ist modelliert"
  chk externName 1 "anderer externer Name wird gemeldet"
  chk nurEineZahl 1 "Entscheider findet die eine Zahl, die keine Stichprobe trifft"
  chk undOder 0 "wahre Gleichung wird durchgelassen"
  chk undOderBewiesen 1 "und als bewiesen gezaehlt"
  chk budget 0 "ohne Budget bleibt es bei der Stichprobe"
  chk budgetOffen 1 "und zaehlt als nicht entschieden"
  chk zweig 0 "Verzweigung gegen vorzeichenlosen Vergleich"
  chk zweigBewiesen 1 "ueber Spruenge bewiesen"
  chk divEinTeiler 1 "Abbruch bei genau einem Teiler wird gefunden"
  chk opFaelle 805 "Entscheider-Tabelle vollstaendig gelaufen"
  chk opBewiesen 805 "_sym rechnet je Opcode wie erwartet (bewiesen)"
  chk pokeAlt 1 "alte Konstante trotz poke ueber den Zeiger wird gemeldet"
  chk simdRichtig 0 "SIMD NEW/STORE/ADD/LOAD gerechnet"
  chk simdFalsch 1 "falscher SIMD-Wert wird gemeldet"
  chk memsetGleich 0 "memset hat eine Stelligkeit"
  chk memsetLaenge 1 "und sein drittes Argument zaehlt"
  chk bltGleich 0 "gleiche Builtin-Argumente werden durchgelassen (#3875)"
  chk bltArgAnders 1 "geaendertes Builtin-Argument bei gleicher Id wird gemeldet (#3875)"
  chk bltArgTausch 1 "vertauschte Builtin-Argumente werden gemeldet (#3875)"
  chk bltNachbar 0 "Slot ausserhalb der Stelligkeit zaehlt nicht"
  chk bltOhne 2 "Builtin ohne Stelligkeit ergibt 'nicht geprueft', nie 0"
  chk indGleich 0 "indirekter Aufruf wird verglichen"
  chk indZiel 1 "geaendertes Ziel eines indirekten Aufrufs wird gemeldet"
  chk wandlung 0 "ITOF/FTOI sind modelliert"
  chk throwWeg 1 "entferntes throw wird gemeldet"
  chk druckLaenge 1 "geaenderte Laenge von PrintStr (Slot 1) wird gemeldet"
  # Die Meldung nennt Pass, Funktion, Eingabe und beide Seiten
  if grep -a -q "^tv: GEGENBEISPIEL Pass=strengthReduction Funktion=f" "$TMP/u.out" \
     && grep -a -q "^tv:   Eingabe t8 = " "$TMP/u.out" \
     && grep -a -q "^tv:   vorher : Rueckgabe(" "$TMP/u.out" \
     && grep -a -q "^tv:   nachher: Rueckgabe(" "$TMP/u.out"; then
    ok "A: Meldung nennt Pass, Funktion, Eingabe, vorher und nachher"
  else no "A: Meldung" "$(grep -a '^tv:' "$TMP/u.out" | head -6)"; fi
  if grep -a -q "Abbruch(2" "$TMP/u.out"; then ok "A: das entfernte Laden wird als Abbruch der Vorher-Seite gezeigt"
  else no "A: Abbruch" "keine Zeile Abbruch(2 ..."; fi
fi

# #3875: jede IRO_-Konstante ist modelliert oder hier benannt. Ein neuer Opcode
# macht diese Zeile rot, bis er modelliert oder bewusst aufgenommen ist.
UNMOD="IRO_ASM IRO_SIMD_CMP_EQ IRO_SIMD_CMP_GE IRO_SIMD_CMP_GT IRO_SIMD_CMP_LE IRO_SIMD_CMP_LT IRO_SIMD_CMP_NE"
NAMEN="$(grep -oE '^pub con IRO_[A-Z0-9_]+' "$ROOT/src/ir.lyx" | awk '{print $3}')"
{ printf 'unit main;\nimport src.ir;\nimport src.ir_tv;\nfn main(): int64 {\n  var tv: IrTv := new IrTv();\n  tv.init();\n'
  for N in $NAMEN; do printf '  if !tv._opOk(%s) { PrintStr("%s\\n"c); }\n' "$N" "$N"; done
  printf '  return 0;\n}\n'; } > "$TMP/op.lyx"
( cd "$ROOT" && "$LYXC" "$TMP/op.lyx" -o "$TMP/op" > "$TMP/op.log" 2>&1 )
g="$([ -x "$TMP/op" ] && ( ulimit -v 8000000; "$TMP/op" ) | LC_ALL=C sort | tr '\n' ' ')"
[ "$g" = "$UNMOD " ] && ok "A: nicht modellierte Opcodes = die benannte Liste" || no "A: Opcode-Liste" "ist: ${g:-baut nicht: $(tail -3 "$TMP/op.log")}"

# ---------------------------------------------------------------- Teil B
# bauv NAME QUELLE ZIEL -> $TMP/NAME.ZIEL.log (Ausgabe), rc in $TMP/NAME.ZIEL.rc
bauv() {
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  ( ulimit -v 8000000; "$LYXC" -O2 --target="$3" --validate-ir "$TMP/$1.lyx" -o "$TMP/$1.$3.bin" > "$TMP/$1.$3.log" 2>&1; echo $? > "$TMP/$1.$3.rc" )
}
# spalte NAME ZIEL PASS N -> Zahl in Spalte N (2 = Aufrufe, 3 = wirksam, 4 = geprueft, 5 = nicht modelliert, 7 = Gegenbeispiele)
spalte() {
  grep -a "^tv: $3 |" "$TMP/$1.$2.log" | tail -1 | awk -F'|' -v n="$4" '{ gsub(/ /,"",$n); print $n }'
}
beide() { # NAME QUELLE
  for Z in arm64 riscv64; do bauv "$1" "$2" "$Z"; done
}

beide p_staerke 'unit main;
fn f(x: int64): int64 { return x * 8 + x * 1; }
fn main(): int64 { return f(3); }'
beide p_kopie 'unit main;
fn f(x: int64): int64 { var a: int64 := x; var b: int64 := a; var t: int64 := b + 1; return b; }
fn main(): int64 { return f(3); }'
beide p_zweig 'unit main;
fn f(x: int64): int64 { var k: int64 := 3; if k > 5 { return x * 2; } return x + 1; }
fn main(): int64 { return f(3); }'
beide p_cse 'unit main;
fn f(x: int64, y: int64): int64 { return (x + y) * (x + y); }
fn main(): int64 { return f(3, 4); }'
beide p_licm 'unit main;
fn f(x: int64, y: int64): int64 { var s: int64 := 0; var i: int64 := 0; while i < 10 { s := s + x * y; i := i + 1; } return s; }
fn main(): int64 { return f(3, 4); }'
beide p_adresse 'unit main;
fn f(x: int64): int64 { var a: int64 := x * 8; var b: int64 := 5; var p: int64 := @b; return a + peek64(p); }
fn main(): int64 { return f(3); }'

for Z in arm64 riscv64; do
  for N in p_staerke p_kopie p_zweig p_cse p_licm p_adresse; do
    rc="$(cat "$TMP/$N.$Z.rc" 2>/dev/null)"
    g="$(grep -a -c 'GEGENBEISPIEL' "$TMP/$N.$Z.log")"
    [ "$rc" = 0 ] && [ "$g" = 0 ] && ok "B: $N $Z: Exit 0, kein Gegenbeispiel" || no "B: $N $Z" "rc=$rc, Gegenbeispiele=$g: $(head -c 300 "$TMP/$N.$Z.log")"
  done
  w="$(spalte p_staerke $Z strengthReduction 3)"; [ "${w:-0}" -ge 1 ] && ok "B: $Z strengthReduction wirkt ($w) und ist geprueft ($(spalte p_staerke $Z strengthReduction 4))" || no "B: $Z strengthReduction" "wirksam=$w"
  w="$(spalte p_kopie $Z copyPropagation 3)"; [ "${w:-0}" -ge 1 ] && ok "B: $Z copyPropagation wirkt ($w)" || no "B: $Z copyPropagation" "wirksam=$w"
  w="$(spalte p_kopie $Z deadCodeElimination 3)"; [ "${w:-0}" -ge 1 ] && ok "B: $Z deadCodeElimination wirkt ($w)" || no "B: $Z deadCodeElimination" "wirksam=$w"
  w="$(spalte p_zweig $Z sccp 3)"; [ "${w:-0}" -ge 1 ] && ok "B: $Z sccp wirkt ($w)" || no "B: $Z sccp" "wirksam=$w"
  w="$(( $(spalte p_cse $Z commonSubexprElimination 3) + $(spalte p_cse $Z globalValueNumbering 3) ))"; [ "${w:-0}" -ge 1 ] && ok "B: $Z CSE/GVN wirkt ($w)" || no "B: $Z CSE/GVN" "wirksam=$w"
  w="$(spalte p_licm $Z 'schleifenpass(LICM)' 3)"; [ "${w:-0}" -ge 1 ] && ok "B: $Z LICM wirkt ($w)" || no "B: $Z LICM" "wirksam=$w"
  # Der Gesamtvergleich ist nie weniger geprueft als wirksam minus nicht modelliert
  w="$(spalte p_staerke $Z 'Stage6-gesamt' 3)"; g="$(spalte p_staerke $Z 'Stage6-gesamt' 4)"
  [ "${w:-0}" -ge 1 ] && [ "$g" = "$w" ] && ok "B: $Z Stage 6 gesamt: $g von $w Funktionen geprueft" || no "B: $Z gesamt" "wirksam=$w geprueft=$g"
  # #4031: @b (LOAD_LOCAL_ADDR) ist modelliert und wird geprueft
  u="$(spalte p_adresse $Z strengthReduction 5)"; gp="$(spalte p_adresse $Z strengthReduction 4)"
  [ "${u:-1}" = 0 ] && [ "${gp:-0}" -ge 1 ] && ok "B: $Z @-Adresse: geprueft ($gp)" || no "B: $Z @-Adresse" "nicht modelliert=$u, geprueft=$gp"
  bew="$(spalte p_staerke $Z strengthReduction 8)"
  [ "${bew:-0}" -ge 1 ] && ok "B: $Z strengthReduction bewiesen ($bew)" || no "B: $Z bewiesen" "bewiesen=$bew"
done

# #3875: ein echtes Programm -- der Helfer StrConcat unter PrintStr, PrintLn
# samt Zeilenumbruch, peek/poke: alle Builtins haben eine Stelligkeit
beide p_blt 'unit main;
fn f(s: pchar, p: int64): int64 { PrintStr(s + "x"); PrintLn(1); poke64(p, 2); PrintInt(peek64(p)); return 0; }
fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return f("a"c, p); }'
for Z in arm64 riscv64; do
  g="$(grep -a 'ohne Stelligkeit:' "$TMP/p_blt.$Z.log" | awk -F': ' '{print $NF}')"
  [ "$(cat "$TMP/p_blt.$Z.rc")" = 0 ] && [ "$g" = 0 ] && ok "B: $Z jeder Builtin-Aufruf hat eine Stelligkeit" || no "B: $Z Stelligkeit" "rc=$(cat "$TMP/p_blt.$Z.rc") ohne=$g"
done

# x86-64: Diagnoseweg ueber die IR (das Erzeugnis entsteht dort ohne Stage 6)
printf '%s\n' 'unit main;
fn f(x: int64): int64 { return x * 8; }
fn main(): int64 { return f(3); }' > "$TMP/x86.lyx"
( ulimit -v 8000000; "$LYXC" -O2 --validate-ir "$TMP/x86.lyx" -o "$TMP/x86.bin" > "$TMP/x86.log" 2>&1; echo $? > "$TMP/x86.rc" )
w="$(awk -F'|' '/^tv: strengthReduction \|/ { gsub(/ /,"",$3); print $3 }' "$TMP/x86.log" | tail -1)"
[ "$(cat "$TMP/x86.rc")" = 0 ] && [ "${w:-0}" -ge 1 ] && ok "B: x86-64: --validate-ir prueft die IR (strengthReduction wirksam $w)" || no "B: x86-64" "rc=$(cat "$TMP/x86.rc") wirksam=$w"
# und das Erzeugnis entsteht weiterhin
[ -x "$TMP/x86.bin" ] && ok "B: x86-64: Erzeugnis entsteht trotz --validate-ir" || no "B: x86-64 Erzeugnis" "fehlt"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
