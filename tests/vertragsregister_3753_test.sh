#!/usr/bin/env bash
# tests/vertragsregister_3753_test.sh -- #3753: ein Register fuer alle
# Vertragsattribute (src/frontend/vertraege.lyx): je Attribut Positiv- und
# Negativfall je Zielart, Doppelung ist ein Fehler.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { printf '%s\n' "$1" > "$TMP/c.lyx"; "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" ${2:-} > "$TMP/log" 2>&1; }

MAIN='fn main(): int64 { return 0; }'
prog() { # zielart attribut
  case "$1" in
    fn)     echo "$2 fn f(x: int64): int64 { return x; }"$'\n'"$MAIN" ;;
    methode) echo "type K = class { x: int64; $2 fn f(y: int64): int64 { return y; } };"$'\n'"$MAIN" ;;
    nested) echo "fn main(): int64 { $2 fn f(x: int64): int64 { return x; } return 0; }" ;;
    extern) echo "$2 extern fn getpid(x: int64): int64 link \"libc.so.6\";"$'\n'"$MAIN" ;;
    klasse) echo "$2 type K = class { x: int64; };"$'\n'"$MAIN" ;;
    struct) echo "$2 type S = struct { x: int64; };"$'\n'"$MAIN" ;;
    var)    echo "$2 var g: int64 := 1;"$'\n'"$MAIN" ;;
    alias)  echo "$2 type T = int64;"$'\n'"$MAIN" ;;
    feld)   echo "type K = class { $2 x: int64; };"$'\n'"$MAIN" ;;
    konst)  echo "$2 con C: int64 := 1;"$'\n'"$MAIN" ;;
    import) echo "$2 import std.io;"$'\n'"$MAIN" ;;
    unit)   printf '%s unit c;\n%s\n' "$2" "$MAIN" ;;
  esac
}

# attribut | Schreibweise | erlaubte Zielarten (unabhaengig vom Register notiert)
TABELLE='stack_limit|@stack_limit(4096)|fn nested
wcet|@wcet(100)|fn methode nested
performance|@performance(max_stack: 64)|fn methode nested
no_heap|@no_heap|fn methode nested
no_network|@no_network|fn methode nested
verified|@verified("lyx.effekte@1")|fn methode
flight_crit|@flight_crit|fn methode nested
integrity|@integrity(mode: software_lockstep)|fn methode nested
critical|@critical|fn methode
dal|@dal(C)|fn
capabilities|@capabilities([system.exit])|fn methode extern klasse unit import
uses_caller_cap|@uses_caller_cap([system.exit])|fn methode
export|@export|fn
cap|@cap(system.exit)|extern
jni|@jni(class="t.K", method="a")|fn
lifecycle|@lifecycle(x)|fn
operation|@operation(id: "a.b", version: "1.0.0")|fn
energy|@energy(3)|fn nested
accuracy|@numeric(mode: precision, bits: 53) @accuracy(abs: 1.0)|fn
numeric|@numeric(mode: precision, bits: 53)|fn
confidential|@confidential|struct alias
no_log|@no_log|struct alias
local_only|@local_only|struct alias
flow_sink|@flow_sink(kind: "log", data: [0])|fn methode extern
declassify|@declassify(policy: "a.b")|fn
personal_data|@personal_data|struct alias
storage|@storage(eu_only)|struct alias
retention|@retention(days: 30)|struct alias
purpose|@purpose("invoice")|struct alias
portable|@portable(["linux-x86_64"])|fn methode
preserve_behaviour|@preserve_behaviour("v1")|fn methode'

# Jedes Vertragsattribut des Registers braucht eine Zeile: ein neues ohne
# Faelle macht den Test rot.
for n in $(grep -o '^con VT_ATTRS: pchar := "[^"]*' "$ROOT/src/frontend/vertraege.lyx" | sed 's/.*"//' | tr ';' '\n' | awk '$4 == 1 {print $1}'); do
  grep -q "^$n|" <<< "$TABELLE" && ok || no "$n" "Vertragsattribut ohne Positiv-/Negativfall in TABELLE"
done

