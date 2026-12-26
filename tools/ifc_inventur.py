#!/usr/bin/env python3
# tools/ifc_inventur.py -- #3705: Typidentitaet, Senken, Quellen und Umgehungswege
# fuer Information Flow Contracts am Compiler und am Erzeugnis messen.
#
#   ifc_inventur.py typen     Sonden zu Typidentitaet, Attributen, Umgehungen
#   ifc_inventur.py senken    je Parameter: taucht die Marke in einem Syscall auf?
#   ifc_inventur.py std       oeffentliche Funktionen aus std/log, std/net, std/fs*, std/db, std/io
#
# Braucht strace (senken). Ausgabe: Markdown.
import collections, concurrent.futures, glob, os, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import effekt_scan
from cap_inventur import ROOT, LYXC, nrName


def uebersetze(d, quelle, extra=()):
    q, a = os.path.join(d, "p.lyx"), os.path.join(d, "p")
    open(q, "w").write(quelle)
    if os.path.exists(a):
        os.remove(a)
    r = subprocess.run([LYXC, q, "--std-path=" + ROOT, "-I", d, "-o", a, *extra], capture_output=True, text=True, errors="replace", timeout=120)
    z = [l for l in (r.stdout + r.stderr).splitlines() if re.search(r"error|Parse", l)]
    return r.returncode, (z[0] if z else "")


