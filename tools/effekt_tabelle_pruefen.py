#!/usr/bin/env python3
# tools/effekt_tabelle_pruefen.py -- #3670: die Effekttabelle
# (src/security/effekte.lyx) gegen sema und gegen den seccomp-Filter halten.
#
#   effekt_tabelle_pruefen.py eintraege [NAME...]  jedes _regBuiltin* von sema hat
#                                                 einen Eintrag (NAME: zusaetzlich)
#   effekt_tabelle_pruefen.py filter              gemessene Syscalls je Builtin
#                                                 (docs/cdc-effektquellen.md) gegen
#                                                 die Rechte, die sie freigeben
# Exit 1 bei Befund. Umgebung: ROOT, LYXC.
import os, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import effekt_scan, cap_inventur
from cap_inventur import ROOT, LYXC, lies, nrName

UNBEKANNT = 1 << 62

# Der Filter gibt diese Syscalls ueber ein anderes Recht frei, als der Effekt nennt.
AUSNAHMEN = {
    "close": "Deskriptorverwaltung, Wirkung beim Oeffnen gezaehlt",
    "sys_close": "wie close", "lseek": "wie close", "sys_lseek": "wie close", "sys_seek": "wie close",
    "sys_fcntl": "Deskriptorverwaltung (io.fd)",
    "sys_fstat": "Effekt fs.meta, der Filter gibt fstat mit fs.read/fs.write frei",
}


def masken(namen):
    tmp = tempfile.mkdtemp(prefix="efftab")
    q = ["import src.security.effekte;",
         "fn w(n: pchar) {",
         "  var e: int64 := EffektBuiltin(n as int64, StrLen(n));",
         "  var a: int64 := EffektArgArt(n as int64, StrLen(n));",
         "  if (e >= 0) {",
         "    if (a == EFA_OPEN) { e := e | EffektOpen(0, 0); }",
         "    if (a == EFA_MMAP) { e := e | EffektMmap(0 - 1, 0 - 1); }",
         "    if (a == EFA_WRITE) { e := e | EffektWrite(0, 0); }",
         "    if (a == EFA_READ) { e := e | EffektRead(0, 0); }",
         "    if (a == EFA_SOCKET) { e := e | EffektSocket(0, 0, 0); }",
         "    if (a == EFA_FCNTL) { e := e | EffektFcntl(0, 0); }",
         "  }",
         '  PrintStr(n); PrintStr(" "c); PrintInt(e); PrintStr("\\n"c);',
         "}",
         "fn main(): int64 {"] + ['  w("%s"c);' % n for n in namen] + ["  return 0;", "}"]
    open(tmp + "/p.lyx", "w").write("\n".join(q) + "\n")
    r = subprocess.run([LYXC, tmp + "/p.lyx", "--std-path=" + ROOT, "-o", tmp + "/p"],
                       capture_output=True, text=True, errors="replace", timeout=600)
    if r.returncode != 0:
        sys.exit("FAIL Probe uebersetzt nicht:\n" + r.stdout[-2000:] + r.stderr[-2000:])
    aus = subprocess.run([tmp + "/p"], capture_output=True, text=True, timeout=60).stdout
    shutil.rmtree(tmp)
    return {z.split()[0]: int(z.split()[1]) for z in aus.splitlines()}


def eintraege(extra):
    namen = effekt_scan.builtins() + extra
    ohne = sorted(n for n, e in masken(namen).items() if e < 0)
    for n in ohne:
        print("ohne Eintrag: " + n)
    # Ein zweiter Eintrag waere wirkungslos (der erste gewinnt): textlich pruefen.
    rumpf = cap_inventur.rumpf(lies("src/security/effekte.lyx"), "pub fn EffektBuiltin")
    gesehen, doppelt = set(), []
    for liste in re.findall(r'_efIn\(" (.*?) "c', rumpf):
        for n in liste.split():
            if n in gesehen:
                doppelt.append(n)
            gesehen.add(n)
    for n in doppelt:
        print("doppelter Eintrag: " + n)
    print("%d Builtins, %d ohne Eintrag, %d doppelt" % (len(namen), len(ohne), len(doppelt)))
    return 1 if ohne or doppelt else 0


def filter_():
    m = masken(effekt_scan.builtins())
    bErl, je = effekt_scan.rechteJeSyscall()
    reg = cap_inventur.Registry()
    idnr = {reg.name[c]: i for c, i in reg.ids.items()}
    tab = {}
    for z in open(os.path.join(ROOT, "docs/cdc-effektquellen.md"), encoding="utf-8"):
        t = re.match(r"\| `(\w+)` \| (.*) \|$", z.strip())
        if t and t.group(1) in m:
            tab.setdefault(t.group(1), [int(x) for x in re.findall(r"\w+ \((\d+)\)", t.group(2))])
    befund = geprueft = 0
    for name, nrn in sorted(tab.items()):
        e = m[name]
        for nr in nrn:
            if nr in bErl:
                continue
            bits = 0
            for eintrag in je.get(nr, []):
                for c in eintrag.split("` und `"):
                    bits |= 1 << idnr[c]
            if not bits:
                continue
            geprueft += 1
            if e < 0 or not (e & (UNBEKANNT | bits)):
                if name not in AUSNAHMEN:
                    befund += 1
                    print("Luecke: %s ruft %s, der Filter gibt ihn ueber %s frei, der Effekt nennt keines davon"
                          % (name, nrName(nr), " / ".join(je[nr])))
    print("%d Paare Builtin/Syscall geprueft, %d Luecken" % (geprueft, befund))
    return 1 if befund or geprueft < 100 else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["eintraege"]:
        sys.exit(eintraege(a[1:]))
    if a == ["filter"]:
        sys.exit(filter_())
    sys.exit("Aufruf: effekt_tabelle_pruefen.py eintraege [NAME...] | filter")
