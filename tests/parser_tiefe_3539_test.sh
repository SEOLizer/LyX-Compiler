#!/bin/bash
# #3539: Sehr tiefe Eingaben ließen lyxc mit SIGSEGV (Stacküberlauf) abstürzen:
# 600000 verschachtelte Bloecke, 600000 else-if-Glieder, 1000000 Indexglieder.
# Die Ketten wachsen im Parser, in sema und in codegen rekursiv mit. Jetzt gibt
# es eine feste Grenze je Konstrukt (500, wie die Klammern in ParseExprPrec),
# und der Ueberschuss wird laut gemeldet statt abzustürzen.
#
# Gemessen wird die WIRKUNG: rc 1 mit der Meldung (vor dem Fix rc 139, Signal).
# Der Überlauf fällt nur ohne ASLR reproduzierbar aus, darum setarch -R.
# Gegenproben: 499 Ebenen, 499 else-if-Glieder und ein Indexglied laufen
# unveraendert und liefern ihren Wert.

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# rep TEXT N: TEXT N-mal ausgeben.
rep() { printf "%0.s$1" $(seq 1 "$2"); }

# abweisen NAME MELDUNG: Quelle von stdin; rc 1 und die Meldung erwartet.
abweisen() {
  local name="$1" meldung="$2"
  cat > "$TMP/$name.lyx"
  # setarch -R: ohne ASLR fällt der Überlauf reproduzierbar aus (#3539).
  setarch -R $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1
  local rc=$?
  if [ "$rc" = 1 ] && grep -q "$meldung" "$TMP/$name.log"; then
    ok "$name: abgewiesen, rc 1"
  else
    no "$name: rc=$rc (erwartet 1 mit '$meldung'; 139 = Stacküberlauf)"
  fi
}

# lauf NAME ERWARTET: Quelle von stdin, uebersetzen, Rueckgabewert pruefen.
lauf() {
  local name="$1" erwartet="$2"
  cat > "$TMP/$name.lyx"
  if ! $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1; then
    no "$name: uebersetzt nicht: $(head -1 "$TMP/$name.log")"
    return
  fi
  "$TMP/$name"; local rc=$?
  if [ "$rc" = "$erwartet" ]; then ok "$name: Rueckgabewert $rc"
  else no "$name: Rueckgabewert $rc statt $erwartet"; fi
}

{ printf 'fn main(): int64 {\n'; rep '{' 600000; rep '}' 600000; printf '\n return 0; }\n'; } > "$TMP/q1"
abweisen bloecke_600000 "Blockverschachtelung zu tief" < "$TMP/q1"

{ printf 'fn main(): int64 { var x: int64 := 2;\n if (x == 1) {}'; rep ' else if (x == 1) {}' 600000; printf '\n return 0; }\n'; } > "$TMP/q2"
abweisen elseif_600000 "else-if-Kette zu lang" < "$TMP/q2"

{ printf 'fn main(): int64 {\n var a: int64[1];\n var x: int64 := a'; rep '[0]' 1000000; printf ';\n return 0; }\n'; } > "$TMP/q3"
abweisen index_1000000 "Indexkette zu lang" < "$TMP/q3"

{ printf 'fn main(): int64 {\n'; rep '{' 499; rep '}' 499; printf '\n return 3; }\n'; } > "$TMP/q4"
lauf gegen_bloecke_499 3 < "$TMP/q4"

{ printf 'fn main(): int64 { var x: int64 := 2;\n if (x == 1) {}'; rep ' else if (x == 1) {}' 499; printf ' else { x := 3; }\n return x; }\n'; } > "$TMP/q5"
lauf gegen_elseif_499 3 < "$TMP/q5"

{ printf 'fn main(): int64 { var a: int64[1]; a[0] := 4; var x: int64 := a'; rep '[0]' 1; printf ';\n return x; }\n'; } > "$TMP/q6"
lauf gegen_index_1 4 < "$TMP/q6"

echo "parser_tiefe_3539: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
