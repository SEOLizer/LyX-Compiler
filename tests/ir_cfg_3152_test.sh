#!/usr/bin/env bash
# tests/ir_cfg_3152_test.sh — #3152: CFG, Dominatoren, Schleifen der IR.
#
# Der Graph wird nicht an sich selbst geprueft:
#   1. Blockzahl und Kanten gegen das Disassemblat (arm64, riscv64, -O0/-O2),
#      Schleifenkoepfe gegen die Ziele der Rueckwaertsspruenge.
#   2. Dominatoren, Schleifenruempfe und Praeheader gegen eine zweite Rechnung
#      (naiver Fixpunkt ueber Mengen, hier in awk) aus den gemeldeten Kanten.
#   3. Schleifenzahl beidseitig: geschachtelt 2, continue 1, ohne
#      Rueckwaertskante 0.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Nur int64, keine Division, Felder oder Aufrufe in den gemessenen Funktionen:
# sonst setzt das Backend eigene Pruefspruenge. form steht vorn, weil das
# Disassemblat keine Symbole hat.
cat > "$TMP/p.lyx" <<'LYX'
fn form(n: int64, a: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  if (a > 5) { s := 1; } else { s := 2; }
  while (i < n) { s := s + i; i := i + 1; }
  if (s > 100) { return 100; }
  return s;
}
fn gerade(a: int64): int64 {
  if (a > 5) { return 1; } else { a := a + 2; }
  if (a == 3) { a := 9; }
  return a;
}
fn schachtel(n: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    var j: int64 := 0;
    while (j < i) { s := s + j; j := j + 1; }
    i := i + 1;
  }
  return s;
}
fn weiter(n: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    i := i + 1;
    if (i == 2) { continue; }
    if (i == 7 && s > 1) { break; }
    s := s + i;
  }
  return s;
}
fn main(): int64 { return form(3, 4) + gerade(1) + schachtel(4) + weiter(9); }
LYX

# Ein Block je Zeile: "nr: nachfolger..." (aufsteigend) aus --dump-cfg.
ir_graph() { # <dump> <funktion>
  awk -v fn="$2" '
    $1=="CFG" { an = ($3==fn); next }
    an && /^B/ { b=substr($1,2); n=0; for (i=4; i<=NF && $i!="idom:"; i++) s[n++]=substr($i,2)+0
                 if (n==2 && s[0]>s[1]) { t=s[0]; s[0]=s[1]; s[1]=t }
                 printf "%s:", b; for (i=0;i<n;i++) printf " %d", s[i]; print "" }' "$1"
}

# Dasselbe aus dem Disassemblat der ERSTEN Funktion (vom ersten Prolog bis zum
# ersten ret). riscv setzt einen bedingten Sprung als "b<bed> weiter; j Ziel"
# und hinter j ein nop (Platz fuer den weiten Sprung) -- das zaehlt nicht mit.
asm_graph() { # <arch> <binary> <graph|zurueck>
  local od mach
  if [ "$1" = arm64 ]; then od=aarch64-linux-gnu-objdump; mach=aarch64
  else od=riscv64-linux-gnu-objdump; mach=riscv:rv64; fi
  "$od" -b binary -m "$mach" -D -z --no-show-raw-insn "$2" | awk -v arch="$1" -v was="$3" '
    function hex(x,  i,v) { sub(/^0x/,"",x); v=0; for (i=1;i<=length(x);i++) v=v*16+index("0123456789abcdef",substr(x,i,1))-1; return v }
    /^ *[0-9a-f]+:\t/ {
      adr=hex(substr($1,1,length($1)-1)); m=$2; op=$NF
      if (!drin && ((arch=="arm64" && m=="stp" && $3=="x29,") || (arch!="arm64" && m=="addi" && op=="sp,sp,-32"))) drin=1
      if (!drin || m=="nop") next
      N++; A[N]=adr; M[N]=m; O[N]=op
      if (m=="ret") exit
    }
    END {
      for (i=1;i<=N;i++) {
        m=M[i]; k[i]=""
        if (arch=="arm64") { if (m=="b") k[i]="j"; else if (m ~ /^(b\.|cbz|cbnz|tbz|tbnz)/) k[i]="c" }
        else { if (m=="j") k[i]="j"; else if (m ~ /^b/) k[i]="c" }
        if (k[i]!="") { c=split(O[i],p,","); T[i]=hex(p[c]) }
      }
      if (arch!="arm64") for (i=1;i<N;i++)
        if (k[i]=="c" && k[i+1]=="j" && T[i]==A[i+2]) { k[i]=""; k[i+1]="c" }
      for (i=1;i<=N;i++) { idx[A[i]]=i }
      L[1]=1
      for (i=1;i<=N;i++) if (k[i]!="") { L[idx[T[i]]]=1; L[i+1]=1
        if (was=="zurueck" && T[i]<=A[i]) z[idx[T[i]]]=1 }
      nb=-1; for (i=1;i<=N;i++) { if (i in L) { nb++; erst[nb]=i }; B[i]=nb }
      erst[nb+1]=N+1
      if (was=="zurueck") { for (i=1;i<=N;i++) if (i in z) print B[i]; exit }
      for (b=0;b<=nb;b++) {
        l=erst[b+1]-1; n=0
        if (k[l]!="j" && b<nb) s[n++]=b+1
        if (k[l]!="") { t=B[idx[T[l]]]; if (!(n==1 && s[0]==t)) s[n++]=t }
        if (n==2 && s[0]>s[1]) { x=s[0]; s[0]=s[1]; s[1]=x }
        printf "%d:", b; for (i=0;i<n;i++) printf " %d", s[i]; print ""
      }
    }'
}

