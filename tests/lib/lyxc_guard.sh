# tests/lib/lyxc_guard.sh — Ressourcengrenze um jeden lyxc-Aufruf eines Tests.
#
# #1294: Die Testscripts kappten nur den PROGRAMMLAUF, nicht die UEBERSETZUNG.
# Ein lyxc, das wegen eines Compilerfehlers nicht zurueckkehrt oder unbegrenzt
# alloziert, frisst damit den Speicher der Maschine leer: der Kernel swappt,
# der X-Server haengt (die Maus friert zuerst ein), die Sitzung stirbt. Genau
# so passiert waehrend der Arbeit an #1154/#1155 — `make test` nahm den Desktop
# mit, und der eigentliche Defekt war danach nicht sichtbar, weil kein Log
# ueberlebte.
#
# Statt 126 Scripts an jeder Aufrufstelle umzuschreiben, wird hier LYXC selbst
# auf einen Wrapper umgebogen. Jedes vorhandene `"$LYXC" …` laeuft damit
# unveraendert weiter, nur eben unter Grenze und Zeitlimit.
#
# Verwendung — EINE Zeile, direkt nach der LYXC-Zuweisung:
#
#     LYXC="${LYXC:-$ROOT/lyxc}"
#     . "$ROOT/tests/lib/lyxc_guard.sh"
#
# Stellschrauben (vor dem Einbinden setzen):
#   LYXC_VM_KB    Adressraum in KB, Vorgabe 4194304 (4 GB)
#   LYXC_TIMEOUT  Sekunden je Aufruf, Vorgabe 60
#
# Wer die Compilerquelle selbst uebersetzt, braucht mehr:
#   LYXC_VM_KB=$(( 8 * 1024 * 1024 )) LYXC_TIMEOUT=900
#
# Die Grenze scheitert LAUT: `timeout` liefert 124, ein Speicherfehler >= 128.
# Ein Test, der beides als "uebersetzt nicht" verbucht, verschiebt das Problem
# nur — deshalb meldet der Wrapper den Grund auf stderr, bevor er den Code
# weiterreicht.

# #2678: Nur umhuellen, wenn es etwas zu umhuellen GIBT. Der Wrapper ist immer
# vorhanden und ausfuehrbar; liegt gar kein Compiler da, machte er aus jedem
# `[ -x "$LYXC" ]` nach dem Einbinden eine wahre Aussage. Gemessen: 20 Scripts
# pruefen so, ob der Compiler existiert, und ihr SKIP-Zweig war damit tot --
# statt einer Auslassungsmeldung kam ein undurchsichtiger Fehlschlag aus dem
# ersten Aufruf. Fehlt der Compiler, bleibt LYXC deshalb unberuehrt: dann gibt
# es auch keinen Lauf, den eine Grenze schuetzen muesste.
if [ -z "${_LYXC_GUARD_ACTIVE:-}" ] && { [ -x "$LYXC" ] || command -v "$LYXC" >/dev/null 2>&1; }; then
  _LYXC_GUARD_ACTIVE=1

  _lyxc_guard_real="$LYXC"
  _lyxc_guard_dir="$(mktemp -d)"
  _lyxc_guard_bin="$_lyxc_guard_dir/lyxc"

  cat > "$_lyxc_guard_bin" <<GUARDEOF
#!/usr/bin/env bash
# Erzeugt von tests/lib/lyxc_guard.sh (#1294) — nicht von Hand bearbeiten.
ulimit -v "\${LYXC_VM_KB:-${LYXC_VM_KB:-4194304}}" 2>/dev/null
timeout "\${LYXC_TIMEOUT:-${LYXC_TIMEOUT:-60}}" "$_lyxc_guard_real" "\$@"
_rc=\$?
if [ "\$_rc" -eq 124 ]; then
  echo "lyxc_guard: Zeitueberschreitung (#1294) — der Compiler kehrte nicht zurueck" >&2
elif [ "\$_rc" -ge 128 ]; then
  echo "lyxc_guard: Abbruch durch Signal \$(( _rc - 128 )) (#1294) — moeglicherweise die Speichergrenze" >&2
fi
exit \$_rc
GUARDEOF
  chmod +x "$_lyxc_guard_bin"

  # Aufraeumen, ohne ein vorhandenes EXIT-trap des Scripts zu verlieren:
  # das Verzeichnis liegt unter /tmp und wird ohnehin vom System geraeumt.
  LYXC="$_lyxc_guard_bin"
fi

# ── #3182: Ein Guard-Abbruch darf nicht als Sicherheitsbefund gelesen werden.
#
# Gemessen am 2026-12-14: faellt ein lyxc-Aufruf in das Zeitlimit, liefert der
# Wrapper rc 124 und KEINE Compilermeldung. Ein Test, der "rc != 0 und die
# Ablehnung steht in der Ausgabe" prueft, verbucht das als fehlende Ablehnung
# -- tests/ffi_herkunft_2202_test.sh meldete dafuer woertlich
# "std/ neben dem Programm bekam das Vertrauen (Bypass)", also das Gegenteil
# dessen, was geschehen war. Unter Last sieht ein Lastproblem damit aus wie ein
# offenes Sicherheitsloch.
#
# Verwendung an jeder Stelle, die eine ABLEHNUNG erwartet:
#
#     out=$("$LYXC" … 2>&1); rc=$?
#     if lyxc_guard_abgebrochen "$rc" "$out"; then
#       no "<name>" "$(lyxc_guard_grund "$rc")"
#     elif …
#
# Die Stelle bleibt rot -- ein abgebrochener Messpunkt ist kein Nachweis --,
# nennt aber den Abbruch als Grund statt einen Bypass zu behaupten.
lyxc_guard_abgebrochen() {
  local rc="$1" out="$2"
  [ "$rc" -eq 124 ] && return 0
  [ "$rc" -ge 128 ] && return 0
  case "$out" in *"lyxc_guard:"*) return 0 ;; esac
  return 1
}

lyxc_guard_grund() {
  local rc="$1"
  if [ "$rc" -eq 124 ]; then
    echo "MESSUNG ABGEBROCHEN: lyxc lief in das Zeitlimit der Ressourcengrenze (rc 124, #1294) -- kein Urteil ueber das Vertrauen, nur ueber die Last (#3182)"
  else
    echo "MESSUNG ABGEBROCHEN: lyxc starb an Signal $(( rc - 128 )) unter der Ressourcengrenze (rc $rc, #1294) -- kein Urteil ueber das Vertrauen (#3182)"
  fi
}
