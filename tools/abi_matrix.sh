#!/usr/bin/env bash
# tools/abi_matrix.sh — ABI-Matrix gegen eine unabhaengige C-Gegenstelle (#3505).
#
# Erzeugt aus einem festen Startwert Signaturen (0..20 Parameter, Ganzzahl und
# f32/f64 gemischt, Structs, Tupel), dazu Lyx- und C-Code. Die GERUFENE Seite
# prueft jeden Parameter einzeln gegen die Erwartung des Erzeugers und meldet
# Position, Typ, erwartet, bekommen.
#
#   abi_matrix.sh [-z "x86 arm64 riscv win64"] [-w "wege"] [-n zusatzsignaturen]
#                 [-s startwert] [-m maxparameter]
#
# Wege:  lyx-c   Lyx ruft C (extern fn)
#        c-cb    C ruft Lyx ueber einen Funktionszeiger
#        c-so    C ruft Lyx ueber --shared/@export (dlopen)
#        direkt zeiger methode modul rekursion   Lyx ruft Lyx
#        struct  Struct als Parameter (lyx-c, c-cb, c-so, direkt)
#        tupel   Tupelrueckgabe (Lyx ruft Lyx; C kennt keine Tupel)
# Lyx-C-Wege tragen ein Recht, das eine fremde Gegenseite zulaesst.
#
# Ergebnisklassen je Zelle: OK, ABWEICHUNG, FEHLER (Uebersetzung/Absturz),
# BEKANNT (Liste bekannt() unten), NICHT GETRAGEN (laute Ablehnung),
# NICHT GEMESSEN (Werkzeug fehlt). rc 1 bei ABWEICHUNG/FEHLER, rc 2 wenn
# nichts gemessen wurde.
#
# ABI_GEGENPROBE=tausch|schieb verdirbt NUR die C-Seite (zwei Parameter
# vertauscht bzw. ein zusaetzlicher vorn) — das Werkzeug muss das melden.
set -u
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"

ZIELE="x86 arm64 riscv win64"
WEGE="lyx-c c-cb c-so direkt zeiger methode modul rekursion struct tupel"
ZUSATZ=0; SAAT=3505; MAXP=20
while getopts z:w:n:s:m: o; do
  case $o in z) ZIELE=$OPTARG;; w) WEGE=$OPTARG;; n) ZUSATZ=$OPTARG;; s) SAAT=$OPTARG;; m) MAXP=$OPTARG;;
    *) sed -n 2,30p "$0"; exit 2;; esac
