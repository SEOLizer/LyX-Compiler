#!/usr/bin/env bash
# tests/cdc_abnahme_3682_test.sh -- #3682: Abnahmematrix des Pilots std.fs (Konzept 11, 18),
# Differenzvergleich legacy/strict und Zufallsprogramme (nie Freigabe, die capcheck oder der Kern widerlegt)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null 2>&1 || { echo "HINWEIS: python3 fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
S=--capability-profile=strict
echo "PROTOKOLL Kernel=$(uname -r) ABI=$(uname -m) Compiler=$("$LYXC" --version 2>/dev/null | head -1) Richtlinie=strict"

(cd "$ROOT" && ulimit -v 8000000 && timeout 300 "$LYXC" src/tools/capcheck/lyxc_capcheck.lyx -I . --std-path="$ROOT" -o "$TMP/capcheck" > "$TMP/log" 2>&1) \
  || { nok "Bau des Pruefers"; exit 1; }
cd "$TMP" || exit 1
mkdir in aus; echo innen > in/a; echo geheim > aus/g
ly() { (ulimit -v 8000000; timeout 120 "$LYXC" "$@" -I . --std-path="$ROOT" > log 2>&1); }
# bau <name> <quelle> [schalter...]
bau() { local n="$1"; printf '%b\n' "$2" > "$n.lyx"; shift 2; rm -f "$n" "$n.json"; ly "$n.lyx" "$@" -o "$n"; }
# null <name>: 0 unbekannte Ziele, 0 verbotene Effekte, 0 unlesbare Aufrufstellen, PASS
null() { python3 -I -c '
import json,sys
c=[o for o in json.load(open(sys.argv[1]))["obligations"] if o["kind"]=="capability"][0]["capability"]
assert c["result"]=="PASS" and c["unknown_targets"]==[] and not set(c["required"])&set(c["forbidden"]) and c["static_check"]["finished_code"]["unreadable"]==0' "$1.json" \
  && ok "$1: 0 unbekannt, 0 verboten" || nok "$1: Bericht"; }
pruefe() { printf '%b' "$2" > p.txt; (ulimit -v 4000000; timeout 60 ./capcheck --artifact "$1" --report "$1.json" --policy p.txt --require-pass > aus.txt 2>&1); }

KOPF="import std.fs;\nimport std.io;\n"
C="@capabilities([fs.read(path: \"$TMP/in\")])\n"
# 1 Lesen im erlaubten Verzeichnis / 2 ausserhalb (dynamischer Pfad)
L="$C$KOPF"'fn main(argc: int64, argv: pchar): int64 { var b: int64 := alloc(64); var p: pchar := peek64(argv as int64 + 8) as pchar; var n: int64 := ReadFile(p, b as pchar, 63); if (n > 0) { PrintStr(b as pchar); return 0; } PrintStrLn("verweigert"c); return 0; }'
if bau lesen "$L" $S --capability-report=lesen.json; then
  null lesen
  [ "$(timeout 30 ./lesen "$TMP/in/a")" = innen ] && ok "Lesen innen" || nok "Lesen innen"
  [ "$(timeout 30 ./lesen "$TMP/aus/g")" = verweigert ] && ok "Lesen ausserhalb zur Laufzeit verweigert" || nok "Lesen ausserhalb"
  pruefe lesen "fs.read $TMP/in\n" && ok "Pruefer nimmt Lesebuild" || nok "Pruefer: $(head -3 aus.txt)"
else nok "bau lesen: $(grep -a 'error\|CDC' log | head -3)"; fi
W2="$C$KOPF"'fn main(): int64 { var b: int64 := alloc(64); return ReadFile("/etc/passwd"c, b as pchar, 63); }'
if bau wl "$W2" $S; then nok "woertlicher Pfad ausserhalb: uebersetzt"; elif grep -aq "CDC003: Pfad ausserhalb" log && [ ! -e wl ]; then ok "woertlicher Pfad ausserhalb: Buildfehler"; else nok "woertlicher Pfad: $(head -5 log)"; fi

# 3 erreichbares WriteFile
W='@forbid([fs.write])\nimport std.fs;\nfn save() { var b: int64 := alloc(8); WriteFile("neu"c, b as pchar, 1); }\nfn main(): int64 { save(); return 0; }'
if bau sw "$W" $S; then nok "erreichbares WriteFile: uebersetzt"
elif grep -aq "CDC001" log && grep -aq -- "-> save" log && [ ! -e sw ]; then ok "erreichbares WriteFile: Buildfehler mit Pfad, kein Artefakt"
else nok "erreichbares WriteFile: $(head -5 log)"; fi

# 4 unbenutztes WriteFile
U="$C"'import std.fs;\nfn save() { var b: int64 := alloc(8); WriteFile("neu"c, b as pchar, 1); }\nfn main(): int64 { var b: int64 := alloc(64); ReadFile("'"$TMP"'/in/a"c, b as pchar, 63); return 0; }'
if bau un "$U" $S --gc-functions --capability-report=un.json; then
  null un
  python3 -I -c '
import json
c=[o for o in json.load(open("un.json"))["obligations"] if o["kind"]=="capability"][0]["capability"]
assert "save" in c["removed_symbols"] and "WriteFile" in c["removed_symbols"] and "fs.write" not in c["required"]
assert not [s for s in c["static_check"]["finished_code"]["sites"] if s["symbol"] in ("save","WriteFile")]' \
    && ok "unbenutztes WriteFile entfernt" || nok "unbenutztes WriteFile im Bericht"
  pruefe un "fs.read $TMP/in\n" && ok "Pruefer: ohne Schreibrecht" || nok "Pruefer: $(head -3 aus.txt)"
else nok "bau unbenutzt: $(grep -a 'error\|CDC' log | head -3)"; fi

# 5 unbekannter Funktionszeiger
if bau fz 'fn h(f: fn(): int64): int64 { return f(); }\nfn main(): int64 { var n: int64 := 4096; return h(n); }' $S; then nok "Funktionszeiger: Freigabe"
elif grep -aq CDC004 log && [ ! -e fz ]; then ok "Funktionszeiger: keine strenge Freigabe"; else nok "Funktionszeiger: $(head -5 log)"; fi

# 6 fehlendes Landlock: Startabbruch
if command -v strace >/dev/null 2>&1 && [ -x lesen ]; then
  timeout 60 strace -f -o st -e trace=landlock_create_ruleset -e inject=landlock_create_ruleset:error=ENOSYS ./lesen "$TMP/in/a" > o 2> e; rc=$?
  if [ $rc = 126 ] && ! grep -q innen o; then ok "ohne Landlock Startabbruch"; else nok "ohne Landlock: rc $rc $(cat o e)"; fi
else echo "OFFEN ohne Landlock: strace fehlt"; fi

# 7 manipuliertes Artefakt
cp lesen man; cp lesen.json man.json; python3 -I -c 'd=bytearray(open("man","rb").read()); d[-1]^=1; open("man","wb").write(d)'
python3 -I "$ROOT/tools/evidence_check.py" man.json man | grep -q '^STALE' && ok "Manipulation: Hash" || nok "Manipulation: evidence_check"
if pruefe man "fs.read $TMP/in\n"; then nok "Manipulation: Freigabe"; else ok "Manipulation: Freigabe verweigert"; fi

# 11.1 Reiner Code, Gruppen, unbekannte Namen, Widerspruch, Rekursion, Generik, Initialisierer
gut() { if bau "$1" "$2" $S --capability-report="$1.json"; then null "$1"; (timeout 30 "./$1" >/dev/null 2>&1) || nok "$1: Lauf rc $?"; else nok "$1: $(grep -a 'error\|CDC' log | head -3)"; fi; }
schlecht() { if bau "$1" "$3" $S; then nok "$1: uebersetzt"; elif grep -aqF -- "$2" log && [ ! -e "$1" ]; then ok "$1"; else nok "$1: $(grep -a 'error\|CDC' log | head -3)"; fi; }
gut rein 'fn main(): int64 { return 0; }'
gut rekursion 'fn f(n: int64): int64 { if (n <= 0) { return 0; } return f(n - 1); }\nfn main(): int64 { return f(9); }'
gut generik 'fn id<T>(x: T): T { return x; }\nfn main(): int64 { return id<int64>(0); }'
schlecht gruppe CDC001 '@forbid([fs.mutate])\nimport std.fs;\nfn main(): int64 { DeleteFile("x"c); return 0; }'
schlecht name CDC '@forbid([fs.gibtsnicht])\nfn main(): int64 { return 0; }'
schlecht widerspruch CDC002 '@capabilities([fs.write])\n@forbid([fs.write])\nfn main(): int64 { return 0; }'
schlecht init CDC 'import std.fs;\nfn z(): int64 { var b: int64 := alloc(8); return WriteFile("x"c, b as pchar, 1); }\nvar g: int64 := z();\nfn main(): int64 { return 0; }'
schlecht asm UNPROVEN 'fn main(): int64 {\n  asm { "nop" }\n  return 0;\n}'
schlecht ffi UNPROVEN '@cap(system.ffi) extern fn getpid(): int64 link "libc.so.6";\nfn main(): int64 { getpid(); return 0; }'

# 11.3 Schreiben, Erstellen, Loeschen und Netz ohne Recht; Thread erbt den Filter (cdc_laufzeit_3678)
schlecht netz CDC 'import std.net.socket;\nfn main(): int64 { var fd: int64 := sys_socket(2, 1, 0); return 0; }'
schlecht erstellen CDC003 'fn main(): int64 { var fd: int64 := open("neu"c, 65, 420); return 0; }'
schlecht loeschen CDC003 'import std.fs;\nfn main(): int64 { DeleteFile("in/a"c); return 0; }'

# Differenzvergleich: erlaubte Eingaben, gleiches Verhalten ohne und mit strict
D='@capabilities([fs.read, fs.write, fs.create, fs.delete, fs.meta])\n'"$KOPF"'fn main(): int64 { var b: int64 := alloc(64); WriteFile("d.txt"c, "abc"c, 3); AppendFile("d.txt"c, "def"c, 3); var n: int64 := ReadFile("d.txt"c, b as pchar, 63); PrintStr(b as pchar); PrintInt(n); PrintInt(FileSize("d.txt"c)); if (FileExists("d.txt"c)) { PrintStr("da"c); } DeleteFile("d.txt"c); if (!FileExists("d.txt"c)) { PrintStrLn("weg"c); } return 0; }'
if bau d_alt "$D" && { a="$(timeout 30 ./d_alt)"; ra=$?; bau d_neu "$D" $S --capability-report=d_neu.json; }; then
  n="$(timeout 30 ./d_neu)"; rn=$?
  if [ "$a$ra" = "$n$rn" ] && [ -n "$a" ]; then ok "Differenz legacy/strict: gleich ($a)"; else nok "Differenz: '$a'/$ra gegen '$n'/$rn"; fi
else nok "Differenz: $(grep -a 'error\|CDC' log | head -3)"; fi

# Zufallsprogramme (fester Keim): jede Freigabe haelt Pruefer und Kern stand
python3 -I - <<'PY'
import random
ops = [("", "PrintStr(\"x\"c);"),
       ("fs.read", "ReadFile(\"in/a\"c, b as pchar, 7);"),
       ("fs.write", "var h%d: int64 := open(\"in/a\"c, 1, 0); close(h%d);"),
       ("fs.delete", "DeleteFile(\"gibtsnicht\"c);"),
       ("system.time", "var t%d: int64 := clock_gettime(0, b);"),
       ("fp", "var n%d: int64 := 4096; var f%d: fn(): int64 := n%d; f%d();")]
for k in range(12):
    r = random.Random(3682 + k)
    nimm = [r.choice(ops) for _ in range(r.randint(1, 4))]
    rechte = sorted({x for x, _ in nimm if x not in ("", "fp") and r.random() < 0.8})
    stmts = " ".join(s.replace("%d", str(i)) for i, (_, s) in enumerate(nimm))
    kopf = "@capabilities([%s])\n" % ", ".join(rechte) if rechte else ""
    open("z%d.lyx" % k, "w").write(kopf + "import std.fs;\nimport std.io;\nfn g(): int64 { return 0; }\nfn main(): int64 { var b: int64 := alloc(64); %s return 0; }\n" % stmts)
PY
frei=0; ab=0
for k in $(seq 0 11); do
  if ly z$k.lyx $S --capability-report=z$k.json -o z$k; then
    frei=$((frei+1))
    : > p.txt
    python3 -I -c '
import json,sys
c=[o for o in json.load(open(sys.argv[1]))["obligations"] if o["kind"]=="capability"][0]["capability"]
print("\n".join(c["declared"] or ["system.exit"]))' z$k.json > p.txt
    (ulimit -v 4000000; timeout 60 ./capcheck --artifact z$k --report z$k.json --policy p.txt --require-pass > aus.txt 2>&1) || nok "Zufall z$k: Pruefer: $(head -3 aus.txt) | $(cat z$k.lyx)"
    timeout 30 ./z$k > /dev/null 2>&1; rc=$?
    [ $rc -lt 126 ] || nok "Zufall z$k: Lauf rc $rc | $(cat z$k.lyx)"
  else
    ab=$((ab+1))
    grep -aq "CDC0\|UNPROVEN" log || nok "Zufall z$k: Abbruch ohne CDC-Meldung: $(grep -a error log | head -3)"
  fi
done
if [ $frei -gt 0 ] && [ $ab -gt 0 ]; then ok "Zufallsprogramme: $frei freigegeben und bestaetigt, $ab abgewiesen"; else nok "Zufall: $frei frei, $ab abgewiesen -- Erzeuger deckt nicht beide Wege"; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