# Zweite Rechnung: Dominatoren als Mengenfixpunkt, daraus Schleifen. Jede
# Abweichung von der Ausgabe des Compilers ist eine Zeile.
naiv() { # <dump>
  awk '
    function pruef(   b,i,p,c,neu,aend,r,u,h,l,x,st,ss,txt,ph,np,beste) {
      if (name=="") return
      split("",R); R[0]=1; aend=1
      while (aend) { aend=0; for (b=0;b<n;b++) if (R[b]) for (i=0;i<ns[b];i++) if (!R[S[b,i]]) { R[S[b,i]]=1; aend=1 } }
      split("",D)
      for (b=0;b<n;b++) if (R[b]) for (c=0;c<n;c++) if (R[c] && (b>0 || c==0)) D[b,c]=1
      aend=1
      while (aend) { aend=0
        for (b=1;b<n;b++) if (R[b]) for (c=0;c<n;c++) if (c!=b && D[b,c]) {
          for (p=0;p<n;p++) if (R[p]) for (i=0;i<ns[p];i++) if (S[p,i]==b && !D[p,c]) { delete D[b,c]; aend=1 } } }
      for (b=0;b<n;b++) {
        txt=""; for (c=0;c<n;c++) if (D[b,c]) txt=txt " B" c
        if (txt!=DOM[b]) print name " B" b " dom: gemeldet" DOM[b] " naiv" txt
        # idom = der strenge Dominator, den alle anderen strengen dominieren
        beste="-"; if (R[b]) { beste="B0"; for (c=0;c<n;c++) if (c!=b && D[b,c]) { r=1; for (x=0;x<n;x++) if (x!=b && D[b,x] && !D[c,x]) r=0; if (r) beste="B" c } }
        if (IDOM[b]!=beste) print name " B" b " idom: gemeldet " IDOM[b] " naiv " beste
      }
      l=0
      for (h=0;h<n;h++) {
        split("",K); sp=0; K[h]=1; rueck=0
        for (u=0;u<n;u++) if (R[u] && D[u,h]) for (i=0;i<ns[u];i++) if (S[u,i]==h) { rueck=1; if (!K[u]) { K[u]=1; st[sp++]=u } }
        if (!rueck) continue
        while (sp>0) { x=st[--sp]; for (p=0;p<n;p++) if (R[p] && !K[p]) for (i=0;i<ns[p];i++) if (S[p,i]==x && !K[p]) { K[p]=1; st[sp++]=p } }
        np=0; ph="-"
        for (p=0;p<n;p++) if (R[p] && !K[p]) for (i=0;i<ns[p];i++) if (S[p,i]==h) { np++; ph="B" p; if (ns[p]!=1) ph="-" }
        if (np!=1) ph="-"
        txt="kopf: B" h " praeheader: " ph " rumpf:"; for (x=0;x<n;x++) if (K[x]) txt=txt " B" x
        if (txt!=SL[l]) print name " Schleife " l ": gemeldet [" SL[l] "] naiv [" txt "]"
        l++
      }
      if (l!=nl || l!=soll) print name " Schleifenzahl gemeldet " nl "/" soll " naiv " l
    }
    $1=="CFG" { pruef(); name=$3; n=0; nl=0; split($5,a,"="); soll=a[2]; next }
    /^B[0-9]/ { b=n++; ns[b]=0; m=0; DOM[b]=""
      for (i=2;i<=NF;i++) { if ($i=="succ:") {m=1; continue} if ($i=="idom:") {m=2; continue} if ($i=="dom:") {m=3; continue}
        if (m==1) S[b,ns[b]++]=substr($i,2)+0; else if (m==2) IDOM[b]=$i; else if (m==3) DOM[b]=DOM[b] " " $i } }
    /^Schleife / { sub(/^Schleife /,""); SL[nl++]=$0 }
    END { pruef() }' "$1"
}

