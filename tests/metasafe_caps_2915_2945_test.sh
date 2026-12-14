#!/usr/bin/env bash
# #2915 — .meta_safe traegt den Codeoffset; #2945 — ungenutzte @capabilities.
#
# Beide Befunde sind Fehlalarm- bzw. Schweige-Fehler an Safety-Mitteln:
# MetaSafeVerify las den Dateioffset als Konstante 176, waehrend der Schreiber
# ihn seit #2144 dynamisch bekommt; @capabilities meldete eine zu weite
# Erklaerung gar nicht. Geprueft wird beidseitig und am ERZEUGNIS.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0 2>/dev/null || true   # der SIGSYS-Fall unten wuerde sonst einen Kernabzug schreiben
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

echo "=== #2915: code_file_off im .meta_safe-Kopf ==="

cat > "$TMP/ms.lyx" <<'EOF'
unit main;
import std.io;
import std.meta_safe;
fn main(): int64 {
  PrintStr("v="c); PrintLn(IntToStr(MetaSafeFormatVersion()));
  PrintStr("d="c); PrintLn(IntToStr(MetaSafeVerify()));
  PrintStr("m="c); PrintLn(IntToStr(MetaSafeVerifyMemory()));
  return 0;
}
EOF
if "$LYXC" --std-path="$ROOT" "$TMP/ms.lyx" --meta-safe -o "$TMP/ms" >/dev/null 2>&1; then
  ok "--meta-safe uebersetzt"
else
  no "--meta-safe uebersetzt" "Uebersetzung fehlgeschlagen"
fi

aus="$("$TMP/ms" 2>&1)"
case "$aus" in *"v=3"*) ok "Kopf traegt Format 3" ;; *) no "Kopf traegt Format 3" "$aus" ;; esac
case "$aus" in *"d=0"*) ok "heiles Erzeugnis: Datei heil, Offset aus dem Kopf" ;; *) no "heiles Erzeugnis" "$aus" ;; esac
case "$aus" in *"m=0"*) ok "heiles Erzeugnis: geladener Code heil (#1879 unberuehrt)" ;; *) no "geladener Code heil" "$aus" ;; esac

# Die Kennung steht im Erzeugnis, und das Feld traegt den Offset, den der
# ELF-Schreiber gemeldet hat — nicht die alte Konstante als Zufallstreffer.
soll="$(python3 -I -c "
import struct,sys
d=open('$TMP/ms','rb').read(); i=d.find(b'METASAF3')
print(-1 if i<0 else struct.unpack_from('<Q',d,i+56)[0])")"
if [ "$soll" = "-1" ]; then no "METASAF3 im Erzeugnis" "Kennung fehlt"
else ok "METASAF3 im Erzeugnis, code_file_off=$soll"; fi

va="$(python3 -I -c "
import struct
d=open('$TMP/ms','rb').read(); i=d.find(b'METASAF3')
print(struct.unpack_from('<Q',d,i+24)[0] & 0xfff)")"
if [ "$soll" = "$va" ]; then ok "code_file_off deckt sich mit code_start_va ($va)"
else no "code_file_off deckt sich mit code_start_va" "off=$soll va-unten=$va"; fi

# DIE Aussage: die Zahl wird BENUTZT. Wird sie verfaelscht, prueft der Leser
# andere Bytes und muss -1 melden. Ohne diese Probe waere der Test auch von
# einem Leser erfuellt, der das Feld ignoriert und weiter 176 annimmt.
cp "$TMP/ms" "$TMP/ms_falsch"
python3 -I -c "
import struct
p='$TMP/ms_falsch'
d=bytearray(open(p,'rb').read()); i=d.find(b'METASAF3')
struct.pack_into('<Q',d,i+56,232)
open(p,'wb').write(d)"
chmod +x "$TMP/ms_falsch"
aus2="$("$TMP/ms_falsch" 2>&1)"
case "$aus2" in *"d=-1"*) ok "verfaelschter code_file_off wird bemerkt (die Zahl wird benutzt)" ;;
                      *) no "verfaelschter code_file_off wird bemerkt" "$aus2" ;; esac

