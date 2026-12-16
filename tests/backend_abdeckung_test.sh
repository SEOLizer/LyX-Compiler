#!/usr/bin/env bash
# tests/backend_abdeckung_test.sh — #2037: decken arm64 und riscv dieselben
# Builtin-IDs ab?
#
# Beide gehen nach derselben generischen Linux-ABI. Trotzdem kannte jedes
# Backend andere Builtins: `open` fehlte arm64 (jedes Dateiprogramm!), `panic`
# fehlte riscv. Kein Entwurfsfehler, sondern gewachsene Ungleichheit — jede ID
# wurde einzeln und je Backend nachgetragen, und es gab keine Stelle, die
# beide gegeneinander haelt.
#
# tests/builtin_id_test.sh prueft, dass keine ID DOPPELT vergeben ist und dass
# jede in _builtin_ids.md steht. Nicht aber, ob die Backends dieselbe Menge
# koennen — genau diese Luecke schliesst dieser Test.
#
# JE ZWEIG VERGLEICHEN, nicht je Datei. Das arm64-Backend hat einen
# Windows- und einen Linux-Zweig; `id == 8` kam in der Datei vor, stand aber
# im Windows-Zweig — `StrCopy` fehlte trotzdem. Eine Messung ueber die ganze
# Datei haette die Luecke uebersehen, und genau das ist bei der ersten Fassung
# von #2037 passiert.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

python3 - <<'PY'
import re, sys

def zweige(pfad):
    """IDs je Zweig: der winMode-Block UND jede Funktion `_win*` zaehlen als
    Windows. Die zweite Herkunft kam mit #2795 dazu: die Datei-, Zeit- und
    Zufallsfaelle stehen jetzt in `_winDateiBuiltin`, nicht mehr im Block --
    ohne diese Zeile zaehlte 544 (clock_gettime) als Linux-Fall von arm64 und
    galt als Luecke von riscv."""
    L = open(pfad, encoding='utf-8', errors='replace').read().split('\n')
    win, lin = set(), set()
    i, n = 0, len(L)
    while i < n:
        mf = re.match(r'  (?:pub )?fn (_win\w+)\(', L[i])
        if mf:
            j = i + 1
            while j < n and not re.match(r'  (?:pub )?fn ', L[j]):
                for m in re.findall(r'id == (\d+)', L[j]):
                    win.add(int(m))
                j += 1
            i = j
            continue
        # #2795: der Kopf traegt jetzt eine Bedingung mehr
        # (`&& self._builtinOhneOS(id) == 0` -- reine Rechnungen gehen in den
        # gemeinsamen Zweig). Ohne das `(&& ...)?` traf die Zeile nicht mehr,
        # der Waechter zaehlte den GANZEN Windows-Block als Linux und meldete
        # drei Windows-Ids (12, 544, 586) als "kann arm64, riscv nicht".
        if re.match(r'\s*if self\.winMode != 0( &&[^{]*)? \{', L[i]):
            # bis zur schliessenden Klammer auf derselben Einrueckung
            tiefe = len(L[i]) - len(L[i].lstrip())
            j = i + 1
            while j < n and L[j].rstrip() != ' ' * tiefe + '}':
                for m in re.findall(r'id == (\d+)', L[j]):
                    win.add(int(m))
                j += 1
            i = j + 1
            continue
        for m in re.findall(r'id == (\d+)', L[i]):
            lin.add(int(m))
        i += 1
    return win, lin

a_win, a_lin = zweige('src/backend/arm64/emit_arm64.lyx')
r_win, r_lin = zweige('src/backend/riscv_linux.lyx')

print(f"arm64: {len(a_lin)} IDs im Linux-Zweig ({len(a_win)} im Windows-Zweig)")
print(f"riscv: {len(r_lin)} IDs")

