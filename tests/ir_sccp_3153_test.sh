#!/usr/bin/env bash
# tests/ir_sccp_3153_test.sh — #3153: SCCP und Kontrollflussbereinigung der IR.
#
# Gemessen wird WIRKUNG, nicht der Zaehler des Passes:
#   * am Erzeugnis (arm64, riscv64): im Rumpf der ERSTEN Funktion des Programms
#     (vom Prolog bis zum ersten `ret`) steht kein Vergleich, kein bedingter
#     Sprung, keine Multiplikation / Division -- je nach Fall;
#   * am Abzug `--dump-ir=nach` (arm64, lyxos, wasm32): Befehle je Opcode;
#   * der WERT unter qemu (arm64, riscv64), -O2 gegen -O0.
#
# Auf x86-64 gibt es hier nichts zu messen: dort entsteht das Erzeugnis aus dem
# AST und erreicht Stage 6 nie (#3144). Der Test behauptet es auch nicht.
#
# BEIDE SEITEN (#1823): neben dem, was verschwinden muss, steht, was bleiben
# muss -- dieselbe Funktion mit `mode` als PARAMETER behaelt Vergleich und beide
# Zweige, ein lebender `x / 0` bleibt stehen und bricht ab wie bei -O0, eine
# @volatile-Bedingung wird gelesen. Ein Pass, der nur Verschwinden prueft, waere
# auch von einem erfuellt, der jede Verzweigung streicht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  no "qemu" "beide Emulatoren (arm64, riscv64) werden gebraucht"
fi

# bau NAME QUELLE ZIEL OPT  -> $TMP/NAME.ZIEL.OPT ; stderr (ohne Banner) in .log
bau() {
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  "$LYXC" "$4" --target="$3" "$TMP/$1.lyx" -o "$TMP/$1.$3.$4" 2>&1 | grep -v '^lyxc [0-9]' > "$TMP/$1.$3.$4.log"
  [ -x "$TMP/$1.$3.$4" ]
}

# lauf ZIEL BINARY -> Exitcode (Ausgabe in $TMP/lauf.out)
lauf() {
  local q="$QEMU_ARM64"; [ "$1" = riscv64 ] && q="$QEMU_RISCV64"
  "$q" "$2" > "$TMP/lauf.out" 2>&1; echo $?
}

# erste ZIEL BINARY -> Mnemoniken der ersten Funktion (Prolog bis erstes ret), eine je Zeile
erste() {
  local od mach
  if [ "$1" = arm64 ]; then od=aarch64-linux-gnu-objdump; mach=aarch64
  else od=riscv64-linux-gnu-objdump; mach=riscv:rv64; fi
  "$od" -b binary -m "$mach" -D -z --no-show-raw-insn "$2" | awk -v arch="$1" '
    /^ *[0-9a-f]+:\t/ {
      m=$2; op=$NF
      if (!drin && ((arch=="arm64" && m=="stp" && $3=="x29,") || (arch!="arm64" && m=="addi" && op ~ /^sp,sp,-/))) drin=1
      if (!drin || m=="nop") next
      print m
      if (m=="ret") exit
    }'
}

# Vergleiche und bedingte Spruenge: arm64 cmp/subs/cmn/tst, b.<bed>, cbz, tbz; riscv b<bed>, slt*
zahl_sprung() { # ZIEL MNEMONIKEN
  if [ "$1" = arm64 ]; then grep -c -E '^(cmp|cmn|subs|tst|b\.[a-z]+|cbz|cbnz|tbz|tbnz|csel|cset)$' <<<"$2"
  else grep -c -E '^(b(eq|ne|lt|ge|ltu|geu|gt|le|eqz|nez|lez|gez|ltz|gtz)|slt|sltu|slti|sltiu|seqz|snez)$' <<<"$2"; fi
}
zahl_mul() { grep -c -E '^(mul|madd|msub|smull|mulw)$' <<<"$1"; }
zahl_div() { grep -c -E '^(sdiv|udiv|div|divu|rem|remu|divw|remw)$' <<<"$1"; }
zahl_ruf() { grep -c -E '^(bl|blr|jal|jalr)$' <<<"$1"; }

