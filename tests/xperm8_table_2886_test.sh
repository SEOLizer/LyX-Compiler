#!/bin/bash
# #2886 (a): XPERM8-S-Box (std/crypto/aes_xperm8.lyx), Tabelle und Datenpfad.
#
# (1) Wert: alle 256 Eingaben, AesSboxByteXperm8 == SubByte und
#     AesInvSboxByteXperm8 == InvSubByte (die Tabellenfassung als Referenz,
#     deren FIPS-197-Werte die AES-Vektoren in tests/aes_xperm8_2886_test.sh
#     bestaetigen). Auf riscv64 mit +zbkx unter qemu.
# (2) Kein datenabhaengiger Load (am Erzeugnis, qemu-Uebersetzungslog):
#     qemu schreibt jeden ausgefuehrten Block mit `-d in_asm`. Im Block der
#     S-Box-Schleife (um den xperm8-Befehl) darf jeder Speicherzugriff mit
#     Registerbasis NUR ueber den Tabellenzeiger mit Schleifenindex laufen
#     (Form `ld rd, 0(rX)` mit rX aus Tabellenzeiger + 8*c). Erklaerung der
#     Methode: xperm8 rd, rs1, rs2 hat rs1 = Tabellenwort (aus dem Speicher,
#     Adresse tab + 8*c, c oeffentlich), rs2 = Index (aus den Datenbits, KEIN
#     Speicherzugriff). Der Test zaehlt die registerbasierten Ladebefehle im
#     Fenster vor dem xperm8 und verlangt genau den einen Tabellenzugriff;
#     alle anderen Ladebefehle haben die Basis s0/sp (Rahmenslots mit festem
#     Offset). Grenze: das ist eine Beobachtung der ausgefuehrten Befehlsfolge
#     (eine Schleifenwiederholung im Log), keine formale Beweisfuehrung ueber
#     alle Eingaben; ueber alle Eingaben folgt sie aus derselben Befehlsfolge.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/tab.lyx" <<'LYX'
import std.crypto.aes;
import std.crypto.aes_xperm8;
import std.io;
fn main(): int64 {
  var i: int64 := 0;
  var bad: int64 := 0;
  while (i < 256) {
    if (AesSboxByteXperm8(i) != SubByte(i)) { bad := bad + 1; }
    if (AesInvSboxByteXperm8(i) != InvSubByte(i)) { bad := bad + 1; }
    i := i + 1;
  }
  PrintStr("abweichend "); PrintInt(bad); PrintStr("\n");
  return bad;
}
LYX

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbkx "$T/tab.lyx" -o "$T/tab" > "$T/l.log" 2>&1 || { echo "FAIL uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
out=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64,zbkx=true "$T/tab" 2>/dev/null ) ); rc=$?
[ "$out" = "abweichend 0" ] && [ "$rc" = 0 ] && pr ok "alle 256 Werte: AesSboxByteXperm8 == SubByte und AesInvSboxByteXperm8 == InvSubByte (riscv64 +zbkx)" || pr no "Tabellenvergleich: '$out' rc $rc"

# (2) Ladebefehle im Ausfuehrungslog um den xperm8-Befehl
( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64,zbkx=true -d in_asm -D "$T/inasm.log" "$T/tab" >/dev/null 2>&1 )
census=$(python3 -I - "$T/inasm.log" <<'PY'
import sys, re
ins = [l for l in open(sys.argv[1], errors="replace") if re.match(r"^0x[0-9a-f]+:\s+[0-9a-f]{8}\s", l)]
idx = [i for i, l in enumerate(ins) if "xperm8" in l]
if not idx:
    print("KEIN-XPERM"); sys.exit(0)
lo = max(0, idx[0] - 60)
regl = []
for l in ins[lo:idx[0]]:
    parts = l.split()
    if parts[2] == "ld":
        mem = parts[-1]          # z.B. "0(a1)" oder "-536(s0)"
        base = mem[mem.find("(")+1:mem.find(")")] if "(" in mem else "?"
        if base not in ("s0", "fp", "sp"):
            regl.append(parts[-2].rstrip(",") + " " + mem)
print("xperm=%d registerbasierte_loads=%d %s" % (len(idx), len(regl), "|".join(regl)))
PY
)
case "$census" in
  "xperm=1 registerbasierte_loads=1 "*) pr ok "S-Box-Schleife: genau ein registerbasierter Ladebefehl vor XPERM8 (Tabellenzugriff): $census" ;;
  *) pr no "Ladebefehl-Zaehlung: $census" ;;
esac

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: XPERM8-Tabelle und Datenpfad (#2886 a)"