zahl() { awk -v fn="$2" '$1=="CFG" && $3==fn { split($5,a,"="); print a[2] }' "$1"; }

for ziel in arm64 riscv64; do
  for o in -O0 -O2; do
    w="$ziel $o"
    if ! "$LYXC" --std-path="$ROOT" --target=$ziel $o --dump-cfg "$TMP/p.lyx" -o "$TMP/p" > "$TMP/d" 2>&1; then
      no "$w uebersetzt" "$(tail -3 "$TMP/d")"; continue
    fi
    ir_graph "$TMP/d" form > "$TMP/ir"
    asm_graph $ziel "$TMP/p" graph > "$TMP/asm"
    if [ -s "$TMP/ir" ] && [ "$(wc -l < "$TMP/ir")" -ge 8 ] && cmp -s "$TMP/ir" "$TMP/asm"; then
      ok "$w: Bloecke und Kanten wie im Disassemblat ($(wc -l < "$TMP/ir") Bloecke)"
    else no "$w: CFG gegen Disassemblat" "$(diff "$TMP/ir" "$TMP/asm" | tr '\n' ';')"; fi
    koepfe="$(awk '$1=="CFG"{an=($3=="form")} an && /^Schleife/ {print substr($3,2)}' "$TMP/d")"
    hinten="$(asm_graph $ziel "$TMP/p" zurueck)"
    if [ -n "$koepfe" ] && [ "$koepfe" = "$hinten" ]; then ok "$w: Schleifenkopf = Ziel des Rueckwaertssprungs"
    else no "$w: Schleifenkopf" "CFG [$koepfe], Disassemblat [$hinten]"; fi
    ab="$(naiv "$TMP/d")"
    if [ -z "$ab" ]; then ok "$w: Dominatoren/Schleifen = naiver Fixpunkt"
    else no "$w: naiver Fixpunkt" "$(echo "$ab" | head -5)"; fi
    ist="$(zahl "$TMP/d" form) $(zahl "$TMP/d" gerade) $(zahl "$TMP/d" schachtel) $(zahl "$TMP/d" weiter)"
    if [ "$ist" = "1 0 2 1" ]; then ok "$w: Schleifenzahlen form/gerade/schachtel/weiter = $ist"
    else no "$w: Schleifenzahlen" "ist $ist, soll 1 0 2 1"; fi
    # geschachtelt: der innere Rumpf liegt ganz im aeusseren
    if awk '$1=="CFG"{an=($3=="schachtel")} an && /^Schleife/ { z++; s=$0; sub(/.*rumpf:/,"",s); r[z]=s" " }
            END { c=split(r[2],t," "); if (z!=2 || c<1) exit 1; for (i=1;i<=c;i++) if (index(r[1]," " t[i] " ")==0) exit 1 }' "$TMP/d"; then
      ok "$w: innere Schleife liegt in der aeusseren"
    else no "$w: Schachtelung" "$(grep Schleife "$TMP/d")"; fi
  done
done

# Die zweite Rechnung auf grossem Bestand: der Importbaum der Standardbibliothek
# bringt Hunderte Funktionen mit.
cat > "$TMP/g.lyx" <<'LYX'
import std.string;
import std.math;
fn main(): int64 { PrintLn(IntToStr(Abs64(0 - 3))); return 0; }
LYX
if "$LYXC" --std-path="$ROOT" --target=arm64 -O2 --dump-cfg "$TMP/g.lyx" -o "$TMP/g" > "$TMP/d" 2>&1; then
  nf="$(grep -c '^CFG fn' "$TMP/d")"; ab="$(naiv "$TMP/d")"
  if [ "$nf" -ge 20 ] && [ -z "$ab" ]; then ok "Bibliothek: $nf Funktionen = naiver Fixpunkt"
  else no "Bibliothek gegen Fixpunkt" "$nf Funktionen; $(echo "$ab" | head -5)"; fi
else no "Bibliothek uebersetzt" "$(tail -3 "$TMP/d")"; fi

# --dump-cfg darf das Erzeugnis nicht aendern (x86-64 baut am IR vorbei).
for ziel in x86_64 arm64; do
  "$LYXC" --std-path="$ROOT" --target=$ziel "$TMP/p.lyx" -o "$TMP/a" >/dev/null 2>&1
  "$LYXC" --std-path="$ROOT" --target=$ziel --dump-cfg "$TMP/p.lyx" -o "$TMP/b" > "$TMP/d" 2>&1
  if grep -q '^CFG fn form ' "$TMP/d" && cmp -s "$TMP/a" "$TMP/b"; then ok "$ziel: --dump-cfg laesst das Erzeugnis gleich"
  else no "$ziel: --dump-cfg" "kein Abzug oder Erzeugnis verschieden"; fi
done

echo "---- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
