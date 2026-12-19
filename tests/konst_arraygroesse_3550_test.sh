#!/usr/bin/env bash
# tests/konst_arraygroesse_3550_test.sh — #3550: Konstante als Arraygroesse.
# Positiv: `int64[M]` und `[M]u8` mit con M := 5 liefern Laenge 5 (Wirkung am
# Programmlauf, Laufzeit-Differenz laeuft in tests/differenz/con_feldgroesse.lyx).
# Negativ: M := 0 ist keine Groesse und MUSS laut mit rc 1 abbrechen, nicht als
# Groesse 0 weiterlaufen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

printf 'unit main;\ncon M: int64 := 5;\nfn main(): int64 { var a: int64[M]; var b: [M]u8; PrintInt(len(a)); PrintStr(" "); PrintInt(len(b)); return 0; }\n' > "$TMP/ok.lyx"
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/ok.lyx" -o "$TMP/ok.bin") >/dev/null 2>&1 &&
   [ "$("$TMP/ok.bin")" = "5 5" ]; then ok "con-Groesse: int64[M] und [M]u8 haben Laenge 5"
else no "con-Groesse: int64[M] und [M]u8 haben Laenge 5"; fi

printf 'unit main;\ncon M: int64 := 0;\nfn main(): int64 { var a: int64[M]; a[0] := 1; return 0; }\n' > "$TMP/null.lyx"
out="$(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/null.lyx" -o "$TMP/null.bin" 2>&1)"; rc=$?
if [ $rc = 1 ] && grep -q "keine positive Konstante" <<<"$out"; then ok "con M := 0 als Groesse: laut abgewiesen"
else no "con M := 0 als Groesse: rc=$rc, Meldung fehlt"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