# ------------------------------------------------------------------ Typen ----
S = "type A = struct { x: int64; };\ntype B = struct { x: int64; };\n"
P = "type Password = pchar;\n"
UNIT = "unit u;\npub type A = struct { x: int64; };\npub type B = struct { x: int64; };\npub fn f(b: B): void { }\npub fn mk(): A { var a: A; return a; }\n"
TYPEN = [
    ("Attribute", "`@confidential` vor `type`", "@confidential\n" + P + "fn main(): int64 { return 0; }"),
    ("Attribute", "`@confidential` vor `fn`", "@confidential\nfn f(): void { }\nfn main(): int64 { return 0; }"),
    ("Attribute", "Attribut an einem Struct-Feld", "type S = struct { @confidential a: int64; };\nfn main(): int64 { return 0; }"),
    ("Attribute", "Parametertyp `string`", "fn f(s: string): void { }\nfn main(): int64 { return 0; }"),
    ("Alias", "Alias `Password` an `var s: pchar`", P + "fn main(): int64 { var p: Password := \"x\"c; var s: pchar := p; return 0; }"),
    ("Alias", "Alias an Parameter `pchar`", P + "fn f(s: pchar): void { PrintLn(s); }\nfn main(): int64 { var p: Password := \"x\"c; f(p); return 0; }"),
    ("Alias", "Alias `Password` an Alias `Name`", P + "type Name = pchar;\nfn f(s: Name): void { }\nfn main(): int64 { var p: Password := \"x\"c; f(p); return 0; }"),
    ("Alias", "Alias `Pin` an Alias `Alter` (int64)", "type Pin = int64;\ntype Alter = int64;\nfn f(a: Alter): void { }\nfn main(): int64 { var p: Pin := 1; f(p); return 0; }"),
    ("Struct", "Variable als Argument", S + "fn f(b: B): void { }\nfn main(): int64 { var a: A; f(a); return 0; }"),
    ("Struct", "Initialisierung `var b: B := a`", S + "fn main(): int64 { var a: A; var b: B := a; return 0; }"),
    ("Struct", "Zuweisung `b := a`", S + "fn main(): int64 { var a: A; var b: B; b := a; return 0; }"),
    ("Struct", "Feld als Argument `f(w.a)`", S + "type W = struct { a: A; };\nfn f(b: B): void { }\nfn main(): int64 { var w: W; f(w.a); return 0; }"),
    ("Struct", "Aufrufergebnis `f(mk())`", S + "fn mk(): A { var a: A; return a; }\nfn f(b: B): void { }\nfn main(): int64 { f(mk()); return 0; }"),
    ("Struct", "Indexausdruck `f(a[0])`", S + "fn f(b: B): void { }\nfn main(): int64 { var a: A[2]; f(a[0]); return 0; }"),
    ("Struct", "Feldzuweisung `w.b := a`", S + "type W = struct { b: B; };\nfn main(): int64 { var a: A; var w: W; w.b := a; return 0; }"),
    ("Struct", "`return a` in `fn g(): B`", S + "fn g(): B { var a: A; return a; }\nfn main(): int64 { return 0; }"),
    ("Struct", "Aufruf ueber Funktionszeiger", S + "fn f(b: B): void { }\nfn main(): int64 { var h: fn(B): void := f; var a: A; h(a); return 0; }"),
    ("Struct", "Cast `a as B`", S + "fn f(b: B): void { }\nfn main(): int64 { var a: A; f(a as B); return 0; }"),
    ("Struct", "importierte Typen: Variable `f(a)`", "import u;\nfn main(): int64 { var a: A; f(a); return 0; }"),
    ("Struct", "importierte Typen: `f(mk())`", "import u;\nfn main(): int64 { f(mk()); return 0; }"),
    ("Enum", "Variable an anderes Enum", "enum A { X, Y }\nenum B { U, V }\nfn f(b: B): void { }\nfn main(): int64 { var a: A := A.X; f(a); return 0; }"),
    ("Klasse", "Variable an andere Klasse", "type A = class { x: int64; };\ntype B = class { x: int64; };\nfn f(b: B): void { }\nfn main(): int64 { var a: A := new A(); f(a); return 0; }"),
    ("Umgehung", "Cast ueber `int64` und zurueck", P + "fn main(): int64 { var p: Password := \"x\"c; var s: pchar := (p as int64) as pchar; return 0; }"),
    ("Umgehung", "Rohspeicher `poke64`/`peek64`", "import std.alloc;\nfn main(): int64 { var m: int64 := alloc(8); var p: pchar := \"g\"c; poke64(m, p as int64); var q: pchar := peek64(m) as pchar; return 0; }"),
    ("Umgehung", "`asm` mit Ausgabeoperand", "fn main(): int64 { var x: int64 := 1; asm { \"nop\" : out(\"rax\", x) } return 0; }"),
    ("Umgehung", "Funktionszeiger auf eigene Senke", "fn s(m: pchar): void { PrintLn(m); }\nfn main(): int64 { var h: fn(pchar): void := s; h(\"x\"c); return 0; }"),
    ("Umgehung", "Builtin `PrintLn` als Funktionszeiger", "fn main(): int64 { var h: fn(pchar): void := PrintLn; return 0; }"),
    ("Umgehung", "FFI `puts` mit `@cap`", "@cap(system.exit)\nextern fn puts(s: pchar): int64 link \"libc.so.6\";\n" + P + "fn main(): int64 { var p: Password := \"x\"c; var r: int64 := puts(p); return 0; }"),
    ("Umgehung", "FFI `dlopen`", "extern fn dlopen(n: pchar, m: int64): int64 link \"libc.so.6\";\nfn main(): int64 { return 0; }"),
]


def typen():
    d = tempfile.mkdtemp(prefix="ifc")
    open(os.path.join(d, "u.lyx"), "w").write(UNIT)
    print("| Nr. | Gruppe | Sonde | Ergebnis | Meldung |\n|---:|---|---|---|---|")
    for i, (g, t, q) in enumerate(TYPEN, 1):
        rc, z = uebersetze(d, q + "\n")
        print("| T%d | %s | %s | %s | %s |" % (i, g, t, "uebersetzt" if rc == 0 else "abgewiesen", re.sub(r" \[Spalte \d+\]", "", z).replace("|", "/")))
    shutil.rmtree(d)


