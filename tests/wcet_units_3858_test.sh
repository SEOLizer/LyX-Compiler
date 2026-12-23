#!/usr/bin/env bash
# tests/wcet_units_3858_test.sh — #3858: @wcet ueber Unit-Grenzen, aus Quelle und
# aus .lyu (ohne Quelle). Beide Seiten: eingehalten laeuft, verletzt/fehlend laut.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

mkdir "$TMP/src" "$TMP/lyu"
cat > "$TMP/src/v.lyx" <<'LYX'
@wcet(3)
pub fn f(): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 3) { s := s + 1; i := i + 1; } return s; }
pub fn frei(): int64 { return 1; }
pub type Q = class { x: int64; @wcet(4) fn B(): int64 { return 4; } };
pub type R = class { x: int64; fn C(): int64 { return 1; } };
pub type I = interface { fn M(): int64; };
@wcet(5)
pub fn dyn(i: I): int64 { return 1; }
LYX
"$LYXC" "$TMP/src/v.lyx" --compile-unit --with-objcode --std-path="$ROOT" -o "$TMP/lyu/v.lyu" >"$TMP/c.log" 2>&1 || { no "lyu bauen"; tail -5 "$TMP/c.log"; }

bau() { # verzeichnis quelltext
    printf 'import v;\n%b\n' "$2" > "$TMP/$1/m.lyx"
    rm -f "$TMP/$1/m"
    "$LYXC" "$TMP/$1/m.lyx" -I "$TMP/$1" --std-path="$ROOT" -o "$TMP/$1/m" >"$TMP/c.log" 2>&1
}
laeuft() { # name verzeichnis rc quelltext
    if ! bau "$2" "$4"; then no "$1: uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; return; fi
    (ulimit -v 4000000; timeout 20 "$TMP/$2/m"); local rc=$?
    if [ $rc = "$3" ]; then ok "$1"; else no "$1: rc=$rc statt $3"; fi
}
weist() { # name verzeichnis meldung quelltext
    if bau "$2" "$4" || [ -e "$TMP/$2/m" ]; then no "$1: angenommen"
    elif grep -q "$3" "$TMP/c.log"; then ok "$1"
    else no "$1: $(grep -m2 -i error "$TMP/c.log")"; fi
}
for q in src lyu; do
    laeuft "$q.frei" $q 3 '@wcet(10)\nfn g(): int64 { return f(); }\nfn main(): int64 { return g(); }'
    weist "$q.frei-verletzt" $q "verletzt" '@wcet(5)\nfn g(): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 2) { s := s + f(); i := i + 1; } return s; }\nfn main(): int64 { return g(); }'
    weist "$q.frei-fehlt" $q "traegt keine Schranke" '@wcet(10)\nfn g(): int64 { return frei(); }\nfn main(): int64 { return g(); }'
    weist "$q.frei-gegen-methode" $q "hat selbst kein @wcet\|traegt keine Schranke" 'type K = class { x: int64; @wcet(1) fn frei(): int64 { return 1; } };\n@wcet(10)\nfn g(): int64 { return frei(); }\nfn main(): int64 { return g(); }'
    laeuft "$q.methode" $q 4 '@wcet(10)\nfn g(o: Q): int64 { return o.B(); }\nfn main(): int64 { var o: Q := new Q(); return g(o); }'
    weist "$q.methode-verletzt" $q "verletzt" '@wcet(5)\nfn g(o: Q): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 2) { s := s + o.B(); i := i + 1; } return s; }\nfn main(): int64 { return 0; }'
    weist "$q.methode-fehlt" $q "importierten Unit" '@wcet(10)\nfn g(o: R): int64 { return o.C(); }\nfn main(): int64 { return 0; }'
done

# verletzte Schranke in der importierten Unit und beim Vorkompilieren
mkdir "$TMP/bad"
printf '@wcet(2)\npub fn f(): int64 { var i: int64 := 0; while (i < 9) { i := i + 1; } return i; }\n' > "$TMP/bad/v.lyx"
weist bad.import bad "verletzt" 'fn main(): int64 { return f(); }'
if "$LYXC" "$TMP/bad/v.lyx" --compile-unit --std-path="$ROOT" -o "$TMP/bad/v.lyu" >"$TMP/c.log" 2>&1 || [ -e "$TMP/bad/v.lyu" ]; then no bad.compile-unit; else ok bad.compile-unit; fi

# Dispatch: eine Klasse der Wurzel ohne Schranke, die die Unit erreichen kann
mkdir "$TMP/disp"
printf 'pub type I = interface { fn M(): int64; };\npub type A = class implements I { @wcet(1) fn M(): int64 { return 1; } };\n@wcet(5)\npub fn ruf(i: I): int64 { return i.M(); }\n' > "$TMP/disp/v.lyx"
weist disp.quelle disp "ohne @wcet\|hat selbst kein @wcet" 'type Z = class implements I { fn M(): int64 { return 2; } };\nfn main(): int64 { return 0; }'
# ... und eine .lyu gibt eine solche Schranke gar nicht erst weiter
mkdir "$TMP/dlyu"
"$LYXC" "$TMP/disp/v.lyx" --compile-unit --with-objcode --std-path="$ROOT" -o "$TMP/dlyu/v.lyu" >"$TMP/c.log" 2>&1 || no "dlyu bauen"
weist disp.lyu dlyu "traegt keine Schranke\|hat selbst kein" '@wcet(10)\nfn g(i: I): int64 { return ruf(i); }\nfn main(): int64 { return 0; }'
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