# zaehleIR NAME ZIEL FUNKTION OP -> Befehle OP in FUNKTION nach Stage 6
zaehleIR() {
  "$LYXC" -O2 --target="$2" --dump-ir=nach "$TMP/$1.lyx" -o "$TMP/ir.bin" 2> /dev/null > "$TMP/ir.dump"
  python3 -I - "$TMP/ir.dump" "$3" "$4" <<'PY'
import re,sys
t=open(sys.argv[1]).read().split('\n'); fnm=sys.argv[2]; op=sys.argv[3]
nach=t.index('=== IR nach Stage 6 ===') if '=== IR nach Stage 6 ===' in t else 0
ins={}; fn=None
for l in t[nach:]:
    m=re.match(r'^(\d+): (\w+)', l)
    if m: ins[int(m.group(1))]=m.group(2)
    m=re.match(r'^fn \d+ (\w+) instrs@(\d+) n=(\d+)', l)
    if m and m.group(1)==fnm: fn=(int(m.group(2)),int(m.group(3)))
if fn is None: print(-1); sys.exit()
a,n=fn
print(sum(1 for i in range(a,a+n) if re.match(op, ins.get(i,''))))
PY
}

# -------------------------------------------------------------------------
# Quellen. Die gemessene Funktion steht jeweils VORN (das Disassemblat hat
# keine Symbole).
# -------------------------------------------------------------------------
# Die Aufgabe aus dem Issue: mode steht fest.
Q_RECHNE='fn rechne(x: int64): int64 {
  var mode: int64 := 2;
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn main(): int64 { return rechne(41); }'
# Dasselbe mit mode als PARAMETER: nichts steht fest.
Q_PARAM='fn rechne(x: int64, mode: int64): int64 {
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn main(): int64 {
  if (rechne(41, 2) != 42) { return 1; }
  if (rechne(2, 3) != 2077) { return 2; }
  return 0;
}'
# x / 0 im toten Zweig: darf nicht gefaltet werden, nicht melden, nicht stehenbleiben.
Q_DZ_TOT='fn dz(x: int64): int64 {
  var z: int64 := 0;
  var m: int64 := 1;
  if (m == 2) { return x / z; }
  return x + 5;
}
fn main(): int64 { return dz(7); }'
# x / 0 im LEBENDEN Zweig: bleibt und bricht zur Laufzeit ab wie bei -O0.
Q_DZ_LEBT='fn dz(x: int64): int64 {
  var z: int64 := 0;
  var m: int64 := 2;
  if (m == 2) { return x / z; }
  return x + 5;
}
fn main(): int64 { return dz(7); }'
# INT64_MIN / -1 (live): nicht zur Uebersetzzeit rechnen.
Q_MIN='fn mn(): int64 {
  var a: int64 := 9223372036854775807;
  a := a + 1;
  var b: int64 := 0 - 1;
  return a / b;
}
fn main(): int64 { return mn(); }'
# Nebenwirkung im toten Zweig: f() verschwindet; im lebenden bleibt sie.
Q_NEBEN_TOT='var g: int64 := 0;
fn rechne(): int64 {
  var m: int64 := 1;
  if (m == 2) { f(); }
  return 3;
}
fn f(): int64 { g := g + 1; return g; }
fn main(): int64 { var r: int64 := rechne(); return r + g; }'
Q_NEBEN_LEBT='var g: int64 := 0;
fn rechne(): int64 {
  var m: int64 := 2;
  if (m == 2) { f(); }
  return 3;
}
fn f(): int64 { g := g + 1; return g; }
fn main(): int64 { var r: int64 := rechne(); return r + g; }'
# @volatile als Bedingung: wird gelesen, nicht gefaltet.
Q_VOL='fn v(): int64 {
  @volatile var m: int64 := 2;
  if (m == 2) { return 7; }
  return 9;
}
fn main(): int64 { return v(); }'
# @volatile-Zugriff im TOTEN Zweig: darf nicht verschwinden (Funktion bleibt unberuehrt).
Q_VOLT='fn v(): int64 {
  var m: int64 := 1;
  @volatile var w: int64 := 5;
  if (m == 2) { return w; }
  return 3;
}
fn main(): int64 { return v(); }'
# Dieselbe Funktion ohne @volatile: der tote Zweig faellt weg.
Q_VOLT0="${Q_VOLT/@volatile /}"
# Schleife, deren Zaehler nach der ersten Runde nicht mehr konstant ist.
Q_LOOP='fn lauf(): int64 {
  var i: int64 := 0;
  var s: int64 := 0;
  while (i < 3) {
    if (i == 0) { s := s + 10; } else { s := s + 1; }
    i := i + 1;
  }
  return s;
}
fn main(): int64 { return lauf(); }'
# Ein zweiter Wert nur ueber einen unerreichbaren Pfad: x bleibt 1.
Q_ZWEI='fn zwei(): int64 {
  var x: int64 := 1;
  var d: int64 := 0;
  if (d == 1) { x := 2; }
  if (x == 1) { return 5; }
  return 6;
}
fn main(): int64 { return zwei(); }'
# Schleife, die nie betreten wird.
Q_NIE='fn nie(): int64 {
  var n: int64 := 0;
  var s: int64 := 7;
  while (n > 0) { s := s + n; n := n - 1; }
  return s;
}
fn main(): int64 { return nie(); }'
# Beide Zweige setzen denselben Wert: die zweite Frage steht fest, die erste nicht.
Q_GLEICH='fn gleich(c: int64): int64 {
  var a: int64 := 0;
  if (c > 3) { a := 4; } else { a := 4; }
  if (a == 4) { return 1; }
  return 2;
}
fn main(): int64 { return gleich(9) + gleich(1); }'