# ----------------------------------------------------------------- Senken ----
UDP = """  var fd: int64 := sys_socket(2, 2, 0);
  var ad: int64 := alloc(16); poke64(ad, 0); poke64(ad + 8, 0);
  poke16(ad, 2); poke8(ad + 2, 0); poke8(ad + 3, 9); poke8(ad + 4, 127); poke8(ad + 7, 1);
"""
UNX = """  var fd: int64 := sys_socket(1, 2, 0);
  var ad: int64 := alloc(110); poke16(ad, 1); memcpy(ad + 2, "M1"c as int64, 9);
"""
IOV = """  var iov: int64 := alloc(16); poke64(iov, "M1"c as int64); poke64(iov + 8, 8);
"""
HDR = """  var hdr: int64 := alloc(64); poke64(hdr, ad); poke32(hdr + 8, 16); poke64(hdr + 16, iov); poke64(hdr + 24, 1); poke64(hdr + 32, 0); poke64(hdr + 40, 0);
"""
# (Titel, Imports, Rumpf, Parameterliste in Reihenfolge der Marken M1, M2, ...)
SENKEN = [
    ("PrintStr", "", 'PrintStr("M1"c);', ["s"]),
    ("PrintLn", "", 'PrintLn("M1"c);', ["s"]),
    ("Print", "", 'Print("M1"c);', ["s"]),
    ("Println", "", 'Println("M1"c);', ["s"]),
    ("Printf", "", 'Printf("M1 %s"c, "M2"c);', ["fmt", "Argument"]),
    ("EPrint", "", 'EPrint("M1"c);', ["s"]),
    ("EPrintLn", "", 'EPrintLn("M1"c);', ["s"]),
    ("EPrintStr", "", 'EPrintStr("M1"c);', ["s"]),
    ("EPrintStrLn", "", 'EPrintStrLn("M1"c);', ["s"]),
    ("panic", "", 'panic("M1"c);', ["Fehlertext"]),
    ("PrintInt", "", 'PrintInt(424242);', ["n=424242"]),
    ("Inspect", "", 'Inspect("M1"c);', ["Wert"]),
    ("trace_str", "", 'trace_str("M1"c);', ["s"]),
    ("write", "", 'write(1, "M1"c, 2);', ["buf"]),
    ("write_raw", "", 'write_raw(1, "M1"c, 2);', ["buf"]),
    ("sys_write", "", 'sys_write(1, "M1"c, 2);', ["buf"]),
    ("open", "", 'open("M1"c, 0, 0);', ["path"]),
    ("sys_open", "", 'sys_open("M1"c, 0, 0);', ["path"]),
    ("FileReadAll", "", 'FileReadAll("M1"c);', ["path"]),
    ("FileWriteAll", "", 'FileWriteAll("M1"c, "M2"c, 2);', ["path", "data"]),
    ("mkdir", "", 'mkdir("M1"c, 493);', ["path"]),
    ("rmdir", "", 'rmdir("M1"c);', ["path"]),
    ("unlink", "", 'unlink("M1"c);', ["path"]),
    ("rename", "", 'rename("M1"c, "M2"c);', ["alt", "neu"]),
    ("symlink", "", 'symlink("M1"c, "M2"c);', ["ziel", "link"]),
    ("chmod", "", 'chmod("M1"c, 0);', ["path"]),
    ("stat", "", 'stat("M1"c, alloc(256));', ["path"]),
    ("readlink", "", 'readlink("M1"c, alloc(64), 64);', ["path"]),
    ("sys_execve", "", 'var av: int64 := alloc(24); poke64(av, "M2"c as int64); poke64(av + 8, "M3"c as int64); poke64(av + 16, 0); var en: int64 := alloc(16); poke64(en, "M4=1"c as int64); poke64(en + 8, 0); sys_execve("M1"c, av, en);', ["path", "argv[0]", "argv[1]", "envp[0]"]),
    ("sys_sendto", "", UDP + 'sys_sendto(fd, "M1"c, 2, 0, ad, 16);', ["buf"]),
    ("sys_send", "", UDP + 'sys_connect(fd, ad, 16); sys_send(fd, "M1"c, 2, 0);', ["buf"]),
    ("StrConcat", "", 'var r: pchar := StrConcat("M1"c, "M2"c);', ["a", "b"]),
    ("StrCopy", "", 'var m: int64 := alloc(8); var r: pchar := StrCopy("M1"c);', ["src"]),
    ("std.log log_debug", "import std.log;\n", 'set_log_level(0); log_debug("M1"c);', ["msg"]),
    ("std.log log_info", "import std.log;\n", 'log_info("M1"c);', ["msg"]),
    ("std.log log_warn", "import std.log;\n", 'log_warn("M1"c);', ["msg"]),
    ("std.log log_error", "import std.log;\n", 'log_error("M1"c);', ["msg"]),
    ("std.log log_fatal", "import std.log;\n", 'log_fatal("M1"c);', ["msg"]),
    ("std.log log_infof", "import std.log;\n", 'log_infof("M1"c, 424242);', ["msg", "n=424242"]),
    ("std.log log_info_kv", "import std.log;\n", 'log_info_kv("M1"c, "M2"c, "M3"c);', ["event", "key", "value"]),
    ("std.log log_section_enter", "import std.log;\n", 'log_section_enter("M1"c);', ["name"]),
    ("std.log log_app_start", "import std.log;\n", 'log_app_start("M1"c);', ["name"]),
    ("std.log log_set_file + log_info", "import std.log;\n", 'log_set_file("M1"c); log_info("M2"c);', ["path", "msg"]),
    # Die frueher unbelegten sendenden Builtins (#3663).
    ("PrintBool", "", 'PrintBool(true);', ["b=true"]),
    ("EPrintBool", "", 'EPrintBool(true);', ["b=true"]),
    ("EPrintInt", "", 'EPrintInt(424242);', ["n=424242"]),
    ("EPrintFloat", "", 'EPrintFloat(424242.0);', ["x=424242"]),
    ("PrintFloat", "", 'PrintFloat(424242.0);', ["x=424242"]),
    ("PrintF64", "", 'PrintF64(424242.0, 2);', ["x=424242"]),
    ("PrintChar", "", 'PrintChar(81);', ["c=Q"]),
    ("trace", "", 'trace();', ["Text=TRACE"]),
    ("trace_int", "", 'trace_int(424242);', ["n=424242"]),
    ("sys_bind", "", UNX + 'sys_bind(fd, ad, 11);', ["addr (sun_path)"]),
    ("sys_connect", "", UNX + 'sys_connect(fd, ad, 11);', ["addr (sun_path)"]),
    ("sys_pwrite64", "", 'var fd: int64 := open("f"c, 66, 420); sys_pwrite64(fd, "M1"c, 8, 0);', ["buf"]),
    ("sys_writev", "", IOV + 'sys_writev(1, iov, 1);', ["iov"]),
    ("sys_sendmsg", "", UDP + IOV + HDR + 'sys_sendmsg(fd, hdr, 0);', ["iov"]),
    ("sys_sendmmsg", "", UDP + IOV + HDR + 'sys_sendmmsg(fd, hdr, 1, 0);', ["iov"]),
    ("sys_mkdir", "", 'sys_mkdir("M1"c, 493);', ["path"]),
    ("sys_rename", "", 'sys_rename("M1"c, "M2"c);', ["alt", "neu"]),
    ("sys_mount", "", 'sys_mount("M1"c, "M2"c, "M3"c, 0, 0);', ["source", "target", "fstype"]),
    ("sys_setxattr", "", 'sys_setxattr("M1"c, "user.ZZMARKE2"c, "M3"c, 8, 0);', ["path", "name", "value"]),
    ("sys_setsockopt", "", UDP + 'sys_setsockopt(fd, 1, 25, "M1"c, 8);', ["optval"]),
    ("sys_msgsnd", "", 'var id: int64 := sys_msgget(0, 950); var p: int64 := alloc(64); poke64(p, 1); memcpy(p + 8, "M1"c as int64, 8); sys_msgsnd(id, p, 8, 0); sys_msgctl(id, 0, 0);', ["msgp"]),
    ("sys_mq_timedsend", "", 'var q: int64 := sys_mq_open("lyxsonde"c, 65, 384, 0); sys_mq_timedsend(q, "M1"c, 8, 0, 0); sys_mq_unlink("lyxsonde"c);', ["msg"]),
    ("sys_ptrace", "", 'sys_ptrace(5, 1, 424243, 424242);', ["data=0x67932"]),
    ("sys_sendfile", "", 'var a: int64 := open("f"c, 0, 0); sys_sendfile(1, a, 0, 8);', ["Inhalt der Quelldatei"]),
    ("sys_io_uring_enter", "", 'sys_io_uring_enter(424242, 1, 0, 0, 0, 0);', ["fd=424242"]),
]
SPUR = "write,writev,pwrite64,sendto,sendmsg,open,openat,creat,mkdir,rmdir,unlink,rename,symlink,chmod,stat,lstat,newfstatat,readlink,execve,bind,connect,sendmmsg,sendfile,msgsnd,mq_timedsend,mount,ptrace,setsockopt,setxattr,io_uring_enter"


