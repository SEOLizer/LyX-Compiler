# #3742: gdb-Skript zu tools/perf_stapel.sh. Fuehrt den ersten Aufruf der
# Funktion an STAPEL_ADR Befehl fuer Befehl aus und druckt die groesste
# Stapeltiefe samt Ruecksprungadresse (dieselbe Zaehlung wie die statische
# Schranke). Eine Beobachtung, keine Schranke: sie kann nur zu klein sein.
import os

import gdb

adr = int(os.environ["STAPEL_ADR"], 16)
gdb.execute("set pagination off")
gdb.execute("set disable-randomization on")
gdb.execute("break *%d" % adr)
gdb.execute("run " + os.environ.get("STAPEL_ARGS", "") + " > /dev/null")


def rsp():
    return int(gdb.parse_and_eval("$rsp"))


ein = tief = rsp()
ret = int(gdb.parse_and_eval("*(unsigned long*)$rsp"))
anforderungen = 0  # mmap, brk, mremap, shmat
for i in range(int(os.environ.get("STAPEL_SCHRITTE", "400000"))):
    pc = int(gdb.parse_and_eval("$pc"))
    if pc == ret and rsp() == ein + 8:
        break
    if bytes(gdb.selected_inferior().read_memory(pc, 2)) == b"\x0f\x05":
        anforderungen += int(gdb.parse_and_eval("$rax")) in (9, 12, 25, 29)
    gdb.execute("stepi", to_string=True)
    tief = min(tief, rsp())
else:
    ein = None  # Schrittgrenze erreicht: kein Wert statt eines halben
if ein is not None:
    print("STAPEL", ein + 8 - tief, anforderungen)