while IFS='|' read -r name attr ziele; do
  for z in fn methode nested extern klasse struct var alias feld konst import unit; do
    lauf "$(prog "$z" "$attr")"; rc=$?
    case " $ziele " in
      *" $z "*)
        if grep -qE 'gilt nur fuer|unbekanntes Attribut|geschachtelten Funktion|Parse error' "$TMP/log"; then no "$name an $z (erlaubt)" "$(grep -m1 -E 'gilt nur|unbekannt' "$TMP/log")"; else ok; fi ;;
      *)
        if [ "$rc" != 0 ] && grep -qE 'gilt nur fuer|unbekanntes Attribut|geschachtelten Funktion|nur an einer freien Funktion|gilt nur an einer FUNKTION|gilt nur fuer Funktionen|link-Klausel|LYX-IFC-002' "$TMP/log"; then ok; else no "$name an $z (verboten)" "rc=$rc $(grep -m1 -i error "$TMP/log")"; fi ;;
    esac
  done
  # Doppelung an derselben Deklaration; reine Marken ohne Wert sind harmlos doppelt
  case "$name" in critical|flight_crit|energy) continue ;; esac   # energy: zweimal = zwei Bereichsvorgaben
  lauf "$(prog "${ziele%% *}" "$attr $attr")"; rc=$?
  if [ "$rc" != 0 ] && grep -qE "steht doppelt|zweites @" "$TMP/log"; then ok; else no "$name doppelt" "rc=$rc"; fi
done <<< "$TABELLE"

# Die Codes je Familie
lauf "$(prog fn '@capabilities([fs.read]) @capabilities([system.exit])')"
grep -q 'CDC005: @capabilities steht doppelt' "$TMP/log" && ok || no "CDC005" "$(grep -m1 error "$TMP/log")"
lauf "$(prog fn '@stack_limit(512) @stack_limit(64)')"
grep -q 'LYX-EVID-001: @stack_limit steht doppelt' "$TMP/log" && ok || no "EVID-001" "$(grep -m1 error "$TMP/log")"
# auch ueber `pub` hinweg
lauf "$(printf '@wcet(5) pub @wcet(9) fn f(): int64 { return 1; }\n%s' "$MAIN")"
grep -q 'LYX-EVID-001: @wcet steht doppelt' "$TMP/log" && ok || no "doppelt ueber pub" "$(grep -m1 error "$TMP/log")"
# ein Attribut je Deklaration bleibt erlaubt (zwei Funktionen, je eines)
lauf "$(printf '@stack_limit(4096) fn f(): int64 { return 1; }\n@stack_limit(4096) fn g(): int64 { return 1; }\nfn main(): int64 { return f() + g(); }')"
[ $? = 0 ] && ok || no "je Deklaration eines" "$(grep -m1 error "$TMP/log")"

# unbekannter Vertrag bleibt ein Fehler, auch optimiert; die Liste kommt aus dem Register
for o in "" "-O2"; do
  lauf "$(prog fn '@stack_limt(64)')" "$o"
  [ $? != 0 ] && grep -q 'unbekanntes Attribut' "$TMP/log" && ok || no "unbekannt $o" "angenommen"
done
grep -q '@performance' "$TMP/log" && grep -q '@must_use' "$TMP/log" && ok || no "Hilfetext aus Register" "Namen fehlen"
for n in forbid local_only safety_guard; do
  lauf "$(prog fn "@$n")"; [ $? != 0 ] && ok || no "@$n" "nicht durchgesetzt, also abweisen"
done

# Typregeln (min/max) aus dem Register: Rand gilt, eins darueber/darunter nicht.
# Die Zahlen stehen hier unabhaengig vom Register.
bereich() { # name deklaration min max
  for v in "$3" "$4"; do lauf "@$1($v) $2"$'\n'"$MAIN"; if grep -qE 'must be|muss|expected' "$TMP/log"; then no "$1 $v gueltig" "$(grep -m1 error "$TMP/log")"; else ok; fi; done
  for v in $(($3 - 1)) $(($4 + 1)); do [ "$v" -lt 0 ] && continue
    lauf "@$1($v) $2"$'\n'"$MAIN"; if [ $? != 0 ] && grep -qiE 'must be|muss|expected' "$TMP/log"; then ok; else no "$1 $v ungueltig" "rc=0"; fi; done
}
bereich energy 'fn f(): int64 { return 1; }' 1 5
bereich stack_limit 'fn f(): int64 { return 1; }' 1 16777215
bereich wcet 'fn f(): int64 { return 1; }' 1 16777215
bereich align 'var g: int64[4];' 1 4096

# die Bereichsvorgabe mit `;` bleibt
lauf "$(printf '@energy(3);\nvar g: int64 := 1;\n%s' "$MAIN")"
[ $? = 0 ] && ok || no "@energy(N); als Vorgabe" "$(grep -m1 error "$TMP/log")"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