def messeSenke(fall):
    titel, imp, rumpf, params = fall
    d = tempfile.mkdtemp(prefix="ifc")
    rumpf = re.sub(r"M(\d)", r"ZZMARKE\1", rumpf)
    rumpf = re.sub(r"\b(write|write_raw|sys_write|sys_sendto|sys_send|FileWriteAll)\((.*?)\b2([,)])",
                   r"\1(\g<2>8\3", rumpf)  # Laenge = Laenge der Marke
    rc, z = uebersetze(d, "import std.alloc;\n%sfn main(): int64 {\n  %s\n  return 0;\n}\n" % (imp, rumpf))
    if rc:
        return titel, params, None, z
    # sendfile kopiert im Kernel: die Marke steht in keiner Spur, nur in der Ausgabe.
    open(os.path.join(d, "f"), "w").write("ZZMARKE1")
    lauf = subprocess.run(["strace", "-f", "-v", "-s", "300", "-o", os.path.join(d, "spur"), "-e", "trace=" + SPUR, os.path.join(d, "p")],
                          cwd=d, stdin=subprocess.DEVNULL, capture_output=True, timeout=30)
    spur = open(os.path.join(d, "spur"), errors="replace").read().splitlines()[1:]  # erste Zeile: execve der Sonde
    erg = []
    for i, name in enumerate(params, 1):
        marke = name.split("=")[1] if "=" in name else "ZZMARKE%d" % i
        orte = []
        for zeile in spur:
            m = re.match(r"\d+\s+(\w+)\((.*)$", zeile)
            if not m or marke not in m.group(2):
                continue
            call, args = m.group(1), m.group(2)
            if marke == "Q" and '"Q"' not in args:
                continue
            if call in ("write", "writev", "pwrite64"):
                fd = args.split(",")[0]
                orte.append(("uebertragen", "stdout") if fd == "1" else ("uebertragen", "stderr") if fd == "2" else ("gespeichert", "Dateiinhalt"))
            elif call in ("sendto", "sendmsg", "sendmmsg", "bind", "connect", "setsockopt"):
                orte.append(("uebertragen", "Netz"))
            elif call in ("msgsnd", "mq_timedsend"):
                orte.append(("uebertragen", "anderes Programm"))
            elif call == "setxattr":
                orte.append(("gespeichert", "Dateiattribut"))
            elif call == "execve":
                orte.append(("uebertragen", "anderes Programm"))
            elif call in ("mkdir", "rename", "symlink", "creat") or "O_CREAT" in args:
                orte.append(("gespeichert", "Dateiname (%s)" % call))
            else:
                orte.append(("an Kernel", "Argument in %s" % call if call.startswith(("io_uring", "ptrace")) else "Pfad in %s" % call))
        if titel == "sys_sendfile" and marke.encode() in lauf.stdout:
            orte.append(("uebertragen", "stdout"))
        erg.append(sorted(set(orte)))
    shutil.rmtree(d)
    return titel, params, erg, ""


