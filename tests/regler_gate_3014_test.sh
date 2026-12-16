#!/usr/bin/env bash
# tests/regler_gate_3014_test.sh -- Gate-Skript tools/regler_messung.sh: Negativtest (#3014).
#
# Das Gate muss ROT melden, wenn die Entscheidung schlecht ist, und GRUEN, wenn sie gut ist.
# Dafuer ersetzt eine Attrappe die Probe (REGLER_PROBE_BIN): feste Konfigurationen laufen
# 0,2 s; der Regler laeuft je nach Fall schneller (GRUEN), gleich schnell (GRUEN) oder
# 0,6 s (ROT), oder liefert eine andere Pruefsumme (ROT). Die Last-Pruefung ist fuer den
# Test aus (RT_LAST_PRUEFEN=0): der Test misst die Logik, nicht die Maschine.
# Nicht messbar (weniger als 8 CPUs): UEBERSPRUNGEN mit Grund, nicht gruen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

CPUS="$(lscpu -p=CPU --online 2>/dev/null | grep -vc '^#')"
if [ "$CPUS" -lt 8 ]; then
  echo "UEBERSPRUNGEN: $CPUS CPUs, das Gate braucht 8 (kein Nachweis)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 0
fi

# Attrappe: $1 = Sekunden des Reglers, $2 = Pruefsumme des Reglers
mach_attrappe() {
  cat > "$TMP/probe" <<SH
#!/usr/bin/env bash
case "\$1" in
  fest) sleep 0.2; echo "xor=42 aktiv=8 aenderungen=0" ;;
  regler) sleep $1; echo "xor=$2 aktiv=8 aenderungen=0" ;;
esac
SH
  chmod +x "$TMP/probe"
}

lauf() { # Ausgabe + rc in $AUS / $RC
  AUS="$(REGLER_PROBE_BIN="$TMP/probe" RT_LAST_PRUEFEN=0 SKAL_LAEUFE=11 timeout 300 bash "$ROOT/tools/regler_messung.sh" gleich 2>&1)"; RC=$?
}

# 1. Schlechte Entscheidung: Regler 0,6 s gegen beste feste 0,2 s -> ROT (rc 1)
mach_attrappe 0.6 42; lauf
if [ "$RC" -eq 1 ] && printf '%s\n' "$AUS" | grep -q "Gate: ROT"; then ok "langsamer Regler (0,6 s gegen 0,2 s): Gate ROT, rc 1"
else nok "langsamer Regler: rc=$RC, $(printf '%s\n' "$AUS" | tail -1)"; fi

# 2. Gleich gute Entscheidung -> GRUEN (rc 0), Kontrolle gegen falsches Rot
mach_attrappe 0.2 42; lauf
if [ "$RC" -eq 0 ] && printf '%s\n' "$AUS" | grep -q "Gate: GRUEN"; then ok "gleich schneller Regler (0,2 s): Gate GRUEN, rc 0"
else nok "gleich schneller Regler: rc=$RC, $(printf '%s\n' "$AUS" | tail -1)"; fi

# 3. Falsches Ergebnis (andere Pruefsumme) -> ROT, auch wenn schnell
mach_attrappe 0.1 7; lauf
if [ "$RC" -eq 1 ] && printf '%s\n' "$AUS" | grep -q "Ergebnis falsch"; then ok "falsche Pruefsumme bei schnellem Regler: rc 1, Ergebnis falsch"
else nok "falsche Pruefsumme: rc=$RC, $(printf '%s\n' "$AUS" | tail -1)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
