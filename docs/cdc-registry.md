# Capability-Registry: was je Name durchgesetzt wird (#3665)

Diese Referenz zeigt für jeden Namen, was das erzeugte Programm unter Linux x86-64 wirklich erlaubt.
Die Tabellen stammen aus dem Erzeugnis, nicht aus der Dokumentation.
Status: Entwurf, Fachprüfung offen.

## Messweg

1. `tools/cap_inventur.py` übersetzt je Name ein Programm mit `@capabilities([<name>])`.
2. Ein Lauf unter `strace -v` liefert den installierten seccomp-Filter und die Landlock-Regeln.
3. Das Werkzeug wertet den Filter je Syscall-Nummer und Argument aus.
4. Für LyxOS liest es das Feld CAPS aus dem LBF-Kopf.

Neu erzeugen: `python3 -I tools/cap_inventur.py tabelle`. Prüfen: `python3 -I tools/cap_inventur.py pruefen`.
Der Test `tests/cap_inventur_test.sh` läuft in `make test`.

## Befunde

Jeder Befund ist ein Kandidat für ein eigenes Issue.

### Ohne Landlock entfällt die Pfadbeschränkung ohne Meldung (behoben mit #3815)

Seit #3815 bricht ein Programm mit `path:` ohne Landlock vor `main` mit Meldung und Rückgabewert 126 ab. Programme ohne `path:` laufen weiter (nur seccomp). Die Tabelle unten zeigt den früheren Befund. Gilt nur für x86-64 Linux, nur dort gibt es Landlock.

Probe: `@capabilities([fs.read(path: "/usr/include")])`, dann `open("/etc/hostname")`.

| Lauf | Ergebnis |
|---|---|
| Kernel mit Landlock | Öffnen verweigert |
| `strace -e inject=landlock_create_ruleset:error=ENOSYS` | Datei geöffnet, keine Meldung |
| wie oben mit `EOPNOTSUPP` | Datei geöffnet, keine Meldung |

Der seccomp-Filter bleibt dabei aktiv.

### `grant` prüft die ganze Unit-Deklaration, `restrict` prüft nichts (restrict behoben mit #3816)

Seit #3816 weist `restrict` ab, wenn das Modul (gekappt auf den Parent) etwas deklariert, das die restrict-Liste nicht nennt: `restrict schliesst nicht aus, was das Modul deklariert: <name>`.

Probe: Unit mit `@capabilities([fs.read, fs.write])`, Funktionen `nurLesen` und `schreiben`.

| Import und Aufruf | Rechte von `main` | Ergebnis |
|---|---|---|
| `grant [fs.read]`, nur `nurLesen` | `fs.read, fs.write` | Fehler: `grant fuehrt nicht, was das Modul deklariert: fs.write` |
| `grant [fs.read, fs.write]`, nur `nurLesen` | `fs.read, fs.write` | übersetzt |
| `grant [fs.read, fs.write]` | `fs.read` | Fehler: `grant enthaelt Capability die nicht in Parent-Capabilities ist` |
| ohne `grant`, `schreiben` | `fs.read` | zwei Warnungen, Lauf endet mit SIGSYS |
| `restrict [fs.read]`, `schreiben` | `fs.read, fs.write` | übersetzt, Schreiben gelingt |

Die Prüfung arbeitet also auf der Deklaration, nicht auf den erreichbaren Funktionen (Konzept 6.1a).

### Argumente (Stand #4023)

Die Wirkung gilt nur für x86-64 Linux ohne `--capabilities=compat`.
Jede nicht durchsetzbare Angabe meldet der Compiler beim Übersetzen.
Angaben in importierten Units wirken nicht und werden gemeldet.
Angaben an `extern fn`, an Methoden und an `@uses_caller_cap` wirken nicht und werden gemeldet.
Unbekannte Argumentnamen weist der Compiler auch dort ab.
An Methoden weist er auch unbekannte Capability-Namen ab.
An `extern fn` bleiben unbekannte Capability-Namen (zum Beispiel `system.ffi`) gültig.
Eine `fs.*`-Capability ohne `path:` gibt ihre Rechte überall frei.
Trägt ein `path:` dieselben Rechte, meldet der Compiler das.
Beispiel: Neben `fs.exec` bleibt Lesen trotz `fs.read(path:)` überall offen.
Das ist eine Grenze von Landlock: `execve` verlangt Ausführen **und** Lesen an der Datei
(gemessen mit Linux 7.0: eine Regel `/` nur mit `EXECUTE` verweigert auch den Start eines
statischen Programms). Ausführen überall heißt deshalb Lesen überall.
Höchstgrenzen: 32 `port:`/`host:`, 16 `process.exec(path:)`, 32 `fs.*(path:)`. Mehr Angaben sind ein Fehler.
Nachweis: `tests/capability_args_wirkung_3890_test.sh`, `tests/capability_args_rest_4023_test.sh`.