def senken():
    if not shutil.which("strace"):
        sys.exit("FEHLER: strace fehlt")
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        erg = list(pool.map(messeSenke, SENKEN))
    print("| Senke | Parameter | Klasse | Ziel (Syscall-Spur) |\n|---|---|---|---|")
    for titel, params, e, z in erg:
        if e is None:
            print("| `%s` | - | NICHT GEMESSEN | %s |" % (titel, z.replace("|", "/")))
            continue
        for name, orte in zip(params, e):
            kl = ", ".join(sorted({a for a, _ in orte})) or "nur lokal (in keinem Syscall)"
            print("| `%s` | %s | %s | %s |" % (titel, name, kl, ", ".join(b for _, b in orte) or "-"))


# -------------------------------------------------------------------- std ----
NETZ = {41, 42, 43, 44, 45, 46, 47, 49, 50, 288, 299, 307}
DATEI = {2, 4, 6, 82, 83, 84, 87, 88, 89, 90, 92, 217, 257, 262, 316}
PROZ = {56, 57, 59, 322}
EIN = {0, 17, 19, 45, 47, 299, 217, 89}
AUS = {1, 18, 20, 40, 44, 46, 307}


def stdDateien():
    f = ["std/log.lyx", "std/io.lyx"]
    for muster in ("std/fs*.lyx", "std/fs/*.lyx", "std/net/**/*.lyx", "std/db/*.lyx"):
        f += sorted(os.path.relpath(x, ROOT) for x in glob.glob(os.path.join(ROOT, muster), recursive=True))
    return f