# Tote Zweige in einer Schleife: der Rest ist Kontrollflussbereinigung -- Marken
# der toten Zweige, ihre Sprunge ans Ende und leere Bloecke verschwinden, die
# Schleife (Kopf, Ausgang, Rueckwaertssprung) bleibt.
Q_THR='fn thr(c: int64): int64 {
  var m: int64 := 1;
  var s: int64 := 0;
  while (c > 0) {
    if (m == 2) { s := 1; } else { if (m == 3) { s := 2; } }
    c := c - 1;
    s := s + 1;
  }
  return s;
}
fn main(): int64 { return thr(4); }'

# ------------------------------------------------------------------ Lauf je Ziel
for Z in arm64 riscv64; do
  # 1. rechne: kein Vergleich, kein Sprung, keine Multiplikation mehr -- und 42
  if bau rechne "$Q_RECHNE" $Z -O2 && bau rechne "$Q_RECHNE" $Z -O0; then
    a="$(erste $Z "$TMP/rechne.$Z.-O2")"
    s="$(zahl_sprung $Z "$a")"; m="$(zahl_mul "$a")"
    [ "$s" = 0 ] && [ "$m" = 0 ] && ok "$Z rechne: kein Vergleich/Sprung/mul im Rumpf" || no "$Z rechne" "Spruenge=$s mul=$m"
    a0="$(erste $Z "$TMP/rechne.$Z.-O0")"
    s0="$(zahl_sprung $Z "$a0")"; m0="$(zahl_mul "$a0")"
    [ "$s0" -gt 0 ] && [ "$m0" -gt 0 ] && ok "$Z rechne -O0 hat sie noch (Spruenge=$s0 mul=$m0)" || no "$Z rechne -O0" "Spruenge=$s0 mul=$m0 (die Messung sieht nichts)"
    r="$(lauf $Z "$TMP/rechne.$Z.-O2")"; [ "$r" = 42 ] && ok "$Z rechne(41) = 42" || no "$Z rechne(41)" "rc=$r"
  else no "$Z rechne" "uebersetzt nicht"; fi

  # 2. beide Seiten: mode als Parameter behaelt Vergleich und beide Zweige
  if bau param "$Q_PARAM" $Z -O2; then
    a="$(erste $Z "$TMP/param.$Z.-O2")"
    s="$(zahl_sprung $Z "$a")"; m="$(zahl_mul "$a")"
    [ "$s" -gt 0 ] && [ "$m" -gt 0 ] && ok "$Z mode als Parameter: Vergleich und beide Zweige bleiben (Spruenge=$s mul=$m)" || no "$Z param" "Spruenge=$s mul=$m"
    r="$(lauf $Z "$TMP/param.$Z.-O2")"; [ "$r" = 0 ] && ok "$Z mode als Parameter: beide Zweige rechnen richtig" || no "$Z param Wert" "rc=$r"
  else no "$Z param" "uebersetzt nicht"; fi

  # 3. x / 0 im toten Zweig
  if bau dzt "$Q_DZ_TOT" $Z -O2; then
    a="$(erste $Z "$TMP/dzt.$Z.-O2")"
    d="$(zahl_div "$a")"; s="$(zahl_sprung $Z "$a")"
    [ "$d" = 0 ] && [ "$s" = 0 ] && ok "$Z x/0 im toten Zweig: weder Division noch Sprung" || no "$Z x/0 tot" "div=$d spruenge=$s"
    [ ! -s "$TMP/dzt.$Z.-O2.log" ] && ok "$Z x/0 im toten Zweig: keine Meldung" || no "$Z x/0 tot Meldung" "$(cat "$TMP/dzt.$Z.-O2.log")"
    r="$(lauf $Z "$TMP/dzt.$Z.-O2")"; [ "$r" = 12 ] && ok "$Z dz(7) = 12" || no "$Z dz(7)" "rc=$r"
  else no "$Z x/0 tot" "uebersetzt nicht"; fi

  # 4. x / 0 im lebenden Zweig: bleibt, bricht ab wie bei -O0
  if bau dzl "$Q_DZ_LEBT" $Z -O2 && bau dzl "$Q_DZ_LEBT" $Z -O0; then
    a="$(erste $Z "$TMP/dzl.$Z.-O2")"; d="$(zahl_div "$a")"
    [ "$d" -gt 0 ] && ok "$Z x/0 lebend: Division bleibt" || no "$Z x/0 lebend" "div=$d"
    r2="$(lauf $Z "$TMP/dzl.$Z.-O2")"; o2="$(cat "$TMP/lauf.out")"
    r0="$(lauf $Z "$TMP/dzl.$Z.-O0")"; o0="$(cat "$TMP/lauf.out")"
    [ "$r2" = "$r0" ] && [ "$o2" = "$o0" ] && ok "$Z x/0 lebend: rc=$r2 wie -O0" || no "$Z x/0 lebend" "-O2 rc=$r2 '$o2' -O0 rc=$r0 '$o0'"
  else no "$Z x/0 lebend" "uebersetzt nicht"; fi

  # 5. INT64_MIN / -1
  if bau mn "$Q_MIN" $Z -O2 && bau mn "$Q_MIN" $Z -O0; then
    a="$(erste $Z "$TMP/mn.$Z.-O2")"; d="$(zahl_div "$a")"
    [ "$d" -gt 0 ] && ok "$Z MIN / -1: Division bleibt" || no "$Z MIN/-1" "div=$d"
    r2="$(lauf $Z "$TMP/mn.$Z.-O2")"; o2="$(cat "$TMP/lauf.out")"
    r0="$(lauf $Z "$TMP/mn.$Z.-O0")"; o0="$(cat "$TMP/lauf.out")"
    [ "$r2" = "$r0" ] && [ "$o2" = "$o0" ] && ok "$Z MIN / -1: rc=$r2 wie -O0" || no "$Z MIN/-1" "-O2 rc=$r2 '$o2' -O0 rc=$r0 '$o0'"
  else no "$Z MIN/-1" "uebersetzt nicht"; fi

  # 5b. #3850: -Osafe behauptet nur nachweislich sichere Umformungen -- SCCP laeuft
  # dort mit; belegt wird, dass x/0 und MIN/-1 im lebenden Zweig stehen bleiben und
  # rc und Ausgabe wie bei -O0 sind, und dass der tote Zweig trotzdem faellt.
  for Q in "dzl:$Q_DZ_LEBT" "mn:$Q_MIN"; do
    n="${Q%%:*}"; q="${Q#*:}"
    if bau $n "$q" $Z -Osafe && bau $n "$q" $Z -O0; then
      a="$(erste $Z "$TMP/$n.$Z.-Osafe")"; d="$(zahl_div "$a")"
      rs="$(lauf $Z "$TMP/$n.$Z.-Osafe")"; os="$(cat "$TMP/lauf.out")"
      r0="$(lauf $Z "$TMP/$n.$Z.-O0")"; o0="$(cat "$TMP/lauf.out")"
      [ "$d" -gt 0 ] && [ "$rs" = "$r0" ] && [ "$os" = "$o0" ] && ok "$Z -Osafe $n: Division bleibt, rc=$rs wie -O0" || no "$Z -Osafe $n" "div=$d rc=$rs '$os' -O0 rc=$r0 '$o0'"
    else no "$Z -Osafe $n" "uebersetzt nicht"; fi
  done
  if bau dzt "$Q_DZ_TOT" $Z -Osafe; then
    a="$(erste $Z "$TMP/dzt.$Z.-Osafe")"; d="$(zahl_div "$a")"
    r="$(lauf $Z "$TMP/dzt.$Z.-Osafe")"
    [ "$d" = 0 ] && [ "$r" = 12 ] && ok "$Z -Osafe x/0 im toten Zweig: keine Division, dz(7) = 12" || no "$Z -Osafe x/0 tot" "div=$d rc=$r"
  else no "$Z -Osafe x/0 tot" "uebersetzt nicht"; fi

  # 6. Nebenwirkung im toten / lebenden Zweig
  if bau nt "$Q_NEBEN_TOT" $Z -O2 && bau nl "$Q_NEBEN_LEBT" $Z -O2; then
    a="$(erste $Z "$TMP/nt.$Z.-O2")"; c="$(zahl_ruf "$a")"
    [ "$c" = 0 ] && ok "$Z f() im toten Zweig verschwindet" || no "$Z f() tot" "Aufrufe=$c"
    r="$(lauf $Z "$TMP/nt.$Z.-O2")"; [ "$r" = 3 ] && ok "$Z toter Zweig: g bleibt 0 (rc 3)" || no "$Z f() tot Wert" "rc=$r"
    a="$(erste $Z "$TMP/nl.$Z.-O2")"; c="$(zahl_ruf "$a")"
    [ "$c" -gt 0 ] && ok "$Z f() im lebenden Zweig bleibt" || no "$Z f() lebend" "Aufrufe=$c"
    r="$(lauf $Z "$TMP/nl.$Z.-O2")"; [ "$r" = 4 ] && ok "$Z lebender Zweig: f() lief (rc 4)" || no "$Z f() lebend Wert" "rc=$r"
  else no "$Z Nebenwirkung" "uebersetzt nicht"; fi

  # 7. @volatile als Bedingung
  if bau vol "$Q_VOL" $Z -O2; then
    a="$(erste $Z "$TMP/vol.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" -gt 0 ] && ok "$Z @volatile-Bedingung bleibt (Spruenge=$s)" || no "$Z @volatile" "Vergleich verschwunden"
    r="$(lauf $Z "$TMP/vol.$Z.-O2")"; [ "$r" = 7 ] && ok "$Z @volatile: 7" || no "$Z @volatile Wert" "rc=$r"
  else no "$Z @volatile" "uebersetzt nicht"; fi

  # 7b. @volatile im toten Zweig bleibt, ohne @volatile faellt der Zweig
  if bau volt "$Q_VOLT" $Z -O2 && bau volt0 "$Q_VOLT0" $Z -O2; then
    a="$(erste $Z "$TMP/volt.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" -gt 0 ] && ok "$Z @volatile im toten Zweig: Vergleich + Zugriff bleiben (Spruenge=$s)" || no "$Z @volatile toter Zweig" "Vergleich verschwunden"
    a="$(erste $Z "$TMP/volt0.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" = 0 ] && ok "$Z ohne @volatile: toter Zweig weg (Spruenge=0)" || no "$Z ohne @volatile" "Spruenge=$s"
    r="$(lauf $Z "$TMP/volt.$Z.-O2")"; [ "$r" = 3 ] && ok "$Z @volatile toter Zweig: 3" || no "$Z volt Wert" "rc=$r"
  else no "$Z @volatile toter Zweig" "uebersetzt nicht"; fi

  # 8. Schleife
  if bau loop "$Q_LOOP" $Z -O2; then
    r="$(lauf $Z "$TMP/loop.$Z.-O2")"; [ "$r" = 12 ] && ok "$Z Schleifenzaehler: 12" || no "$Z Schleife" "rc=$r (30 hiesse: Zaehler zu frueh konstant)"
    a="$(erste $Z "$TMP/loop.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" -gt 0 ] && ok "$Z Schleife behaelt ihre Spruenge" || no "$Z Schleife Spruenge" "$s"
  else no "$Z Schleife" "uebersetzt nicht"; fi

  # 9. zweiter Wert nur ueber unerreichbaren Pfad
  if bau zwei "$Q_ZWEI" $Z -O2; then
    a="$(erste $Z "$TMP/zwei.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" = 0 ] && ok "$Z unerreichbarer zweiter Wert: kein Sprung" || no "$Z zwei" "Spruenge=$s"
    r="$(lauf $Z "$TMP/zwei.$Z.-O2")"; [ "$r" = 5 ] && ok "$Z zwei() = 5" || no "$Z zwei Wert" "rc=$r"
  else no "$Z zwei" "uebersetzt nicht"; fi

  # 10. nie betretene Schleife
  if bau nie "$Q_NIE" $Z -O2; then
    a="$(erste $Z "$TMP/nie.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" = 0 ] && ok "$Z nie betretene Schleife: kein Sprung" || no "$Z nie" "Spruenge=$s"
    r="$(lauf $Z "$TMP/nie.$Z.-O2")"; [ "$r" = 7 ] && ok "$Z nie() = 7" || no "$Z nie Wert" "rc=$r"
  else no "$Z nie" "uebersetzt nicht"; fi

  # 12. tote Zweige in der Schleife: Bereinigung, Schleife bleibt
  if bau thr "$Q_THR" $Z -O2; then
    r="$(lauf $Z "$TMP/thr.$Z.-O2")"; [ "$r" = 4 ] && ok "$Z thr(4) = 4" || no "$Z thr Wert" "rc=$r"
    a="$(erste $Z "$TMP/thr.$Z.-O2")"; s="$(zahl_sprung $Z "$a")"
    [ "$s" -gt 0 ] && ok "$Z thr: die Schleife behaelt ihre Spruenge" || no "$Z thr Spruenge" "$s"
  else no "$Z thr" "uebersetzt nicht"; fi

  # 11. beide Zweige gleich: die zweite Frage steht fest, die erste nicht
  if bau gleich "$Q_GLEICH" $Z -O2; then
    r="$(lauf $Z "$TMP/gleich.$Z.-O2")"; [ "$r" = 2 ] && ok "$Z gleich: 2" || no "$Z gleich Wert" "rc=$r"
  else no "$Z gleich" "uebersetzt nicht"; fi