done
GP="${ABI_GEGENPROBE:-}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# Bekannte Abweichungen: Zelle UND Fehlerbild muessen passen, damit ein neuer
# Defekt in derselben Zelle nicht darunter verschwindet. $3 ist die erste
# falsche Stelle ("pos=2 typ=f32 erwartet=9 bekam=0") oder die Absturzmeldung.
# Uebersetzungsfehler und eine nicht bauende C-Seite sind NIE bekannt. In der
# Gegenprobe gilt keine Zeile. Behobenen Defekt streichen: der Volllauf meldet
# die Zeile als ungenutzt (TAGS).
bekannt() { # "ziel weg signatur" klasse detail
  [ -z "$GP" ] || return 1
  local z=$1 d=$3 absturz=0 feld=0 gleit=0
  # rc=139 SIGSEGV; wine meldet die Zugriffsverletzung als rc=5
  [[ $2 == FEHLER && ( $d == "Absturz/kein Ende (rc=139)"* || ( $z == "win64 "* && $d == "Absturz/kein Ende (rc=5)"* ) ) ]] && absturz=1
  [[ $2 == FEHLER && $absturz = 0 ]] && return 1
  [[ $d =~ ^pos=([0-9]+|ret)\.f[0-9] ]] && feld=1
  [[ $d =~ ^pos=([0-9]+|ret)\ typ=f(32|64) ]] && gleit=1
  [[ $z == *f32* || $z == *f64* ]] || { [ $absturz = 1 ] && [[ $z == *" c-cb "* && $z != "win64 "* ]] && return 1; }
  case "$z" in
    # win64: ein Funktionszeiger erwartet seine Argumente in SysV-Registern
    "win64 c-cb "*) echo "#3554-win64-callback" ;;
    # Lyx-Funktionszeiger an C: f32/f64 kommen nicht nach C-ABI an
    *" c-cb "*) [ $((gleit|absturz)) = 1 ] && echo "#3552-callback-float" ;;
    # extern fn uebergibt ein Struct nach Wert als Zeiger
    *" struct-lyx-c "*) [ $((feld|absturz)) = 1 ] && echo "#3551-ffi-struct" ;;
    # Struct-Callbacks sind durchweg kaputt und verschieben auch die Skalare
    # daneben: hier gibt es kein engeres Fehlerbild.
    *" struct-c-cb "*) echo "#3553-callback-struct" ;;
    # arm64/riscv nehmen Struct-Exporte an (x86 weist sie ab, #2124)
    "arm64 struct-c-so "*|"riscv struct-c-so "*) { [ $((feld|absturz)) = 1 ] || [[ $d == *";pos=ret.f"* ]]; } && echo "#3555-shared-struct" ;;
    # Vorgabewerte einer importierten Funktion mit mehr als sechs Argumenten:
    # zwei Fehlerbilder (alles verschoben bzw. erst hinten falsch)
    "x86 modul-vorgabe "*|"win64 modul-vorgabe "*)
      case $d in "pos=0 "*) echo "#3556-modul-vorgabe-verschoben" ;;
        "pos="[0-9]" "*|"pos="1[0-9]" "*) [[ $d =~ ^pos=([0-9]+) ]] && [ ${BASH_REMATCH[1]} -ge 6 ] && echo "#3557-modul-vorgabe-hinten" ;;
        *) return 1 ;; esac ;;
    # LP64: uint32 gehoert vorzeichenerweitert ins Register. erwartet==bekam,
    # weil gcc sich auf die Erweiterung verlaesst und nur der Vergleich kippt.
    # #3558: lyx-c ist behoben (Parameter sign-erweitert); c-so-Rueckgabe offen.
    "riscv c-so uint32 "*)
      [[ $d =~ typ=uint32\ erwartet=([0-9]+)\ bekam=([0-9]+) ]] && [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[2]}" ] && echo "#3558-riscv-uint32" ;;
    *) return 1 ;;
  esac
}
# Zeile : Ziele : Weg — fuer die Meldung ungenutzter Zeilen
TAGS=("#3554-win64-callback:win64:c-cb" "#3552-callback-float:x86 arm64 riscv:c-cb"
  "#3551-ffi-struct:x86 arm64 riscv win64:struct" "#3553-callback-struct:x86 arm64 riscv win64:struct"
  "#3555-shared-struct:arm64 riscv:struct" "#3556-modul-vorgabe-verschoben:x86 win64:modul"
  "#3557-modul-vorgabe-hinten:x86 win64:modul" "#3558-riscv-uint32:riscv:c-so")

# ── Erzeuger ──────────────────────────────────────────────────────────────
rnd() { Z=$(( (Z * 1103515245 + 12345) & 0x7fffffff )); R=$(( (Z >> 16) % $1 )); }
SKALAR=(int8 int16 int32 int64 uint8 uint16 uint32 uint64 f32 f64)
STRUKTEN=(S8 S16 SDI SDD SFF S32)
declare -A FELDER=([S8]="int32 int32" [S16]="int64 int64" [SDI]="f64 int64" [SDD]="f64 f64" [SFF]="f32 f32" [S32]="int64 int64 int64 int64")
declare -A CTYP=([int8]="signed char" [int16]=short [int32]=int [int64]="long long" [uint8]="unsigned char" [uint16]="unsigned short" [uint32]="unsigned int" [uint64]="unsigned long long" [f32]=float [f64]=double)
for s in "${STRUKTEN[@]}"; do CTYP[$s]=$s; done