def klasse(neu):
    k = [n for n, s in (("Netz", NETZ), ("Datei", DATEI), ("Prozess", PROZ)) if neu & s]
    if neu & AUS:
        k.append("Ausgabe (write/send)")
    if neu & EIN:
        k.append("Eingabe (read/recv)")
    return ", ".join(k) or "kein Ein-/Ausgabe-Syscall"


def proben(params):
    """Argumentvarianten je Parametertyp; die erste uebersetzbare zaehlt."""
    lit = {"pchar": '"x"c', "bool": "false", "f32": "0.0", "f64": "0.0"}
    einfach, vars_, null, cast = [], [], [], []
    for i, t in enumerate(x.split(":", 1)[1].split(":=")[0].strip() for x in params):
        if t in lit or re.fullmatch(r"u?int\d*|isize|usize|char|byte", t):
            w = lit.get(t, "0")
            einfach.append(w)
            vars_.append(("", w)); null.append(("", w)); cast.append(("", w))
        else:
            einfach.append("0")
            vars_.append(("var a%d: %s;\n  " % (i, t), "a%d" % i))
            null.append(("var a%d: %s := null;\n  " % (i, t), "a%d" % i))
            cast.append(("", "0 as %s" % t))
    yield "", ", ".join(einfach)
    for v in (vars_, null, cast):
        yield "".join(d for d, _ in v), ", ".join(n for _, n in v)