done

# ------------------------------------------------- lyxos: AUSGEFUEHRT (lbf_run)
# Nur Ganzzahlfaelle (der lokale Lader liefert Syscall-Ergebnisse in rax statt
# rdx, alles was Speicher anfordert faultet). Der Wert kommt als Exit-Code.
lyxos_wert() { # NAME ERWARTET
  "$LYXC" -O2 --target=lyxos "$TMP/$1.lyx" -o "$TMP/$1.lyxnative" > /dev/null 2>&1 || { no "lyxos $1" "uebersetzt nicht"; return; }
  printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/%s.lyxnative"c); return 111; }' "$TMP" "$1" > "$TMP/r.lyx"
  LYX_STD_PATH="$ROOT/std" "$LYXC" "$TMP/r.lyx" -o "$TMP/r" > /dev/null 2>&1 || { no "lyxos $1" "Lader uebersetzt nicht"; return; }
  timeout 10 "$TMP/r" > /dev/null 2>&1; local rc=$?
  [ "$rc" = "$2" ] && ok "lyxos $1 = $2" || no "lyxos $1" "rc=$rc erwartet $2"
}
lyxos_wert rechne 42
lyxos_wert param 0
lyxos_wert dzt 12
lyxos_wert loop 12
lyxos_wert zwei 5
lyxos_wert nie 7
lyxos_wert gleich 2
lyxos_wert thr 4
lyxos_wert vol 7

