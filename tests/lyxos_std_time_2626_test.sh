#!/usr/bin/env bash
# tests/lyxos_std_time_2626_test.sh — #2626: `std.time` emittiert auf lyxos
# die Zeitsyscalls des Kernels.
#
# ── Was gemeldet war ──────────────────────────────────────────────────────
# `NowMs()` liefere auf lyxos immer 0 und `Sleep()` kehre sofort zurueck,
# obwohl der Kernel nr=117 (monotone Zeit in ns) und nr=358 (nanosleep) kann;
# eine eigene Bruecke mit denselben Syscalls im Quelltext funktionierte.
#
# Gemessen mit lyxc 1.2.51C trifft das nicht zu: das Erzeugnis traegt beide
# Nummern. Der gemeldete Stand war 1.2.45C, gebaut gegen
# /usr/include/lyx/units/lyxos -- und dieser Baum war mit 1.2.40E erzeugt,
# also VOR #2544 (1.2.41B), das `sys_nanosleep` auf 358 gelegt hat. Dieselbe
# Klasse wie #2647/#2649: nicht der Code, sondern die Herkunft des Artefakts.
#
# ── Warum am ERZEUGNIS und nicht am Lauf ──────────────────────────────────
# lyxos-Abbilder laufen hier nicht: der Kernel fehlt, und der lokale LBF-Lader
# liefert Syscallergebnisse aus `rax` statt aus `rdx` -- genau das Register,
# aus dem dieser Pfad die Nanosekunden holt (emit_lyxos: `mov rax, rdx`).
# Eine Messung ueber den Lader wuerde also das Werkzeug pruefen. Geprueft wird
# deshalb das BYTEMUSTER, wie in tests/lyxos_builtin_ids_test.sh.
#
# ── Beide Bauwege ─────────────────────────────────────────────────────────
# Aus der Quelle UND gegen die installierten `.lyu`. Der gemeldete Fall lag
# genau im Unterschied dieser beiden, und ein Test, der nur den ersten faehrt,
# haette ihn nie gesehen. Fehlt der installierte Baum, wird dieser Teil
# uebersprungen -- das ist eine Aussage ueber die Maschine, nicht ueber den
# Compiler.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

cat > "$TMP/zeit.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.time;
fn main(): int64 {
    var a: int64 := NowMs();
    Sleep(300);
    var b: int64 := NowMs();
    Print("differenz "); PrintInt(b - a); PrintLn("");
    return 0;
}
LYXEOF

# `mov rax, <nr>` ist 48 b8 + 8 Byte little-endian -- dieselbe Form, die
# tests/lyxos_builtin_ids_test.sh prueft.
zaehle() {   # datei, nummer
  python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
nr = int(sys.argv[2])
print(d.count(b"\x48\xb8" + nr.to_bytes(8, "little")))
' "$1" "$2"
}

pruefe_erzeugnis() {   # name, lbf-datei
  local name="$1" f="$2"
  local n117 n358 n228
  n117=$(zaehle "$f" 117)
  n358=$(zaehle "$f" 358)
  n228=$(zaehle "$f" 228)
  if [ "$n117" -ge 1 ]; then
    ok "$name: sys_time_ns (117) im Erzeugnis (${n117}x)"
  else
    no "$name: sys_time_ns (117) fehlt" "NowMs liefert dann 0 -- genau der Befund aus #2626"
  fi
  if [ "$n358" -ge 1 ]; then
    ok "$name: sys_nanosleep (358) im Erzeugnis (${n358}x)"
  else
    no "$name: sys_nanosleep (358) fehlt" "Sleep kehrt dann sofort zurueck"
  fi
  # Gegenprobe: die LINUX-Nummer darf in einem lyxos-Erzeugnis NICHT stehen.
  # Ohne sie waere der Test auch von einem Backend erfuellt, das einfach beide
  # Formen emittiert -- und auf dem Geraet lieferte die Linux-Nummer dann
  # einen unbelegten Syscall.
  if [ "$n228" -eq 0 ]; then
    ok "$name: keine Linux-Nummer 228 im lyxos-Erzeugnis"
  else
    no "$name: Linux-Nummer 228 im lyxos-Erzeugnis" "${n228}x -- falsches Ziel emittiert"
  fi
}

echo "--- aus der Quelle ---"
if ( cd "$ROOT" && timeout 900 "$LYXC" --target=lyxos --std-path="$ROOT" \
       "$TMP/zeit.lyx" -o "$TMP/quelle.lbf" ) > "$TMP/q.log" 2>&1; then
  pruefe_erzeugnis "Quelle" "$TMP/quelle.lbf"
else
  no "uebersetzt aus der Quelle" "$(grep -m1 -iE 'error|sema' "$TMP/q.log")"
fi

echo "--- gegen die installierten .lyu ---"
LYU=/usr/include/lyx/units/lyxos
if [ ! -d "$LYU" ]; then
  echo "    SKIP: $LYU fehlt (tools/build_dist.sh lyxos)"
else
  # WICHTIG: aus einem Verzeichnis OHNE std/ bauen. Der Resolver bevorzugt
  # `.lyx` vor `.lyu`, und das Arbeitsverzeichnis schlaegt `-I` -- aus dem
  # Repo heraus zieht derselbe Aufruf die Repo-Quellen, und der Vergleich
  # messe dann zweimal dasselbe. Einmal getreten, hier festgehalten.
  cp "$TMP/zeit.lyx" "$TMP/bau/" 2>/dev/null || { mkdir -p "$TMP/bau"; cp "$TMP/zeit.lyx" "$TMP/bau/"; }
  if ( cd "$TMP/bau" && timeout 900 "$LYXC" --target=lyxos -I "$LYU" \
         zeit.lyx -o "$TMP/lyu.lbf" ) > "$TMP/l.log" 2>&1; then
    pruefe_erzeugnis "installierte .lyu" "$TMP/lyu.lbf"
  elif grep -q "unbekannte Fassung" "$TMP/l.log"; then
    echo "    SKIP: $LYU stammt von einem aelteren Compiler (andere IR-Fassung)"
  else
    no "uebersetzt gegen die installierten .lyu" "$(grep -m1 -iE 'error|sema' "$TMP/l.log")"
  fi
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