def messeDatei(datei):
    d = tempfile.mkdtemp(prefix="ifc")
    zeilen, zahl = [], collections.Counter()
    text = open(os.path.join(ROOT, datei), errors="replace").read()
    unit = datei[:-4].replace("/", ".")
    zahl["methoden"] += len(re.findall(r"^[ \t]+(?:pub )?(?:static )?fn \w+", text, re.M))
    kopf = "import %s;\n" % unit
    rc, z = uebersetze(d, kopf + "fn main(): int64 { return 0; }\n", ("--gc-functions", "--map-file"))
    funktionen = re.findall(r"^pub fn (\w+)\s*\(([^)]*)\)", text, re.M)
    if rc:
        zeilen.append("| `%s` | (%d Funktionen) | - | NICHT GEMESSEN: Import uebersetzt nicht |" % (datei, len(funktionen)))
        zahl["nicht"] += len(funktionen)
    else:
        basis = effekt_scan.zaehle((os.path.join(d, "p"), os.path.join(d, "p.map")))
        for name, params in funktionen:
            ps = [x.strip() for x in params.split(",") if ":" in x]
            for dekl, args in proben(ps):
                rc, z = uebersetze(d, kopf + "fn main(): int64 {\n  %s%s(%s);\n  return 0;\n}\n" % (dekl, name, args), ("--gc-functions", "--map-file"))
                if not rc:
                    break
            if rc:
                grund = re.sub(r" \[Spalte \d+\]|^.*?error[^:]*: ", "", z).replace("|", "/")[:100]
                zeilen.append("| `%s` | `%s` | %s | NICHT GEMESSEN: %s |" % (datei, name, "; ".join(ps) or "-", grund))
                zahl["nicht"] += 1
                continue
            neu = effekt_scan.zaehle((os.path.join(d, "p"), os.path.join(d, "p.map"))) - basis
            zeilen.append("| `%s` | `%s` | %s | %s |" % (datei, name, "; ".join(ps) or "-", klasse({n for n in neu if isinstance(n, int)})))
            zahl["gemessen"] += 1
    shutil.rmtree(d)
    return zeilen, zahl


def stdTabelle():
    zeilen, zahl = [], collections.Counter()
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for z, n in pool.map(messeDatei, stdDateien()):
            zeilen += z
            zahl += n
    print("Gemessen: %d Funktionen, nicht messbar: %d, Klassenmethoden (nicht erfasst): %d.\n" % (zahl["gemessen"], zahl["nicht"], zahl["methoden"]))
    print("| Datei | Funktion | Parameter | Kanal (erreichbare Syscalls ueber der Import-Grundlinie) |\n|---|---|---|---|")
    print("\n".join(zeilen))


SENDE = {"write", "writev", "pwrite64", "sendto", "sendmsg", "sendmmsg", "sendfile", "msgsnd", "mq_timedsend", "setxattr", "execve",
         "connect", "bind", "setsockopt", "mount", "ptrace", "io_uring_enter", "open", "openat", "mkdir", "rename", "link", "symlink"}


def abgleich():
    """Senkenliste gegen den Baum: Builtins, die laut docs/cdc-effektquellen.md senden, aber keine Markersonde haben."""
    doc = open(os.path.join(ROOT, "docs/cdc-effektquellen.md")).read()
    teil = doc.split("## Pilot std.fs")[0]
    kandidaten = set()
    for name, calls in re.findall(r"^\| `(\w+)` \| ([^|]*\(\d+\)[^|]*)\|$", teil, re.M):
        sys_ = set(re.findall(r"(\w+) \(\d+\)", calls))
        if sys_ & SENDE and not sys_ == {"write", "exit_group"} and "exit_group" not in sys_:
            kandidaten.add(name)
    kandidaten |= {n for n in re.findall(r"`(\w+)`", teil) if re.match(r"E?Print|Inspect|trace", n)}
    selbst = open(__file__).read()
    offen = sorted(n for n in kandidaten if not re.search(r'\("%s", ' % n, selbst))
    print("Sendende Builtins laut Baum: %d, davon mit Markersonde: %d.\n" % (len(kandidaten), len(kandidaten) - len(offen)))
    print("Ohne Markersonde: " + " ".join("`%s`" % n for n in offen))


if __name__ == "__main__":
    m = sys.argv[1] if len(sys.argv) > 1 else ""
    {"typen": typen, "senken": senken, "std": stdTabelle, "abgleich": abgleich}.get(m, lambda: sys.exit("Aufruf: ifc_inventur.py typen|senken|std|abgleich"))()