# ------------------------------------------------------------ Abzug je IR-Ziel
for Z in arm64 riscv64 lyxos wasm32; do
  printf '%s\n' "$Q_THR" > "$TMP/thr.lyx"
  e="$(zaehleIR thr $Z thr 'irCmpEq')"; g="$(zaehleIR thr $Z thr 'irCmpGt')"
  l="$(zaehleIR thr $Z thr 'irLabel')"; j="$(zaehleIR thr $Z thr 'irJmp')"
  [ "$e" = 0 ] && [ "$g" = 1 ] && [ "$l" = 2 ] && [ "$j" = 1 ] && ok "$Z Abzug: thr ohne tote Zweige (cmpEq=$e cmpGt=$g Marken=$l Spruenge=$j)" || no "$Z Abzug thr" "cmpEq=$e (0) cmpGt=$g (1) Marken=$l (2) jmp=$j (1)"
  printf '%s\n' "$Q_RECHNE" > "$TMP/rechne.lyx"
  c="$(zaehleIR rechne $Z rechne 'irCmp')"; b="$(zaehleIR rechne $Z rechne 'irBr')"; m="$(zaehleIR rechne $Z rechne 'irMul')"
  [ "$c" = 0 ] && [ "$b" = 0 ] && [ "$m" = 0 ] && ok "$Z Abzug: rechne ohne Vergleich/Sprung/Mul" || no "$Z Abzug rechne" "cmp=$c br=$b mul=$m"
  printf '%s\n' "$Q_PARAM" > "$TMP/param.lyx"
  c="$(zaehleIR param $Z rechne 'irCmp')"; b="$(zaehleIR param $Z rechne 'irBr')"; m="$(zaehleIR param $Z rechne 'irMul')"
  [ "$c" -gt 0 ] && [ "$b" -gt 0 ] && [ "$m" -gt 0 ] && ok "$Z Abzug: mode als Parameter behaelt cmp=$c br=$b mul=$m" || no "$Z Abzug param" "cmp=$c br=$b mul=$m"
  printf '%s\n' "$Q_DZ_TOT" > "$TMP/dzt.lyx"
  d="$(zaehleIR dzt $Z dz 'irDiv')"
  [ "$d" = 0 ] && ok "$Z Abzug: x/0 im toten Zweig weg" || no "$Z Abzug x/0" "irDiv=$d"
done

# ------------------------------------------- 32-Bit-Ziele: SCCP bleibt aus
# arm-cm und xtensa rechnen in 32 Bit; `2147483647 + 1` ist dort negativ. Der
# Optimierer rechnet in 64 Bit und darf deshalb nichts entscheiden.
Q_W32='fn t(): int64 {
  var a: int64 := 2147483647;
  a := a + 1;
  if (a < 0) { return 1; }
  return 2;
}
fn main(): int64 { return t(); }'
printf '%s\n' "$Q_W32" > "$TMP/w32.lyx"
for Z in arm_cm esp32; do
  c="$(zaehleIR w32 $Z t 'irCmp')"
  [ "$c" -gt 0 ] && ok "$Z: SCCP aus, der Vergleich bleibt (irCmp=$c)" || no "$Z 32-Bit" "irCmp=$c, der Vergleich wurde mit 64-Bit-Rechnung entschieden"
done
printf '%s\n' "$Q_W32" > "$TMP/w32.lyx"
c="$(zaehleIR w32 arm64 t 'irCmp')"
[ "$c" = 0 ] && ok "arm64 (64 Bit): derselbe Text wird gefaltet" || no "arm64 w32" "irCmp=$c"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