# SIG[id]="ret p0 p1 ..."
declare -a SIG=()
declare -a S_SKALAR=() S_STRUKT=() S_TUPEL=()
neu() { SIG+=("$1"); NEU=$(( ${#SIG[@]} - 1 )); }
erzeuge_signaturen() {
  Z=$(( SAAT & 0x7fffffff ))
  local n i t r
  for ((n=0; n<=MAXP; n++)); do
    rnd 10; t=${SKALAR[R]}
    for ((i=0; i<n; i++)); do rnd 10; t+=" ${SKALAR[R]}"; done
    neu "$t"; S_SKALAR+=($NEU)
  done
  # reine Reihen an den Registergrenzen: Zufall trifft sie nicht sicher
  for t in int64 f64 f32 int8; do
    for n in 7 9 17; do
      [ $n -le $MAXP ] || continue
      r=$t; for ((i=0; i<n; i++)); do r+=" $t"; done; neu "$r"; S_SKALAR+=($NEU)
    done
  done
  for ((n=0; n<ZUSATZ; n++)); do
    rnd 10; t=${SKALAR[R]}; rnd $((MAXP+1)); r=$R
    for ((i=0; i<r; i++)); do rnd 10; t+=" ${SKALAR[R]}"; done
    neu "$t"; S_SKALAR+=($NEU)
  done
  # Structs: allein, hinter Skalaren (Register fast voll), als Rueckgabe
  for t in "${STRUKTEN[@]}"; do
    neu "int64 $t"; S_STRUKT+=($NEU)
    neu "int64 int64 int64 int64 int64 int64 int64 $t int64 f64"; S_STRUKT+=($NEU)
    neu "$t int64"; S_STRUKT+=($NEU)
  done
  for t in "int8 f32" "uint32 f64" "f64 f64" "int64 uint8" "f32 int16"; do neu "($t) int64 f64"; done
}

# zerlege id: RET, P[]
zerlege() {
  local s=${SIG[$1]}
  if [[ $s == \(* ]]; then RET="${s%%)*})"; s=${s#*) }; P=($s)
  else P=($s); RET=${P[0]}; P=("${P[@]:1}"); fi
}

# wert typ index -> V (Literal, das Lyx und C gleich lesen), K (Vergleichszahl)
wert() {
  local i=$2
  case $1 in
    int8) K=$((-100-i));; int16) K=$((-1000-i));; int32) K=$((-100000-i));; int64) K=$((-10000000000-i));;
    uint8) K=$((200+i));; uint16) K=$((60000+i));; uint32) K=$((4000000000+i));; uint64) K=$((1000000000000+i));;
    f32) K=$((4*i+1)); V="$i.25"; return;; f64) K=$((4*i+3)); V="$i.75"; return;;
  esac
  if [ $K -lt 0 ]; then V="(0 - $((-K)))"; else V=$K; fi
}
cwert() { case $1 in f32) V+=f;; f64) ;; int*|uint*) V=${V/#(0 - /(0LL - }; [[ $V == \(* ]] || V+=LL;; esac; }

# Blaetter eines Parameters: "pfad typ index"
blaetter() { # name typ i
  local f j=0
  if [ -n "${FELDER[$2]:-}" ]; then
    for f in ${FELDER[$2]}; do echo "$1.f$j $f $(($3*4+j))"; j=$((j+1)); done
  else echo "$1 $2 $3"; fi
}

lyx_pruefung() { # name typ i posname
  local pf ty ix
  while read -r pf ty ix; do
    wert $ty $ix
    local x=$pf; [[ $ty == f* ]] && x="(($pf as f64) * 4.0) as int64"
    local k=$K; [ $k -lt 0 ] && k="(0 - $((-k)))"
    echo "  var g_${pf//./_}: int64 := $x;"
    echo "  if (g_${pf//./_} != $k) { Print(\"F pos=$4${pf#$1} typ=$ty erwartet=$K bekam=\"); PrintInt(g_${pf//./_}); PrintLn(\"\"); }"
  done < <(blaetter "$1" "$2" "$3")
}
c_pruefung() { # name typ i posname
  local pf ty ix
  while read -r pf ty ix; do
    wert $ty $ix
    local x="(long long)($pf)"; [[ $ty == f* ]] && x="(long long)($pf * 4)"
    echo "  if ($x != ${K}LL) melde(\"pos=$4${pf#$1} typ=$ty\", ${K}LL, $x);"
  done < <(blaetter "$1" "$2" "$3")
}
# Argument im Aufrufer: Skalar -> Literal, Struct -> vorbereitete Variable aN
lyx_argumente() { # setzt PRE und ARGS
  local i t f j fs; PRE=""; ARGS=""
  for i in "${!P[@]}"; do
    t=${P[i]}
    if [ -n "${FELDER[$t]:-}" ]; then
      PRE+="  var a$i: $t;"$'\n'; j=0
      for f in ${FELDER[$t]}; do wert $f $((i*4+j)); PRE+="  a$i.f$j := $V;"$'\n'; j=$((j+1)); done
      ARGS+="${ARGS:+, }a$i"
    else wert $t $i; ARGS+="${ARGS:+, }$V"; fi
  done
}
lyx_ret() { # "return ..." in der gerufenen Funktion
  local f j=0
  if [[ $RET == \(* ]]; then
    local t=${RET//[(),]/ } a b; read -r a b <<<"$t"
    wert $a 21; local va=$V; wert $b 22; echo "  return ($va, $V);"
  elif [ -n "${FELDER[$RET]:-}" ]; then
    echo "  var r: $RET;"
    for f in ${FELDER[$RET]}; do wert $f $((84+j)); echo "  r.f$j := $V;"; j=$((j+1)); done
    echo "  return r;"
  else wert $RET 21; echo "  return $V;"; fi
}
lyx_retpruefung() { # ausdruck
  if [[ $RET == \(* ]]; then
    local t=${RET//[(),]/ } a b; read -r a b <<<"$t"
    echo "  var t0, t1 := $1;"
    lyx_pruefung t0 $a 21 ret.0; lyx_pruefung t1 $b 22 ret.1
  else
    echo "  var r: $RET := $1;"
    lyx_pruefung r $RET 21 ret
  fi
}

params() { # praefix -> "p0: T, p1: T"
  local i s=""
  for i in "${!P[@]}"; do s+="${s:+, }p$i: ${P[i]}"; done
  echo "$s"
}
typen() { local s; s="${P[*]:-}"; echo "${s// /, }"; }
rtyp() { [[ $RET == \(* ]] && { local t=${RET//[()]/}; echo "(${t/ /, })"; } || echo "$RET"; }
lyx_rumpf() { local i; for i in "${!P[@]}"; do lyx_pruefung p$i ${P[i]} $i $i; done; lyx_ret; }

lyx_kopf() {
  echo "import std.io;"
  local s f j
  for s in "${STRUKTEN[@]}"; do
    printf 'type %s = struct { ' "$s"; j=0
    for f in ${FELDER[$s]}; do printf 'f%d: %s; ' $j $f; j=$((j+1)); done
    echo "};"
  done
}

# ── C-Seite (freistehend: kein libc, damit auch PE ohne MinGW) ────────────
c_kopf() {
  echo "#ifdef _WIN32"; echo "#define API __declspec(dllexport)"; echo "int _fltused = 0;"
  echo "#else"; echo "#define API"; echo "#endif"
  local s f j
  for s in "${STRUKTEN[@]}"; do
    printf 'typedef struct { '; j=0
    for f in ${FELDER[$s]}; do printf '%s f%d; ' "${CTYP[$f]}" $j; j=$((j+1)); done
    echo "} $s;"
  done
  cat <<'EOF'
static const char *m_text[256]; static long long m_soll[256], m_ist[256]; static int m_n;
static void melde(const char *t, long long soll, long long ist) {
  if (m_n < 256) { m_text[m_n] = t; m_soll[m_n] = soll; m_ist[m_n] = ist; m_n++; }
}
API long long abi_n(void) { return m_n; }
API const char *abi_text(long long i) { return m_text[i]; }
API long long abi_soll(long long i) { return m_soll[i]; }
API long long abi_ist(long long i) { return m_ist[i]; }
API void abi_leer(void) { m_n = 0; }
EOF
}

c_funktion() { # id ziel : c<id> (gerufen) und d<id> (ruft Lyx)
  local id=$1 ziel=$2 i j t f s=""
  zerlege $id
  local -a dekl=("${!P[@]}")
  if [ "$GP" = tausch ]; then
    # ersten und ersten TYPVERSCHIEDENEN spaeteren Parameter vertauschen
    for i in "${!P[@]}"; do
      if [ "${P[i]}" != "${P[0]}" ]; then dekl[0]=$i; dekl[i]=0; break; fi
    done
  fi
  [ "$GP" = schieb ] && [ ${#P[@]} -gt 0 ] && s="long long extra"
  for i in "${dekl[@]:-}"; do [ -n "$i" ] && s+="${s:+, }${CTYP[${P[i]}]} p$i"; done
  echo "API ${CTYP[$RET]} c$id(${s:-void}) {"
  for i in "${!P[@]}"; do c_pruefung p$i ${P[i]} $i $i; done
  if [ -n "${FELDER[$RET]:-}" ]; then
    echo "  $RET r;"; j=0
    for f in ${FELDER[$RET]}; do wert $f $((84+j)); cwert $f; echo "  r.f$j = $V;"; j=$((j+1)); done
    echo "  return r;"
  else wert $RET 21; cwert $RET; echo "  return $V;"; fi
  echo "}"

  # d<id>: C ruft den Funktionszeiger. Schmale Ganzzahlen auf x86/arm64/win64
  # als long long mit Muell oben (laut ABI erlaubt); riscv verlangt die
  # Erweiterung durch den Aufrufer, dort exakte Typen.
  local typ="" arg="" pre=""
  for i in "${dekl[@]:-}"; do
    [ -n "$i" ] || continue
    t=${P[i]}
    if [ -n "${FELDER[$t]:-}" ]; then
      pre+="  $t a$i;"$'\n'; j=0
      for f in ${FELDER[$t]}; do wert $f $((i*4+j)); cwert $f; pre+="  a$i.f$j = $V;"$'\n'; j=$((j+1)); done
      typ+="${typ:+, }$t"; arg+="${arg:+, }a$i"; continue
    fi
    wert $t $i; cwert $t
    case "$ziel:$t" in
      riscv:*) typ+="${typ:+, }${CTYP[$t]}"; arg+="${arg:+, }$V" ;;
      *:int8|*:uint8) typ+="${typ:+, }long long"; arg+="${arg:+, }(long long)(0x5A5A5A5A5A5A5A00ULL | (unsigned char)($V))" ;;
      *:int16|*:uint16) typ+="${typ:+, }long long"; arg+="${arg:+, }(long long)(0x5A5A5A5A5A5A0000ULL | (unsigned short)($V))" ;;
      *:int32|*:uint32) typ+="${typ:+, }long long"; arg+="${arg:+, }(long long)(0x5A5A5A5A00000000ULL | (unsigned int)($V))" ;;
      *) typ+="${typ:+, }${CTYP[$t]}"; arg+="${arg:+, }$V" ;;
    esac
  done
  if [ "$GP" = schieb ] && [ ${#P[@]} -gt 0 ]; then typ="long long, $typ"; arg="7LL, $arg"; fi
  echo "API void d$id(void *f) {"
  printf '%s' "$pre"
  echo "  ${CTYP[$RET]} (*g)(${typ:-void}) = (${CTYP[$RET]} (*)(${typ:-void}))f;"
  echo "  ${CTYP[$RET]} r = g($arg);"
  c_pruefung r $RET 21 ret
  echo "}"
}

# ── Lyx-Programm je (weg, Signaturliste) ──────────────────────────────────
# lyx_programm ziel weg id... -> $W/t.lyx (+ u/m.lyx, abi.c, host.c)
lyx_programm() {
  local ziel=$1 weg=$2; shift 2
  local id lib="./libabi.so" main="" kopf="" mod=""
  [ $ziel = win64 ] && lib="libabi.dll"
  local ex="@cap(system.ffi)"$'\n'"extern fn"
  for id in "$@"; do
    zerlege $id
    local ps; ps="$(params)"
    local ct=${weg#struct-}; [ "$ct" = tupel ] && ct=direkt
    case $ct in
      lyx-c)
        kopf+="$ex c$id($ps): $RET link \"$lib\";"$'\n'
        lyx_argumente
        main+="fn z$id() {"$'\n'"$PRE$(lyx_retpruefung "c$id($ARGS)")"$'\n'"}"$'\n' ;;
      c-cb)
        kopf+="fn k$id($ps): $(rtyp) {"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n'
        kopf+="$ex d$id(f: fn($(typen)): $RET) link \"$lib\";"$'\n'
        main+="fn z$id() { d$id(k$id); }"$'\n' ;;
      c-so)
        kopf+="@export"$'\n'"fn e$id($ps): $(rtyp) {"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n' ;;
      direkt|zeiger)
        kopf+="fn k$id($ps): $(rtyp) {"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n'
        lyx_argumente
        if [ $ct = zeiger ]; then
          main+="fn z$id() {"$'\n'"$PRE  var fz: fn($(typen)): $(rtyp) := k$id;"$'\n'"$(lyx_retpruefung "fz($ARGS)")"$'\n'"}"$'\n'
        else main+="fn z$id() {"$'\n'"$PRE$(lyx_retpruefung "k$id($ARGS)")"$'\n'"}"$'\n'; fi ;;
      methode)
        kopf+="type K$id = class {"$'\n'"  marke: int64;"$'\n'"  fn m($ps): $(rtyp) {"$'\n'
        kopf+="  if (self.marke != 4711) { PrintLn(\"F pos=self typ=K erwartet=4711 bekam=anderes\"); }"$'\n'"$(lyx_rumpf)"$'\n'"  }"$'\n'"};"$'\n'
        lyx_argumente
        main+="fn z$id() {"$'\n'"  var o: K$id := new K$id();"$'\n'"  o.marke := 4711;"$'\n'"$PRE$(lyx_retpruefung "o.m($ARGS)")"$'\n'"}"$'\n' ;;
      modul)
        mod+="pub fn k$id($ps): $(rtyp) {"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n'
        lyx_argumente
        main+="fn z$id() {"$'\n'"$PRE$(lyx_retpruefung "k$id($ARGS)")"$'\n'"}"$'\n'
        # Vorgabewerte ueber die Modulgrenze (nur die letzten zwei)
        local n=${#P[@]}
        if [ $n -ge 2 ]; then
          local v="" i
          for i in "${!P[@]}"; do
            v+="${v:+, }p$i: ${P[i]}"
            if [ $i -ge $((n-2)) ]; then wert ${P[i]} $i; v+=" = $V"; fi
          done
          mod+="pub fn v$id($v): $(rtyp) {"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n'
          local kurz="$ARGS"; kurz="${kurz%, *}"; kurz="${kurz%, *}"; [ $n -eq 2 ] && kurz=""
          main+="fn y$id() {"$'\n'"$PRE$(lyx_retpruefung "v$id($kurz)")"$'\n'"}"$'\n'
        fi ;;
      rekursion)
        local nach="" i
        for i in "${!P[@]}"; do nach+=", p$i"; done
        kopf+="fn k$id(tiefe: int64${ps:+, $ps}): $(rtyp) {"$'\n'"  if (tiefe > 0) { var u: $RET := k$id(tiefe - 1$nach); }"$'\n'"$(lyx_rumpf)"$'\n'"}"$'\n'
        lyx_argumente
        main+="fn z$id() {"$'\n'"$PRE$(lyx_retpruefung "k$id(2${ARGS:+, $ARGS})")"$'\n'"}"$'\n' ;;
    esac
  done
  local ffi=""
  case ${weg#struct-} in lyx-c|c-cb)
    ffi="$ex abi_n(): int64 link \"$lib\";
$ex abi_text(i: int64): pchar link \"$lib\";
$ex abi_soll(i: int64): int64 link \"$lib\";
$ex abi_ist(i: int64): int64 link \"$lib\";
$ex abi_leer() link \"$lib\";
fn lies() {
  var i: int64 := 0;
  while (i < abi_n()) {
    Print(\"F \"); PrintStr(abi_text(i)); Print(\" erwartet=\"); PrintInt(abi_soll(i));
    Print(\" bekam=\"); PrintInt(abi_ist(i)); PrintLn(\"\");
    i := i + 1;
  }
  abi_leer();
}" ;;
  esac
  {
    lyx_kopf
    [ -n "$mod" ] && echo "import u.m;"
    echo "$ffi"
    printf '%s' "$kopf"; printf '%s' "$main"
    if [ "${weg#struct-}" != c-so ]; then
      echo "fn main(): int64 {"
      for id in "$@"; do
        echo "  PrintLn(\"S $id\"); z$id();"
        [ -n "$ffi" ] && echo "  lies();"
        if grep -q "fn y$id()" <<<"$main"; then echo "  PrintLn(\"S v$id\"); y$id();"; fi
      done
      echo '  PrintLn("ENDE"); return 0;'
      echo "}"
    fi
  } > "$W/t.lyx"
  if [ -n "$mod" ]; then mkdir -p "$W/u"; { echo "unit u.m;"; lyx_kopf; printf '%s' "$mod"; } > "$W/u/m.lyx"; fi
  case ${weg#struct-} in lyx-c|c-cb|c-so) { c_kopf; for id in "$@"; do c_funktion $id $ziel; done; } > "$W/abi.c" ;; esac
  if [ "${weg#struct-}" = c-so ]; then
    {
      echo '#include <dlfcn.h>'; echo '#include <stdio.h>'
      for id in "$@"; do echo "void d$id(void *);"; done
      cat <<'EOF'
long long abi_n(void); const char *abi_text(long long); long long abi_soll(long long), abi_ist(long long); void abi_leer(void);
int main(void) {
  setvbuf(stdout, 0, _IONBF, 0);
  void *h = dlopen("./liblyx.so", RTLD_NOW);
  if (!h) { puts(dlerror()); return 1; }
  void *f;
EOF
      for id in "$@"; do
        echo "  puts(\"S $id\"); f = dlsym(h, \"e$id\"); if (!f) return 3; d$id(f);"
        echo "  for (long long i = 0; i < abi_n(); i++) printf(\"F %s erwartet=%lld bekam=%lld\\n\", abi_text(i), abi_soll(i), abi_ist(i)); abi_leer();"
      done
      echo '  puts("ENDE"); return 0; }'
    } > "$W/host.c"
  fi
}

# ── Ziele ────────────────────────────────────────────────────────────────
ziel_werkzeug() { # setzt CC LAUF FLAG, oder FEHLT
  CC=""; LAUF=""; FLAG=""; FEHLT=""; CFEHLT=""
  case $1 in
    x86)   CC=gcc ;;
    arm64) CC=aarch64-linux-gnu-gcc; FLAG=--target=arm64; LAUF="${QEMU_ARM64:+$QEMU_ARM64 -L /usr/aarch64-linux-gnu}"
           [ -n "$LAUF" ] || FEHLT="qemu-aarch64" ;;
    riscv) CC=riscv64-linux-gnu-gcc; FLAG=--target=riscv64; LAUF="${QEMU_RISCV64:+$QEMU_RISCV64 -L /usr/riscv64-linux-gnu}"
           [ -n "$LAUF" ] || FEHLT="qemu-riscv64" ;;
    win64) FLAG=--target=win64; CC="$(command -v clang || command -v clang-21 || command -v clang-20 || command -v clang-19 || command -v clang-18)"
           WINLD="$(command -v lld-link || true)"
           if [ -z "$WINLD" ] && command -v rustc >/dev/null; then # rustup bringt lld mit
             WINLD="$(ls "$(rustc --print sysroot)"/lib/rustlib/*/bin/gcc-ld/lld-link 2>/dev/null | head -1)"
           fi
           LAUF="$(command -v wine64 || command -v wine)"
           [ -n "$CC" ] && [ -n "$WINLD" ] && [ -n "$LAUF" ] || FEHLT="clang, lld-link oder wine" ;;
    *) echo "unbekanntes Ziel $1" >&2; exit 2 ;;
  esac
  command -v "$CC" >/dev/null || CFEHLT="$CC"
  [ "$1" != win64 ] || CFEHLT=""
}

baue() { # ziel weg -> rc; Meldung in $W/log
  local ziel=$1 w=${2#struct-}
  cd "$W" || return 1
  case $w in
    lyx-c|c-cb)
      if [ $ziel = win64 ]; then
        "$CC" --target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -O1 -w -c abi.c -o abi.obj >log 2>&1 &&
          $WINLD /dll /noentry /nodefaultlib /out:libabi.dll abi.obj >>log 2>&1 || return 9
      else "$CC" -shared -fPIC -O1 -w abi.c -o libabi.so >log 2>&1 || return 9; fi ;;
    c-so)
      "$CC" -O1 -w abi.c host.c -o host -ldl >log 2>&1 || return 9
      timeout 300 "$LYXC" $FLAG --std-path="$ROOT" --shared t.lyx -o liblyx.so >log 2>&1; return ;;
  esac
  local o=t; [ $ziel = win64 ] && o=t.exe
  timeout 300 "$LYXC" $FLAG --std-path="$ROOT" t.lyx -o $o >log 2>&1
}

starte() { # ziel weg -> Ausgabe in $W/aus, rc
  cd "$W" || return 1
  if [ "${2#struct-}" = c-so ]; then timeout 120 $LAUF ./host >aus 2>&1
  elif [ $1 = win64 ]; then WINEDEBUG=-all WINEDLLOVERRIDES=winedbg.exe=d timeout 100 $LAUF t.exe >aus 2>/dev/null; local rc=$?; sed -i 's/\r$//' aus; return $rc
  else timeout 120 $LAUF ./t >aus 2>&1; fi
}

declare -A ANZ=() TREFFER=()
zaehle() { ANZ["$1 $2"]=$(( ${ANZ["$1 $2"]:-0} + 1 )); }
befund() { # ziel weg id klasse text
  local key="$1 $2 ${SIG[$3]}" k
  if k="$(bekannt "$key" "$4" "$5")" && [ -n "$k" ]; then zaehle $1 BEKANNT; TREFFER[$k]=$(( ${TREFFER[$k]:-0} + 1 )); echo "BEKANNT $k $1 $2 sig=$3: $5"; return; fi
  zaehle $1 $4
  echo "$4 $1 $2 sig=$3 [${SIG[$3]}]: $5"
}

urteil() { # ziel weg id marke
  local f c
  f="$(awk -v s="$4" '$1=="S"{an=($2==s); next} $1=="F" && an' "$W/aus")"
  [ -n "$f" ] || { zaehle $1 OK; return; }
  c=$(echo "$f" | wc -l)
  local max=4; [ -n "$GP" ] && max=99
  befund $1 $2 $3 ABWEICHUNG "$(echo "$f" | head -$max | sed 's/^F //' | tr '\n' ';')$([ $c -gt $max ] && echo " (+$((c-max)) weitere)")"
}

# Uebersetzt und faehrt eine Liste; geht das Buendel nicht, wird halbiert, bis
# die schuldige Signatur allein steht — eine Ablehnung verdeckt sonst alle.
pruefe() { # ziel weg id...
  local ziel=$1 weg=$2; shift 2
  local -a ids=("$@")
  local n=${#ids[@]} rc brc id
  [ $n -gt 0 ] || return 0
  W="$(mktemp -d -p "$TMP")"
  lyx_programm $ziel $weg "${ids[@]}"
  ( baue $ziel $weg ); brc=$?
  rc=99; [ $brc = 0 ] && { { ( starte $ziel $weg ); } 2>/dev/null; rc=$?; }
  if [ $brc = 0 ] && [ $rc = 0 ] && grep -q '^ENDE' "$W/aus"; then
    local f
    for id in "${ids[@]}"; do
      urteil $ziel $weg $id $id
      grep -qx "S v$id" "$W/aus" && urteil $ziel $weg-vorgabe $id v$id
    done
  elif [ $n -gt 1 ]; then
    rm -rf "$W"
    pruefe $ziel $weg "${ids[@]:0:n/2}"
    pruefe $ziel $weg "${ids[@]:n/2}"
    return
  else
    id=${ids[0]}
    local m
    if [ $brc = 9 ]; then befund $ziel $weg $id FEHLER "C-Gegenstelle baut nicht: $(grep -m1 error "$W/log")"
    elif [ $brc != 0 ]; then
      m="$(grep -m1 -iE 'error|lyxc:' "$W/log")"
      if grep -qiE 'nicht umgesetzt|nicht unterst|ab dem neunten|nicht getragen|not supported' <<<"$m"; then
        zaehle $ziel "NICHT_GETRAGEN"; echo "NICHT GETRAGEN $ziel $weg sig=$id [${SIG[$id]}]: $m"
      else befund $ziel $weg $id FEHLER "uebersetzt nicht (rc=$brc): $m"; fi
    else befund $ziel $weg $id FEHLER "Absturz/kein Ende (rc=$rc): $(grep -E '^F ' "$W/aus" | head -2 | tr '\n' ';')"; fi
  fi
  rm -rf "$W"
}

erzeuge_signaturen
mapfile -t S_TUPEL < <(for i in "${!SIG[@]}"; do [[ ${SIG[i]} == \(* ]] && echo $i; done)
echo "ABI-Matrix: startwert=$SAAT signaturen=${#SIG[@]} (skalar ${#S_SKALAR[@]}, struct ${#S_STRUKT[@]}, tupel ${#S_TUPEL[@]}) ziele=[$ZIELE]${GP:+ GEGENPROBE=$GP}"

for ziel in $ZIELE; do
  echo "=== $ziel$([ $ziel = win64 ] && echo ' (Windows-x64-ABI, unter wine)')"
  ziel_werkzeug $ziel
  if [ -n "$FEHLT" ]; then echo "NICHT GEMESSEN $ziel: $FEHLT fehlt"; zaehle $ziel NICHT_GEMESSEN; continue; fi
  for weg in $WEGE; do
    if [ -n "$CFEHLT" ] && [[ $weg == lyx-c || $weg == c-cb || $weg == c-so ]]; then
      echo "NICHT GEMESSEN $ziel $weg: $CFEHLT fehlt"; zaehle $ziel NICHT_GEMESSEN; continue
    fi
    if [ $ziel = win64 ] && [ $weg = c-so ]; then
      echo "NICHT GETRAGEN win64 c-so: --shared erzeugt fuer win64 keine DLL"; zaehle $ziel NICHT_GETRAGEN; continue
    fi
    case $weg in
      struct) for w in lyx-c c-cb c-so direkt; do
                [ $ziel = win64 ] && [ $w = c-so ] && continue
                if [ -n "$CFEHLT" ] && [ $w != direkt ]; then
                  echo "NICHT GEMESSEN $ziel struct-$w: $CFEHLT fehlt"; zaehle $ziel NICHT_GEMESSEN; continue
                fi
                pruefe $ziel struct-$w "${S_STRUKT[@]}"; done ;;
      tupel) pruefe $ziel tupel "${S_TUPEL[@]}"
             echo "NICHT GETRAGEN $ziel tupel x C: C kennt keine Tupelrueckgabe" ;;
      lyx-c|c-cb|c-so|direkt|zeiger|methode|modul|rekursion) pruefe $ziel $weg "${S_SKALAR[@]}" ;;
      *) echo "unbekannter Weg $weg" >&2; exit 2 ;;
    esac
  done