# Rueckfall fuer alte Erzeugnisse: ein v2-Kopf kennt das Feld nicht. Die Datei
# wird weiter geprueft (Offset 176 angenommen), die Annahme steht aber im
# Rueckgabewert — 1 statt 0 — statt still zu gelten.
cp "$TMP/ms" "$TMP/ms_alt"
python3 -I -c "
p='$TMP/ms_alt'
d=bytearray(open(p,'rb').read()); i=d.find(b'METASAF3')
d[i+7]=50
open(p,'wb').write(d)"
chmod +x "$TMP/ms_alt"
aus3="$("$TMP/ms_alt" 2>&1)"
case "$aus3" in *"v=2"*) ok "alter Kopf wird weiter als Format 2 gelesen" ;; *) no "alter Kopf als Format 2" "$aus3" ;; esac
case "$aus3" in *"d=1"*) ok "Format 2: Datei heil, Offset ANGENOMMEN (1 statt 0)" ;; *) no "Format 2: Rueckfall ausgewiesen" "$aus3" ;; esac
case "$aus3" in *"m=0"*) ok "Format 2: Speicherpruefung unveraendert" ;; *) no "Format 2: Speicherpruefung" "$aus3" ;; esac

# Gegenprobe: eine wirklich veraenderte Codeseite muss weiter auffallen —
# sonst waere "d=0" nur die Abwesenheit einer Pruefung.
cp "$TMP/ms" "$TMP/ms_kaputt"
python3 -I -c "
p='$TMP/ms_kaputt'
d=bytearray(open(p,'rb').read())
d[0x2000]=d[0x2000]^0xFF
open(p,'wb').write(d)"
chmod +x "$TMP/ms_kaputt"
aus4="$("$TMP/ms_kaputt" 2>&1)"
case "$aus4" in *"d=-1"*) ok "veraenderte Codeseite wird weiter erkannt" ;; *) no "veraenderte Codeseite" "$aus4" ;; esac

echo "=== #2945: erklaerte, aber nicht gebrauchte Capabilities ==="

uebersetze() { # datei, ziel
  rm -f "$2"
  "$LYXC" --std-path="$ROOT" "$1" -o "$2" > "$TMP/ub.log" 2>&1
  UBRC=$?
}
# Schweigen zaehlt nur, wenn ueberhaupt uebersetzt wurde: eine gescheiterte
# Uebersetzung meldet ebenfalls null Warnungen und wuerde jeden Schweige-Test
# still gruen faerben.
erzeugt() { [ -f "$1" ] && [ "$UBRC" = "0" ]; }
regeln() { grep -oE "seccomp \(SECCOMP_RET_[A-Z_]+, [0-9]+ Regeln\)" "$TMP/ub.log" | grep -oE "[0-9]+ Regeln" | grep -oE "[0-9]+"; }
meldungen() { grep -c "warning: Capability" "$TMP/ub.log"; }

# Der Fall aus dem Issue: derselbe Rumpf, zwei Erklaerungen.
cat > "$TMP/eng.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit])
fn main(): int64 { PrintLn(1); return 0; }
EOF
cat > "$TMP/weit.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit, fs.read])
fn main(): int64 { PrintLn(1); return 0; }
EOF
uebersetze "$TMP/eng.lyx" "$TMP/eng";   r_eng="$(regeln)";  m_eng="$(meldungen)"
uebersetze "$TMP/weit.lyx" "$TMP/weit"; r_weit="$(regeln)"; m_weit="$(meldungen)"

# Die Regelzahl am Erzeugnis, nicht nur der Meldungstext: ohne sie waere der
# Test auch von einer Meldung erfuellt, die den Preis nicht kennt.
if [ -n "$r_eng" ] && [ -n "$r_weit" ] && [ "$r_weit" -gt "$r_eng" ]; then
  ok "das zusaetzliche Recht kostet Regeln ($r_eng -> $r_weit)"
else
  no "das zusaetzliche Recht kostet Regeln" "eng=$r_eng weit=$r_weit"
fi

if [ "$m_eng" = "0" ]; then ok "knappe Erklaerung meldet nichts"
else no "knappe Erklaerung meldet nichts" "$m_eng Meldung(en)"; fi

if [ "$m_weit" -ge 1 ]; then ok "ungenutztes fs.read wird gemeldet"
else no "ungenutztes fs.read wird gemeldet" "keine Meldung bei $r_weit Regeln"; fi