# Absichtlich einseitig — hier eintragen, sonst meldet der Waechter sie ewig.
# Jede Zeile braucht einen Grund; "geht schon" ist keiner.
# 233 (nanosleep) stand hier kurz als Ausnahme: der arm64-Zweig hatte sie aus
# #2795, riscv nicht. PR #2803 hat riscv nachgezogen, die Ausnahme ist damit
# erledigt -- ein Eintrag, der nicht mehr zutrifft, deckt die naechste Luecke
# zu.
# #2868..#2874: zehn IDs stehen absichtlich nur im arm64-Zweig, und der Grund
# ist jeweils die ARCHITEKTUR, nicht ein offener Nachtrag:
#   560/562/563  AES-Block ueber AESE/AESMC/AESD/AESIMC (FEAT_AES). Im
#                RISC-V-Grundbestand gibt es nichts dergleichen; der Weg dorthin
#                waere Zkn/Zknd, ein eigenes Issue.
#   567          FMADD. Im A-Profil ist FP Pflicht, auf riscv ist F/D optional.
#   589..592     CRC32B/X/CB/CX (FEAT_CRC32, ab Armv8.1 Pflicht). Auf riscv
#                waere das Zbc/Zbkc.
#   593/595      Mehrwortuebertrag ueber ADCS. RISC-V hat UEBERHAUPT KEIN
#                Flagregister -- die Kette ist dort nicht nachbaubar, sie wird
#                gerechnet (SLTU), und genau das tut std/i128.lyx schon.
# Auf allen diesen Zielen bleibt der Aufruf der laute Panikzweig in ir_lower,
# nicht ein stiller Ersatzwert.
# 1.3.4M (Integration der ISA-Achsen #2879/#2886 und #2873/#2876/#2878), je ein Grund:
#   riscv-only 598/599 CLMUL/CLMULH (Zbc/Zbkc). arm64 hat das Gegenstueck als PMULL im
#                      GHASH-Block (564), nicht als freies Mulitplikat.
#   riscv-only 601..603 Zknh SHA256SIG1/SUM0/SUM1; arm64 rechnet SHA-256 ueber die
#                      Blockbefehle SHA256H/H2/SU0/SU1 (568), nicht je Sigma.
#   riscv-only 604     Zbkx XPERM8. Kein arm64-Gegenstueck mit gleicher Semantik (TBL ist
#                      ein Nachschlag in 16 Bytes, kein 8-Byte-Nibble-Permute).
#   riscv-only 840..843 Zknh SHA512SIG0/SIG1/SUM0/SUM1 (#2886 c); arm64 hat SHA-512 als
#                      FEAT_SHA512 (SHA512H/SU0/SU1), dort nicht umgesetzt -- offene Luecke.
#   arm64-only 844 SHA512H/H2/SU0/SU1 (ganze SHA-512-Kompression, #2886 c); riscv hat
#                      nur die Einzelbefehle 840..843 (Sigma), kein Blockgegenstueck.
#   arm64-only 564/568 GHASH/SHA-256 ueber ganze Bloecke (PMULL, SHA2); riscv hat nur die
#                      Einzelbefehle 598..603 und rechnet den Block in Lyx (std/crypto).
#   arm64-only 796..799 FPCR/FPSR; riscv hat fcsr, aber keine gleich geschnittene API.
#                      Ein riscv-Gegenstueck (frm/fflags) waere ein eigenes Issue.
#   arm64-only 571..574 AES-Mehrblock (AESE/AESMC je Block in einer Rundenschleife, #2873 Teil 4);
#                      riscv hat keine Mehrblock-API, nur die Einzelblockbefehle 560..563.
#   arm64-only 853..856 BFDOT/BFMMLA/BFCVTN/BFCVT (FEAT_BF16, #2878); x86: hier nicht gemessen
#                      (kein Gegenstueck in diesem Lauf gemessen); riscv hat kein BF16 im Grundbestand.
#   arm64-only 850..852 SMMLA/UMMLA/USMMLA (FEAT_I8MM, #2878); x86 hat VPDPBUSD, keine
#                      Matrixform. RISC-V hat dafuer nichts im Grundbestand.
#   arm64-only 800..802 SDOT/UDOT/USDOT (FEAT_DotProd/I8MM); RISC-V hat bis Zvdot
#                      Ganzzahl-Skalarproduktbefehl im Grundbestand (nicht gegengemessen).
# Auf dem jeweils anderen Ziel bleibt der Aufruf der laute Panikzweig in ir_lower.
erlaubt_nur_arm64 = {560, 562, 563, 567, 589, 590, 591, 592, 593, 595,
                     564, 568, 796, 797, 798, 799, 800, 801, 802,
                     571, 572, 573, 574, 850, 851, 852, 844, 853, 854, 855, 856}
erlaubt_nur_riscv = {598, 599, 601, 602, 603, 604, 840, 841, 842, 843}

fehlt_arm64 = sorted((r_lin - a_lin) - erlaubt_nur_riscv)
fehlt_riscv = sorted((a_lin - r_lin) - erlaubt_nur_arm64)

fehler = 0
if fehlt_arm64:
    print(f"FAIL {len(fehlt_arm64)} ID(s) kann riscv, der arm64-LINUX-Zweig nicht: {fehlt_arm64}")
    print("  Entweder in src/backend/arm64/emit_arm64.lyx emittieren oder — mit")
    print("  Begruendung — in diesem Test als absichtlich einseitig eintragen.")
    fehler = 1
else:
    print("PASS der arm64-Linux-Zweig deckt alles ab, was riscv kann")

if fehlt_riscv:
    print(f"FAIL {len(fehlt_riscv)} ID(s) kann arm64, riscv nicht: {fehlt_riscv}")
    print("  Entweder in src/backend/riscv_linux.lyx emittieren oder eintragen.")
    fehler = 1
else:
    print("PASS riscv deckt alles ab, was der arm64-Linux-Zweig kann")

# Eine ID, die NUR im Windows-Zweig steht, ist fuer Linux nicht vorhanden —
# auch wenn sie in der Datei vorkommt. Das war der Fall bei StrCopy (8).
nur_win = sorted(a_win - a_lin)
if nur_win:
    offen = [i for i in nur_win if i in r_lin]
    if offen:
        print(f"FAIL {len(offen)} ID(s) stehen bei arm64 NUR im Windows-Zweig, riscv kann sie unter Linux: {offen}")
        fehler = 1
    else:
        print(f"PASS die {len(nur_win)} reinen Windows-IDs haben kein Linux-Gegenstueck bei riscv")

sys.exit(fehler)
PY
rc=$?
echo
if [ "$rc" -eq 0 ]; then echo "Ergebnis: alle Pruefungen gruen"; else echo "Ergebnis: FEHLER"; fi
exit $rc
