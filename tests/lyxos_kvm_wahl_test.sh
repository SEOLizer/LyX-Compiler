#!/usr/bin/env bash
# #4118: die KVM-Wahl der LyxOS-Laeufe, beide Seiten.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. tests/lib/lyxos_kvm.sh
TMP="$(mktemp -d)" || exit 1; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
pruefe() { if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "PASS $1"; else FAIL=$((FAIL+1)); echo "FAIL $1 -- erwartet $3, war $2"; fi; }
defekt() { printf '%s\n' "$1" > "$TMP/q.log"; lyxos_kvm_defekt "$TMP/q.log"; echo $?; }
pruefe "Eintrittsfehler erkannt" "$(defekt 'KVM: entry failed, hardware error 0x0')" 0
pruefe "interner Fehler erkannt" "$(defekt 'KVM internal error. Suberror: 1')" 0
pruefe "Zeitdeckel allein ist kein KVM-Fehler" "$(defekt 'qemu-system-x86_64: terminating on signal 15 from pid 1 (timeout)')" 1
pruefe "LYXOS_KVM=0 erzwingt TCG" "$(LYXOS_KVM=0 lyxos_kvm_nutzbar; echo $?)" 1
pruefe "LYXOS_KVM=1 erzwingt KVM" "$(LYXOS_KVM=1 lyxos_kvm_nutzbar; echo $?)" 0
# Laufende VirtualBox-VM (pgrep nachgestellt) -> kein KVM.
pruefe "VirtualBox-VM -> TCG" "$(pgrep() { return 0; }; unset LYXOS_KVM; lyxos_kvm_nutzbar; echo $?)" 1
echo ""; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" = 0 ]