# Die Meldung muss den PREIS beziffern, und zwar die gemessene Differenz.
diff=$((r_weit - r_eng))
uebersetze "$TMP/weit.lyx" "$TMP/weit"
if grep -q "waechst dadurch um $diff Regeln" "$TMP/ub.log"; then
  ok "die Meldung nennt die gemessene Regeldifferenz ($diff)"
else
  no "die Meldung nennt die gemessene Regeldifferenz" "erwartet $diff, Meldung: $(grep -o 'waechst dadurch um [0-9]* Regeln' "$TMP/ub.log" | head -1)"
fi

# DIE Gegenseite (#1823 hat gezeigt, warum): ein tatsaechlich gebrauchtes Recht
# darf NICHT gemeldet werden. Ohne diese Haelfte waere der Test auch von einer
# Meldung erfuellt, die bei jedem Recht kommt.
cat > "$TMP/genutzt.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit, fs.read])
fn main(): int64 {
  var d: int64 := FileReadAll("/etc/hostname"c);
  PrintLn(FileSize("/etc/hostname"c));
  return 0;
}
EOF
uebersetze "$TMP/genutzt.lyx" "$TMP/genutzt"
if [ "$(meldungen)" = "0" ]; then ok "gebrauchtes fs.read wird NICHT gemeldet"
else no "gebrauchtes fs.read wird NICHT gemeldet" "$(grep 'warning: Capability' "$TMP/ub.log" | head -1)"; fi

# Und die Wirkung dahinter: das Recht ist nicht Zierde. Ohne die Erklaerung
# stirbt dasselbe Programm am Filter (SIGSYS). Erst damit ist belegt, dass
# "gebraucht" hier nicht geraten ist.
cat > "$TMP/ohne.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit])
fn main(): int64 {
  PrintLn(FileSize("/etc/hostname"c));
  var d: int64 := FileReadAll("/etc/hostname"c);
  PrintLn(42);
  return 0;
}
EOF
uebersetze "$TMP/ohne.lyx" "$TMP/ohne"
if [ -f "$TMP/ohne" ]; then
  timeout 60 "$TMP/ohne" >/dev/null 2>&1; rc=$?
  if [ "$rc" -ge 128 ]; then ok "ohne fs.read toetet der Filter den Zugriff (rc=$rc)"
  else no "ohne fs.read toetet der Filter den Zugriff" "rc=$rc"; fi
else
  no "ohne fs.read: Uebersetzung" "$(grep -i error "$TMP/ub.log" | head -1)"
fi

# Schweigen, wo es nicht entscheidbar ist: fremder Code bringt seine Syscalls
# nicht in dieses Erzeugnis mit.
cat > "$TMP/ffi.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit, fs.read])
extern fn getpid(): int64 link "libc.so.6";
fn main(): int64 { PrintLn(1); return 0; }
EOF
uebersetze "$TMP/ffi.lyx" "$TMP/ffi"
if ! erzeugt "$TMP/ffi"; then
  no "mit extern fn: Uebersetzung gelingt" "$(grep -m1 -iE 'error|Parse' "$TMP/ub.log")"
elif [ "$(meldungen)" = "0" ]; then
  ok "mit extern fn schweigt die Pruefung (nicht entscheidbar)"
else
  no "mit extern fn schweigt die Pruefung" "$(grep 'warning: Capability' "$TMP/ub.log" | head -1)"
fi

# #2945 Punkt 3: der Audit-Block muss die Zahl zeigen. Ohne sie ist
# "+ fs.read" nicht von "+ fs.read, nie ausgeuebt" zu unterscheiden -- genau
# das war der Vorwurf im Issue.
uebersetze "$TMP/weit.lyx" "$TMP/weit"
zeile="$(grep -E "^\s*\+ fs\.read" "$TMP/ub.log" | head -1)"
case "$zeile" in
  *"0 von "*"UNGENUTZT"*) ok "Audit-Block: ungenutztes Recht traegt die Zahl 0 und den Vermerk" ;;
  *) no "Audit-Block: ungenutztes Recht traegt die Zahl" "${zeile:-keine Zeile fuer fs.read}" ;;
esac