| Angabe | Wirkung | Grenze |
|---|---|---|
| `path:` an `fs.*` | Landlock-Regel je Pfad | `fs.perm`: keine Wirkung, Meldung |
| `port:` an `network.tcp.connect`, `network.tcp.bind`, `network.udp.bind`, `network.udp.connect` | der Proxy prüft den Port vor `connect`, `bind` und `listen` | |
| `host:` an denselben vier Namen | der Proxy prüft ein IPv4- oder IPv6-Literal oder -Netz | Rechnername und Zonenkennung (`%eth0`): abgewiesen (#4116) |
| `port:`, `host:` an `network.udp.connect` neben `network.udp.bind`, `network.unix` oder `network.raw` | keine, Meldung | diese Namen erlauben Senden an jede Adresse |
| `port:`, `host:` an `network.unix`, `network.raw` | keine, Meldung | ein Rechnername als `host:` wird abgewiesen (#4116) |
| `process.exec(path:)` | der Proxy startet nur genau diese Zeichenkette | absolut; kein Vergleich der Datei hinter dem Pfad; neben `fs.exec` umgehbar, Meldung |
| `bus:`, `cs:` | wählen die Gerätedatei der Landlock-Regel | |
| `pin:` | abgewiesen (#4116) | die Leitung steht hinter einem Zeiger im `ioctl`; `hardware.gpio` gibt `/dev/gpiochip0` frei |
| `chip:` an `hardware.gpio` | wählt `/dev/gpiochipN` der Landlock-Regel | ohne Angabe Chip 0 (#4127) |
| `vendor:`, `product:` | beim Start eine Landlock-Regel je passendem Geräteknoten, `/dev/bus/usb` bleibt nur auflistbar | nur Ganzzahlliterale; siehe unten |

Mehrere Angaben desselben Namens vereinigen sich.
Steht ein Name mit `path:` und zugleich ohne Argument da, bricht die Übersetzung mit `CDC005` ab.
Eine Angabe ohne durchsetzbare Einschränkung hält das ganze Recht offen.
Ist `network.tcp.connect` eingeschränkt, sperrt der Filter `MSG_FASTOPEN`.
Ist `network.tcp.bind` eingeschränkt, führt der Proxy auch `listen` aus.

Ist `network.udp.connect` eingeschränkt, gilt:

- `sys_sendto` mit Zieladresse verbindet zuerst über den Proxy und sendet dann. Eine verbotene Adresse ergibt `-EACCES`.
- Der Socket bleibt mit dieser Gegenstelle verbunden. Er empfängt danach nur von ihr.
- Teilen sich zwei Threads einen Socket für verschiedene Ziele, können die Datagramme das Ziel tauschen.
- Ein anderes `sendto` mit Adresse, `sendmsg` und `sendmmsg` beenden den Prozess mit `SIGSYS`.
- `close` und `dup2` auf den Deskriptor 1019 des Proxys ergeben `-EBADF`.

Für `vendor:` und `product:` an `hardware.usb` gilt:

- Mehrere Angaben vereinigen sich. Ein `hardware.usb` ohne Angabe öffnet ganz `/dev/bus/usb`, der Compiler meldet das.
- Zugelassen sind nur Geräte, die beim Programmstart vorhanden sind. Ein später gestecktes oder neu gestecktes Gerät bleibt gesperrt.
- Eine `fs.*`-Capability ohne `path:` oder mit `path:` über `/` oder `/dev` öffnet die Knoten trotzdem. Der Compiler meldet das.

Nachweis: `tests/usb_filter_4023_test.sh`.

Landlock kann Ports seit ABI 4 beschränken (Messrechner: ABI 8), aber nur für TCP und ohne Adresse.
Den Verbindungsaufbau führt der Proxy aus. Deshalb prüft der Proxy.

Die `/`-Regel trägt neben einem `path:` nur noch die Rechte der `fs.*`-Namen ohne `path:`.

### Hardware-Rechte und `open`

`hardware.gpio`, `hardware.i2c`, `hardware.spi` und `hardware.usb` erlauben `open`, `read` und `close`.
Landlock begrenzt den Zugriff auf den Gerätepfad.
`O_CREAT` braucht weiter `fs.create`, `O_TRUNC` braucht `fs.write`.
Ohne Landlock bricht das Programm beim Start ab.
`hardware.block` nennt keinen Gerätepfad und erlaubt `open` nicht. Der Compiler meldet das.

### Hardware-Regeln hängen am Gerät des Laufs

Landlock öffnet `/dev/<Gerät>` erst beim Start.
Fehlt das Gerät, entsteht keine Regel. Die Spalte nennt das für den Messrechner.

### Weitere Beobachtungen

- `hardware.gpio`, `.i2c`, `.spi` und `.usb` geben nur `ioctl` des eigenen Typs frei (`0xB4`, `0x07`, `0x6B`, `0x55`; #3890).
- `fs.create` gab `open` und `openat` mit beliebigen Flags frei (behoben mit #3816: Schreibzugriff nur mit `fs.write`, Anlegen nur mit `fs.create`; `fs.read` lässt weder `O_CREAT` noch `O_TRUNC` zu).
- Der Filter des Proxy-Kindprozesses ist für alle vier Netznamen mit Proxy gleich. Mit `port:` oder `host:` kommt `getsockopt` hinzu, bei eingeschränktem `network.tcp.bind` auch `getsockname`.

## Gemessene Tabelle

Erzeugt von `tools/cap_inventur.py tabelle` -- lyxc 1.3.11E, Quellstand 1df2070d0 mit den Änderungen aus #3890, Kernel 7.0.0-48-generic.

Grundlinie `@capabilities([system.exit])`: 26 Syscalls erlaubt: write, mmap, munmap, brk, rt_sigaction, rt_sigreturn, getpid, exit, uname, getuid, getgid, geteuid, getegid, getppid, prctl, arch_prctl, gettid, futex, exit_group, prlimit64, getcpu, getrandom, futex_waitv, futex_wake, futex_wait, futex_requeue.
Landlock der Grundlinie: handled=WRITE_FILE+READ_FILE, Regeln=-; lyxos-CAPS=0x0.

| ID | Name | implizit | seccomp: zusaetzlich zur Grundlinie (gemessen) | Landlock-Regel(n) | Proxy | lyxos CAPS | Argumente: Wirkung |
|---:|---|---|---|---|---|---|---|
| 0 | `system.exit` | ja | **nichts** | - | - | 0 (still) | - |
| 1 | `system.memory.heap` | ja | **nichts** | - | - | 0 (still) | - |
| 2 | `system.memory.stack` | ja | **nichts** | - | - | 0 (still) | - |
| 3 | `system.time` | - | nanosleep, clock_gettime, clock_nanosleep | - | - | 0 (still) | - |
| 4 | `system.env` | - | **nichts** | - | - | 0 (Warnung) | - |
| 5 | `system.rand` | - | **nichts** | - | - | 0 (still) | - |
| 6 | `system.unsafe.format_string` | - | **nichts** | - | - | 0 (Warnung) | - |
| 7 | `fs.read` | - | read, open [bedingt(arg1=0x0/0x4/0x8/0xc/0x24/0x28/0x3c)], close, fstat, lseek, pread64, readv, sendfile, fcntl [bedingt(arg1=0x1/0x2/0x3/0x4/0x5/0x6/0x7/0x24)], getcwd, readlink, openat [bedingt(arg2=0x0/0x4/0x8/0xc/0x24/0x28/0x3c)], newfstatat, readlinkat | /:READ_FILE+READ_DIR | - | 0x1 | path: Landlock |
| 8 | `fs.write` | - | read, open [bedingt(arg1=0x0/0x1/0x2/0x3/0x4/0x5/0x6/0x7)], close, fstat, lseek, pread64, pwrite64, writev, fcntl [bedingt(arg1=0x1/0x2/0x3/0x4/0x5/0x6/0x7/0x24)], fsync, fdatasync, truncate, ftruncate, sync, openat [bedingt(arg2=0x0/0x1/0x2/0x3/0x4/0x5/0x6/0x7)], newfstatat, fallocate | /:WRITE_FILE+READ_DIR | - | 0x2 | path: Landlock |
| 9 | `fs.create` | - | open [bedingt(arg1=0x0/0xc/0x3c/0x58/0x68/0x6c/0x1c8)], mkdir, creat, symlink, openat [bedingt(arg2=0x0/0xc/0x3c/0x58/0x68/0x6c/0x1c8)], mkdirat, symlinkat, memfd_create | /:READ_DIR+MAKE_DIR+MAKE_REG+MAKE_SYM | - | 0 (Warnung) | path: Landlock |
| 10 | `fs.delete` | - | rmdir, unlink, unlinkat | /:READ_DIR+REMOVE_DIR+REMOVE_FILE | - | 0 (Warnung) | path: Landlock |
| 11 | `fs.meta` | - | stat, lstat, access, statfs, getdents64, newfstatat, statx | /:READ_DIR | - | 0 (Warnung) | path: Landlock |
| 12 | `fs.exec` | - | execveat | /:EXECUTE+READ_FILE+READ_DIR | - | 0 (Warnung) | path: Landlock |
| 13 | `memory.mmap` | - | mprotect, mremap, msync, mincore, madvise | - | - | 0 (Warnung) | - |
| 14 | `memory.lock` | - | mlock, munlock, mlockall | - | - | 0 (Warnung) | - |
| 15 | `network.tcp.bind` | - | read, close, accept, sendto, recvfrom, sendmsg, recvmsg, shutdown, listen, getsockname, getpeername, socketpair, setsockopt, getsockopt, accept4, recvmmsg, sendmmsg | - | ja | 0x4 | host: Proxy, port: Proxy |
| 16 | `network.tcp.connect` | - | close, sendto, recvfrom, sendmsg, recvmsg, shutdown, getsockname, getpeername, socketpair, setsockopt, getsockopt, recvmmsg, sendmmsg | - | ja | 0x4 | host: Proxy, port: Proxy |
| 17 | `network.udp.bind` | - | close, sendto, recvfrom, sendmsg, recvmsg, shutdown, getsockname, getpeername, socketpair, setsockopt, getsockopt, recvmmsg, sendmmsg | - | ja | 0x4 | host: Proxy, port: Proxy |
| 18 | `network.udp.connect` | - | close, sendto, recvfrom, sendmsg, recvmsg, shutdown, getsockname, getpeername, socketpair, setsockopt, getsockopt, recvmmsg, sendmmsg | - | ja | 0x4 | host: Proxy, port: Proxy |
| 19 | `network.unix` | - | close, socket [bedingt(arg0=0x1)], connect, accept, sendto, recvfrom, sendmsg, recvmsg, shutdown, bind, listen, getsockname, getpeername, socketpair, setsockopt, getsockopt, accept4, recvmmsg, sendmmsg | - | - | 0x4 | host: ohne Wirkung, port: ohne Wirkung |
| 20 | `network.raw` | - | socket [bedingt(arg0=0x2&arg1=0x3 oder arg0=0x11&arg1=0x3)] | - | - | 0x4 | host: ohne Wirkung, port: ohne Wirkung |
| 21 | `hardware.gpio` | - | read, open [bedingt(arg1=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)], close, ioctl [bedingt(arg1=0xb400)], openat [bedingt(arg2=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)] | /dev/gpiochip0:(fehlt, keine Regel) | - | 0x100 | pin: abgewiesen, chip: Landlock |
| 22 | `hardware.i2c` | - | read, open [bedingt(arg1=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)], close, ioctl [bedingt(arg1=0x700)], openat [bedingt(arg2=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)] | /dev/i2c-0:EXECUTE+WRITE_FILE+READ_FILE | - | 0x100 | bus: Landlock |
| 23 | `hardware.spi` | - | read, open [bedingt(arg1=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)], close, ioctl [bedingt(arg1=0x6b00)], openat [bedingt(arg2=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)] | /dev/spidev0.0:(fehlt, keine Regel) | - | 0x100 | bus: Landlock, cs: Landlock |
| 24 | `hardware.usb` | - | read, open [bedingt(arg1=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)], close, ioctl [bedingt(arg1=0x5500)], openat [bedingt(arg2=0x0/0x1/0x2/0x3/0x9/0xb/0xc/0xd)] | /dev/bus/usb:EXECUTE+WRITE_FILE+READ_FILE+READ_DIR | - | 0x100 | vendor: Landlock, product: Landlock |
| 25 | `process.fork` | - | clone, fork, wait4 | - | - | 0x8 | - |
| 26 | `process.exec` | - | close, sendmsg, recvmsg | - | ja | 0x8 | path: Proxy |
| 27 | `process.signal` | - | rt_sigprocmask, kill, sigaltstack, tgkill | - | - | 0 (Warnung) | - |
| 28 | `process.sched` | - | sched_yield, getpriority, setpriority, sched_setscheduler, sched_setaffinity, sched_getaffinity, sched_setattr | - | - | 0 (Warnung) | - |
| 29 | `process.exit` | - | **nichts** | - | - | 0 (Warnung) | - |
| 30 | `fs.perm` | - | chmod, fchmod, chown, fchown, lchown, umask, fchownat, fchmodat | - | - | 0 (Warnung) | path: ohne Wirkung |
| 31 | `hardware.block` | - | ioctl [bedingt(arg1=0x301/0x1268/0x80081272)] | - | - | 0x40 | - |
| 32 | `system.config` | - | **nichts** | - | - | 0x80 | - |
| 33 | `ki.embed` | - | **nichts** | - | - | 0x10 | - |
| 34 | `ki.graph` | - | **nichts** | - | - | 0x20 | - |
| 35 | `audio.mic` | - | **nichts** | - | - | 0x200 | - |
| 36 | `audio.play` | - | **nichts** | - | - | 0x400 | - |
| 37 | `io.wait` | - | read, poll, rt_sigprocmask, select, epoll_wait, epoll_ctl, pselect6, ppoll, epoll_pwait, timerfd_create, timerfd_settime, timerfd_gettime, signalfd4, eventfd2, epoll_create1, epoll_pwait2 | - | - | 0 (Warnung) | - |
| 38 | `io.fd` | - | pipe, dup, dup2, dup3, pipe2 | - | - | 0 (Warnung) | - |
| 39 | `system.tty` | - | ioctl [bedingt(arg1=0x5401/0x5402/0x5403/0x5404/0x5413/0x5414)] | - | - | 0 (Warnung) | - |
| 40 | `process.privileges` | - | setuid, setgid, setpgid, getpgrp, setsid, capget, capset, pidfd_send_signal, pidfd_open, pidfd_getfd | - | - | 0 (Warnung) | - |
| 41 | `system.namespace` | - | chroot, mount, umount2, unshare, setns | - | - | 0 (Warnung) | - |
| 42 | `system.admin` | - | reboot, sethostname | - | - | 0 (Warnung) | - |
| 43 | `ipc.shm` | - | shmget, shmat, shmctl, shmdt | - | - | 0 (Warnung) | - |
| 44 | `ipc.queue` | - | msgget, msgsnd, msgrcv, msgctl, mq_open, mq_unlink, mq_timedsend, mq_timedreceive, mq_getsetattr | - | - | 0 (Warnung) | - |
| 45 | `ipc.sem` | - | semget, semop, semctl | - | - | 0 (Warnung) | - |
| 46 | `fs.xattr` | - | setxattr, fsetxattr, getxattr, fgetxattr, listxattr, flistxattr, removexattr, fremovexattr | - | - | 0 (Warnung) | - |
| 47 | `fs.watch` | - | inotify_add_watch, inotify_rm_watch, inotify_init1 | - | - | 0 (Warnung) | - |
| 48 | `fs.cwd` | - | chdir | - | - | 0 (Warnung) | - |
| 49 | `debug.trace` | - | ptrace, perf_event_open | - | - | 0 (Warnung) | - |
| 50 | `kernel.bpf` | - | bpf, io_uring_setup, io_uring_enter, io_uring_register | - | - | 0 (Warnung) | - |
| 51 | `ui.notify` | - | **nichts** | - | - | 0x800 | - |

### Filter des Proxy-Kindprozesses (1 verschiedene)

* bei `network.tcp.bind`, `network.tcp.connect`, `network.udp.bind`, `network.udp.connect`: read, write, close, poll, mmap, munmap, brk, rt_sigaction, rt_sigreturn, socket, connect, accept, sendto, recvfrom, sendmsg, recvmsg, bind, listen, exit, prctl, futex, exit_group, accept4, prlimit64

### Abweichungen (Aufzaehlungen und Messung)

| Art | Name | Befund |
|---|---|---|

Die Spalte „lyxos CAPS“ zeigt `0 (Warnung)`, wenn der Compiler eine Meldung ausgibt.
LyxOS selbst wurde nicht gestartet; gemessen ist nur das Feld im Erzeugnis.