done

echo "=== Zusammenfassung (Zellen = Signatur x Weg)"
schlecht=0; ok=0
for ziel in $ZIELE; do
  z="$ziel:"
  for k in OK ABWEICHUNG FEHLER BEKANNT NICHT_GETRAGEN NICHT_GEMESSEN; do z+=" $k=${ANZ["$ziel $k"]:-0}"; done
  echo "$z"
  schlecht=$(( schlecht + ${ANZ["$ziel ABWEICHUNG"]:-0} + ${ANZ["$ziel FEHLER"]:-0} ))
  ok=$(( ok + ${ANZ["$ziel OK"]:-0} + ${ANZ["$ziel BEKANNT"]:-0} ))
done
for t in "${TAGS[@]}"; do
  IFS=: read -r tag zz w <<<"$t"
  hit=${TREFFER[$tag]:-0}; lief=0
  for z in $zz; do [[ " $ZIELE " == *" $z "* && ${ANZ["$z OK"]:-0} -gt 0 ]] && lief=1; done
  [ $lief = 1 ] && [[ " $WEGE " == *" $w "* ]] || continue
  if [ $hit -gt 0 ]; then echo "bekannt $tag: $hit Zellen"
  elif [ $MAXP -ge 20 ]; then echo "UNGENUTZT $tag — Defekt behoben? Zeile in bekannt() streichen"; fi
done
[ $schlecht -eq 0 ] || exit 1
[ $ok -gt 0 ] || exit 2
exit 0