uebersetze "$TMP/genutzt.lyx" "$TMP/genutzt"
zeile2="$(grep -E "^\s*\+ fs\.read" "$TMP/ub.log" | head -1)"
# Die Gegenseite: dieselbe Zeile muss beim gebrauchten Recht eine Zahl > 0
# tragen UND den Vermerk NICHT. Ein Test nur auf "UNGENUTZT fehlt" waere auch
# von einer Zeile ohne jede Zahl erfuellt.
zahl="$(printf '%s' "$zeile2" | grep -oE "\(([0-9]+) von" | grep -oE "[0-9]+")"
if [ -n "$zahl" ] && [ "$zahl" -gt 0 ]; then
  case "$zeile2" in
    *UNGENUTZT*) no "Audit-Block: gebrauchtes Recht ohne Vermerk" "$zeile2" ;;
    *) ok "Audit-Block: gebrauchtes Recht traegt $zahl ausgeuebte Syscalls, ohne Vermerk" ;;
  esac
else
  no "Audit-Block: gebrauchtes Recht traegt eine Zahl > 0" "${zeile2:-keine Zeile fuer fs.read}"
fi

# Ein Recht, das allein gar keinen Syscall freigibt, darf nicht als
# "0 von 0" und damit faelschlich wie "ungenutzt" dastehen.
zeile3="$(grep -E "^\s*\+ system\.exit" "$TMP/ub.log" | head -1)"
case "$zeile3" in
  *"gibt keinen Syscall allein frei"*) ok "Audit-Block: Recht ohne eigenen Syscall ist als solches benannt" ;;
  *UNGENUTZT*) no "Audit-Block: Recht ohne eigenen Syscall" "faelschlich als ungenutzt: $zeile3" ;;
  *) no "Audit-Block: Recht ohne eigenen Syscall" "${zeile3:-keine Zeile fuer system.exit}" ;;
esac

# Und wo nichts gemessen werden kann, steht genau das -- nicht eine 0.
# `extern fn` taugt dafuer NICHT: damit schaltet die Haertung ganz ab
# ("Capability-Modell: NONE"), es gibt dann gar keine Liste. Messbar ist der
# Fall an `@uses_caller_cap`: die Haertung laeuft, die Messung nicht.
cat > "$TMP/ucc.lyx" <<'EOF'
unit main;
import std.io;
@uses_caller_cap([fs.read])
fn helfer(): int64 { return 7; }
@capabilities([system.exit, fs.read])
fn main(): int64 { PrintLn(helfer()); return 0; }
EOF
uebersetze "$TMP/ucc.lyx" "$TMP/ucc"
if erzeugt "$TMP/ucc"; then
  zeile4="$(grep -E "^\s*\+ fs\.read" "$TMP/ub.log" | head -1)"
  case "$zeile4" in
    *"nicht entscheidbar"*) ok "Audit-Block: nicht messbarer Fall wird als unentscheidbar ausgewiesen" ;;
    *0*UNGENUTZT*) no "Audit-Block: nicht messbarer Fall" "faelschlich als ungenutzt gezaehlt: $zeile4" ;;
    *) no "Audit-Block: nicht messbarer Fall" "${zeile4:-keine Zeile fuer fs.read}" ;;
  esac
  if [ "$(meldungen)" = "0" ]; then ok "mit @uses_caller_cap schweigt die Warnung"
  else no "mit @uses_caller_cap schweigt die Warnung" "$(grep 'warning: Capability' "$TMP/ub.log" | head -1)"; fi
else
  no "Audit-Block: nicht messbarer Fall" "ucc.lyx uebersetzt nicht: $(grep -m1 -iE 'error|Parse' "$TMP/ub.log")"
fi

# Gemessene Grenze, hier festgehalten statt verschwiegen: ist ein Netzrecht
# dabei, emittiert der Codegen den Proxy, dessen Schleife `read` ausuebt --
# fs.read gilt dann als gebraucht. Die sichere Richtung (eine Meldung zu wenig),
# aber sie gehoert benannt, damit niemand den Fall fuer geprueft haelt.
cat > "$TMP/proxy.lyx" <<'EOF'
unit main;
import std.io;
@capabilities([system.exit, fs.read, network.tcp.connect])
fn main(): int64 { PrintLn(1); return 0; }
EOF
uebersetze "$TMP/proxy.lyx" "$TMP/proxy"
if grep -q "Capability 'network.tcp.connect'" "$TMP/ub.log"; then
  ok "ungenutztes Netzrecht wird auch neben fs.read gemeldet"
else
  no "ungenutztes Netzrecht wird gemeldet" "$(grep 'warning: Capability' "$TMP/ub.log" | head -1)"
fi

echo ""
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
