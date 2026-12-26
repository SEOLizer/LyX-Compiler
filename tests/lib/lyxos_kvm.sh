# tests/lib/lyxos_kvm.sh — KVM oder TCG fuer die LyxOS-Laeufe (#4118).
# Genutzt von tools/lyxos_lyxc_version.sh und tests/lyxos_geraet_2599_test.sh.
#
# Gemessen: KVM kann auf dem Wirt ausfallen ("KVM: entry failed", im Kernel-
# protokoll vmread/vmwrite failed) -- schon mit der OVMF-Firmware allein, ohne
# jedes Gastsystem. VERDACHT (Gegenprobe mit gestoppter VM steht aus): eine
# laufende VirtualBox-VM. Dann wird KVM gar nicht erst angefasst (die fremde VM
# soll nichts abbekommen), sondern TCG genommen.
# LYXOS_KVM=1/0 erzwingt die Wahl.
lyxos_kvm_nutzbar() {
  case "${LYXOS_KVM:-}" in 0) return 1 ;; 1) return 0 ;; esac
  [ -r /dev/kvm ] && [ -w /dev/kvm ] && ! pgrep -x 'VBoxHeadless|VirtualBoxVM' >/dev/null 2>&1
}
# lyxos_kvm_defekt <qemu-stderr>: hat KVM selbst versagt (nicht der Gast)?
# QEMU haelt dann die vCPU an und laeuft bis zum Zeitdeckel weiter (rc 124).
lyxos_kvm_defekt() { grep -qE 'KVM: entry failed|KVM internal error' "$1" 2>/dev/null; }
