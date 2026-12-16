#!/usr/bin/env bash
# tests/lokal_gegen_import_3256_test.sh — #3256: eine lokale `fn` mit dem Namen
# einer `pub fn` einer importierten Unit wurde still uebersetzt; ob lokal oder
# importiert lief, hing vom Rumpf ab (einbettbarer Rumpf `return 42` gewann,
# `return GetTimeNs(..)` verlor gegen std.time.Now).
#
# Jetzt meldet sema die Kollision (wie bei zwei Importen, #1028). Gemessen
# werden BEIDE Seiten: beide Rumpfformen werden abgewiesen (Nachweis am Exit-Code
# und an der Meldung), und die zulaessigen Wege laufen und binden richtig: Import
# mit Alias (`import ... as e;`, die lokale gewinnt, `e.Wert()` bindet die Unit),
# und ein anderer Name.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
cp "$ROOT/tests/data/ns/eins.lyx" "$TMP/"   # exportiert pub fn Wert(): 11

bau() { printf '%s\n' "$1" > "$TMP/p.lyx"; rm -f "$TMP/p"; (cd "$TMP" && "$LYXC" --std-path="$ROOT" p.lyx -o p) > "$TMP/log" 2>&1; }
abgewiesen() { # name, quelltext
  if bau "$2"; then no "$1" "uebersetzt, haette abgewiesen werden muessen"
  elif grep -q "importierten pub-Funktion 'Wert'" "$TMP/log"; then ok "$1"
  else no "$1" "abgewiesen, aber ohne die Meldung: $(grep -i error "$TMP/log" | head -1)"; fi
}
lauf() { # name, erwartet, quelltext
  if ! bau "$3"; then no "$1" "uebersetzt nicht: $(grep -i error "$TMP/log" | head -1)"; return; fi
  got="$(cd "$TMP" && timeout 10 ./p 2>&1 | tr '\n' ' ')"
  if [ "$got" = "$2 " ]; then ok "$1"; else no "$1" "erwartet '$2', bekam '$got'"; fi
}

abgewiesen "Rumpf mit Aufruf (fruehere Variante A)" 'import std.io;
import eins;
fn Wert(): int64 { return Summe(1, 2); }
fn main(): int64 { PrintIntLn(Wert()); return 0; }'

abgewiesen "Rumpf return 42 (fruehere Variante C)" 'import std.io;
import eins;
fn Wert(): int64 { return 42; }
fn main(): int64 { PrintIntLn(Wert()); return 0; }'

lauf "Alias: lokale gewinnt, e.Wert() bindet die Unit" "33 11" 'import std.io;
import eins as e;
fn Wert(): int64 { return 33; }
fn main(): int64 { PrintIntLn(Wert()); PrintIntLn(e.Wert()); return 0; }'

lauf "anderer Name: Unit ruft unveraendert" "11" 'import std.io;
import eins;
fn Lokal(): int64 { return 33; }
fn main(): int64 { PrintIntLn(Wert()); return 0; }'

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
