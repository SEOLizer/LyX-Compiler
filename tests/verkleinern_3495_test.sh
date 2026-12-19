#!/usr/bin/env bash
# tests/verkleinern_3495_test.sh — #3495: tools/verkleinern.sh kuerzt einen
# aufgeblaehten bekannten Fall (100+ Zeilen, Division durch 0 -> rc 136) auf
# unter 15 Zeilen und bleibt beim SELBEN Fehler; dazu Optionen, Eingabe, Gegenproben.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
V="$ROOT/tools/verkleinern.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Der Fall: ein Fehler unter viel Beiwerk.
{ echo 'unit main;'
  for i in 1 2 3 4 5 6 7 8 9 10; do
    printf 'type S%s = struct { a: int64; b: int64; };\nfn h%s(x: int64): int64 {\n  var y: int64 := (x + %s);\n  if (y > 3) {\n    y := (y * 2);\n  }\n  return y;\n}\n' $i $i $i
  done
  echo 'fn teile(a: int64, b: int64): int64 { return (a / b); }'
  echo 'fn main(): int64 {'
  echo '  var nix: int64 := 0;'
  for i in 1 2 3 4 5 6 7 8 9 10; do printf '  var v%s: int64 := (h%s(%s) + 1);\n  PrintInt(v%s);\n' $i $i $i $i; done
  echo '  var i: int64 := 0;'
  echo '  while (i < 3) {'
  echo '    if (i == 2) {'
  echo '      PrintInt(teile((v1 + 7), (nix * v2)));'
  echo '    }'
  echo '    i := (i + 1);'
  echo '  }'
  echo '  return 0;'
  echo '}'
} > "$TMP/gross.lyx"
n=$(wc -l < "$TMP/gross.lyx")
[ "$n" -ge 100 ] && ok "Ausgangsfall hat $n Zeilen" || no "Ausgangsfall nur $n Zeilen"

# rc_von DATEI — uebersetzen und laufen lassen
# Unter "ulimit -c 0" (harte Grenze) darf prlimit nicht anheben.
KERN="prlimit --core=1"; [ "$(ulimit -H -c)" != 0 ] || KERN=
rc_von() { "$LYXC" --std-path="$ROOT" "$1" -o "$TMP/bin" >/dev/null 2>&1 || { echo bau; return; }; $KERN "$TMP/bin" >/dev/null 2>&1; echo $?; }

printf '1\n2\n3\n' > "$TMP/ein"
if bash "$V" -m lauf -s "-O0 -O2" -e "$TMP/ein" -o "$TMP/klein.lyx" "$TMP/gross.lyx" 2>"$TMP/log"; then
  k=$(wc -l < "$TMP/klein.lyx")
  [ "$k" -lt 15 ] && ok "auf $k Zeilen gekuerzt" || { no "noch $k Zeilen"; cat "$TMP/klein.lyx"; }
  [ "$(rc_von "$TMP/klein.lyx")" = 136 ] && ok "Kurzfall zeigt denselben Fehler (rc 136)" || no "Kurzfall: rc $(rc_von "$TMP/klein.lyx")"
  [ ! -s "$TMP/klein.lyx.optionen" ] && ok "unnoetige Optionen gestrichen" || no "Optionen bleiben: $(cat "$TMP/klein.lyx.optionen")"
  [ ! -s "$TMP/klein.lyx.eingabe" ] && ok "unnoetige Eingabe gestrichen" || no "Eingabe bleibt"
else no "Lauf: $(cat "$TMP/log")"; fi

# meldung: es muss DIESE Meldung bleiben, nicht irgendeine.
printf 'unit main;\nfn a(): int64 { return 1; }\nfn main(): int64 {\n  var x: int64 := a();\n  x := gibtsnicht(x);\n  return x;\n}\n' > "$TMP/m.lyx"
if bash "$V" -m meldung -o "$TMP/m.klein" "$TMP/m.lyx" 2>"$TMP/log" && grep -q 'gibtsnicht' "$TMP/m.klein" &&
   [ "$(wc -l < "$TMP/m.klein")" -lt 5 ]; then ok "meldung: Kurzfall behaelt die Meldung"
else no "meldung: $(cat "$TMP/log" "$TMP/m.klein" 2>/dev/null)"; fi

# Eigenes Pruefskript; Optionen und Eingabe, die gebraucht werden, bleiben.
cat > "$TMP/pruef.sh" <<'P'
#!/bin/sh
grep -q MARKE "$1" && grep -qx -- -O2 "$2" && grep -qx 7 "$3"
P
chmod +x "$TMP/pruef.sh"
printf 'eins\nx := (MARKE + 2);\ndrei\nvier\n' > "$TMP/v.lyx"
printf '5\n7\n9\n' > "$TMP/ein"
bash "$V" -p "$TMP/pruef.sh" -s "-O0 -O2" -e "$TMP/ein" -o "$TMP/v.klein" "$TMP/v.lyx" 2>/dev/null
erg="$(cat "$TMP/v.klein" "$TMP/v.klein.optionen" "$TMP/v.klein.eingabe" 2>/dev/null | tr '\n' '|')"
[ "$erg" = 'x := MARKE;|-O2|7|' ] && ok "Pruefskript, Optionen, Eingabe auf das Minimum" || no "Pruefskript: $erg"

# ziele: kuenstlicher "Backendfehler" (arm64 lehnt MARKE ab) -> genau das bleibt.
cat > "$TMP/falsch" <<P
#!/bin/sh
case "\$*" in *--target=arm64*) for a; do case "\$a" in *.lyx) grep -q MARKE "\$a" && { echo "error: MARKE"; exit 1; };; esac; done;; esac
exec "$LYXC" "\$@"
P
chmod +x "$TMP/falsch"
printf 'unit main;\nfn main(): int64 {\n  var x: int64 := 1;\n  var MARKE: int64 := 2;\n  PrintInt(x);\n  return 0;\n}\n' > "$TMP/z.lyx"
if LYXC="$TMP/falsch" bash "$V" -m ziele -o "$TMP/z.klein" "$TMP/z.lyx" 2>"$TMP/log" && grep -q MARKE "$TMP/z.klein" &&
   ! grep -q 'PrintInt' "$TMP/z.klein"; then ok "ziele: dieselben Zellen weichen ab, Beiwerk weg"
else no "ziele: $(cat "$TMP/log" "$TMP/z.klein" 2>/dev/null)"; fi

# Gegenprobe: ein fehlerfreies Programm darf nicht "gekuerzt" werden.
printf 'fn main(): int64 { return 0; }\n' > "$TMP/gut.lyx"
if bash "$V" -m lauf -o "$TMP/gut.klein" "$TMP/gut.lyx" 2>/dev/null || [ -e "$TMP/gut.klein" ]; then
  no "fehlerfreies Programm angenommen"; else ok "fehlerfreies Programm abgelehnt"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
