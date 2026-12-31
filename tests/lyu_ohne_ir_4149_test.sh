#!/usr/bin/env bash
# tests/lyu_ohne_ir_4149_test.sh -- #4149: Unit nur als .lyu ohne IR fuers Ziel.
# arm64 darf nicht still mit 1 enden, sondern nennt Unit und Abhilfe (#1982).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle u a.lyx <<'LYX'
unit a;
pub fn f(x: int64): int64 { return x + 1; }
LYX
quelle u m.lyx <<'LYX'
import a;
fn main(): int64 { return f(41); }
LYX
mkdir "$TMP/b"; cp "$TMP/u/m.lyx" "$TMP/b/"
bau --compile-unit "$TMP/u/a.lyx" -o "$TMP/b/a.lyu" || no "compile-unit"
if (cd "$TMP/b" && bau --target=arm64 -I. m.lyx -o m); then no "arm64 baut aus x86-.lyu"
elif grep -q 'keinen IR-Abschnitt' "$TMP/log" && grep -q 'unbekannter Name im Aufruf: f' "$TMP/log"; then echo "PASS Meldung"
else no "ohne Meldung: $(tail -3 "$TMP/log")"; fi
ende
