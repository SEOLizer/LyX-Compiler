# Lyx Capability-Based Security (LCBS)

> **Version:** 3.0 · **Ab:** lyxc v0.9.9B · **Plattform:** Linux x86-64 (Kernel ≥ 5.13)

---

## 1. Überblick

LCBS ist das Sicherheitsmodell von Lyx. Es setzt das **Zero-Privilege-Prinzip** um:

> Ein Lyx-Programm besitzt standardmäßig **keinerlei Rechte**.
> Alle Ressourcenzugriffe müssen im Quellcode explizit deklariert werden.

Der Compiler erzwingt diese Deklarationen auf zwei Ebenen:

| Ebene | Zeitpunkt | Was wird geprüft |
|-------|-----------|-----------------|
| Sprache | Compile-Zeit | `@capabilities`-Annotation, Grant-Validierung, `@uses_caller_cap`-Aufrufstellen |
| Runtime | Prozessstart | Kernel-seitige Durchsetzung vor `main()` |

Ein Programm ohne `@capabilities`-Annotation läuft ohne jede Einschränkung und bekommt einen niedrigen Security-Score.

---

## 2. Schnellstart

### 2.1 Einfaches Programm ohne Capabilities

```lyx
// Keinerlei OS-Ressourcen deklariert.
// Implizit immer aktiv: system.exit, system.memory.heap
fn main(): int64 {
  PrintLn("Hello, secure world!");
  return 0;
}
```

### 2.2 Programm mit Dateizugriff

```lyx
@capabilities([fs.read])
fn main(): int64 {
  // Darf Dateien lesen; Schreiben ist vollständig blockiert
  return 0;
}
```

```bash
lyxc my_program.lyx -o my_program
```

### 2.3 Netzwerk + Hardware

```lyx
@capabilities([
  network.tcp.connect,
  hardware.gpio
])
fn main(): int64 {
  // Darf TCP-Verbindungen aufbauen und GPIO steuern
  return 0;
}
```

---

## 3. Capability-Hierarchie

### 3.1 Implizite Capabilities (immer aktiv)

Sie brauchen keine Deklaration. Wer sie trotzdem nennt, schaltet wie mit jedem
Namen die Sandbox ein; der Filter ist derselbe wie mit `system.exit` allein
(`system.rand` gibt zusätzlich `getrandom` frei).

Diese Capabilities sind in jedem Lyx-Programm automatisch aktiv:

| Capability | Beschreibung |
|-----------|-------------|
| `system.exit` | Sauberes Beenden des Prozesses |
| `system.memory.heap` | Heap-Allokation (`alloc` / `free`) |
| `system.memory.stack` | Stack-Erweiterung bei tiefer Rekursion |

### 3.2 Explizite Capabilities

#### System

| Capability | Beschreibung |
|-----------|-------------|
| `system.time` | Systemzeit lesen **und warten** (`clock_gettime`, `nanosleep`, `clock_nanosleep`) |
| `system.tty` | Terminal einstellen — `ioctl` nur mit `TCGETS`/`TCGETS2`/`TCSETS`/`TCSETSW`/`TCSETSF`/`TIOCGWINSZ`/`TIOCSWINSZ` |
| `system.env` | Umgebungsvariablen lesen (Compile-Zeit-Filter) |
| `system.rand` | Kryptographisch sichere Zufallszahlen |
| `system.unsafe.format_string` | Format-String-Funktionen (printf etc.) |

#### Dateisystem

| Capability | Beschreibung |
|-----------|-------------|
| `fs.read` | Dateien und Verzeichnisse lesen |
| `fs.write` | In Dateien schreiben |
| `fs.create` | Neue Dateien und Verzeichnisse anlegen, `memfd_create` samt Versiegeln |
| `fs.delete` | Dateien und Verzeichnisse löschen |
| `fs.meta` | Metadaten lesen (stat, Verzeichnislisting) |
| `fs.perm` | Zugriffsrechte und Eigentümer ändern (chmod, chown) |

Welche Syscalls die einzelne Capability freigibt, steht im seccomp-Generator
(`src/security/seccomp_gen.lyx`) und ist durch `tests/seccomp_filter_test.sh`
festgehalten — je Fall wird geprueft, dass der erlaubte Aufruf laeuft **und**
der nicht gewaehrte weiterhin mit `SIGSYS` stirbt.

Zwei Festlegungen, die sich nicht aus der Tabelle ergeben:

* **`rename` verlangt `fs.create` UND `fs.delete`.** Umbenennen legt am Ziel an
  und entfernt an der Quelle; mit nur einer der beiden waere es ein Weg, ohne
  `fs.delete` zu loeschen.
* **Optionen der eigenen Verbindung gehören zur Netzwerk-Capability.**
  `setsockopt`, `getsockopt`, `getsockname` und `getpeername` sind mit jeder
  `network.*`-Capability erlaubt: wer eine Verbindung aufbauen darf, darf ihre
  Puffergrößen und Zeitgrenzen einstellen und wissen, mit wem er spricht. Ohne
  `setsockopt` stirbt jeder TLS-Handshake, weil OpenSSL `TCP_ULP` setzt
  (#1193).
* **Metadaten lesen und schreiben sind getrennt.** `chmod` und `chown` hängen
  an `fs.perm`, nicht an `fs.meta` — wer nur ein Verzeichnis auflisten will,
  soll nicht stillschweigend Rechte umschreiben dürfen (#1188).
* **Eine Dateidatenbank braucht `fs.delete`.** `std.db.sqlite` mit einem Pfad
  (nicht `:memory:`) entfernt am Ende jeder Transaktion die Journaldatei;
  ohne `fs.delete` stirbt der Lauf an `unlink`, und zwar erst beim ersten
  Schreiben, nicht beim Öffnen. Das ist die Grenze, nicht eine Lücke: Löschen
  ist genau das Recht, das `fs.delete` beschreibt. Der gemessene Nachweis
  (`--seccomp-trap`, #1348) nennt `si_syscall=__NR_unlink` — ohne diesen
  Schalter ist die verworfene Nummer von aussen nicht bestimmbar (#2279).
  Nötig ist also: `fs.read, fs.write, fs.create, fs.delete`, dazu
  `system.rand` und `fs.meta`.

Immer erlaubt, ohne Capability: `exit_group`, `exit`, `brk`, `mmap(anon)`,
`munmap`, `write`, `prctl`, `prlimit64`, `futex`, Signal-Rueckkehr,
`getrandom` (Stack-Canary) sowie ein Basissatz harmloser Introspektion —
`getpid`, `gettid`, `getppid`, `getuid`, `geteuid`, `getgid`, `getegid`, `getresuid`, `getresgid`. Diese
geben Auskunft ueber den eigenen Prozess und beruehren nichts ausserhalb davon;
ohne sie ist eine extern gelinkte Bibliothek nicht benutzbar (OpenSSL ruft
`getpid` beim Init). `clock_gettime` gehoert bewusst NICHT dazu — dafuer gibt
es `system.time`, das seit #1866 auch `nanosleep` und `clock_nanosleep`
abdeckt: wer die Uhr lesen darf, darf auch warten, und ohne das Recht laesst
sich ueber `nanosleep` auch keine Zeit messen.
| `fs.exec` | Ausführbare Dateien starten |

#### Prozessrechte und Namensräume

| Capability | Beschreibung |
|-----------|-------------|
| `process.privileges` | Eigene Kennung wechseln: `setuid`, `setgid`, `setsid`, `setpgid`, `capget`/`capset`, `pidfd_*` |
| `system.namespace` | `unshare`, `setns`, `chroot`, `mount`, `umount2` |
| `system.admin` | `reboot`, `sethostname` — verändert die Maschine, nicht den eigenen Prozess |

Drei Namen statt einem, weil die Vertrauensfragen verschieden sind. Rechte
**abzugeben** (nach dem Start auf einen unprivilegierten Nutzer wechseln) ist
das gewünschte Muster — genau das ließ sich vorher nicht deklarieren, und wer
es brauchte, baute ohne `@capabilities` und verlor damit den ganzen Filter.

#### IPC

| Capability | Beschreibung |
|-----------|-------------|
| `ipc.shm` | System-V-Shared-Memory: `shmget`, `shmat`, `shmdt`, `shmctl` |
| `ipc.queue` | Nachrichtenschlangen: `msg*` (System V) und `mq_*` (POSIX) |
| `ipc.sem` | Semaphoren: `semget`, `semop`, `semctl` |

Getrennt von `memory.mmap`: gemeinsamer Speicher **zwischen Prozessen** ist
eine andere Zusage als eine anonyme Abbildung im eigenen Adressraum.

#### Beobachtung

| Capability | Beschreibung |
|-----------|-------------|
| `debug.trace` | `ptrace`, `perf_event_open` — liest fremde Prozesse |
| `kernel.bpf` | `bpf`, `io_uring_*` — lädt Code in den Kernel |

Diese beiden hängen ausdrücklich an eigenen Namen und nicht an einer
bestehenden Capability: an `process.fork` gehängt wären sie unsichtbar.

#### Ein- und Ausgabe

| Capability | Beschreibung |
|-----------|-------------|
| `io.wait` | Auf Deskriptoren warten: `poll`, `ppoll`, `select`, `epoll_*`, `eventfd2`, `signalfd4`, `timerfd_*`; dazu `rt_sigprocmask` (eigene Maske) und `read` auf bereits offene Deskriptoren (#2111) |
| `io.fd` | Deskriptoren erzeugen und verdoppeln: `pipe`, `pipe2`, `dup`, `dup2`, `dup3` |
| `fs.xattr` | Erweiterte Attribute: `getxattr`/`setxattr`/`listxattr`/`removexattr` (+ `f`-Varianten) |
| `fs.watch` | Dateiänderungen beobachten: `inotify_init1`, `inotify_add_watch`, `inotify_rm_watch` |
| `fs.cwd` | `chdir` — `getcwd` war immer erlaubt, `chdir` nicht: man durfte fragen, wo man ist, aber nicht woanders hingehen |

`io.wait` macht kein neues Objekt erreichbar — gewartet wird auf das, was das
Programm ohnehin schon hat. `eventfd`, `signalfd` und `timerfd` erzeugen
allerdings Deskriptoren, weshalb die Zusage ausdrücklich bleibt und nicht in
den impliziten Basissatz wandert.

**Signale über `signalfd` empfangen** (#2111) geht mit `io.wait` allein. Bis
1.2.14B fehlten dafür zwei Aufrufe: `rt_sigprocmask` — das Signal muss in der
eigenen Maske blockiert sein, sonst wird es am signalfd vorbei zugestellt —
hing an `process.signal`, das auch `kill` auf fremde Prozesse erlaubt, und das
`read` auf den signalfd an `fs.read`. Seitdem gilt:

* `rt_sigprocmask` steht unter `io.wait` (und weiter unter `process.signal`).
  Es wirkt nur auf den aufrufenden Thread. `rt_sigaction` war schon immer
  erlaubt (Signal-Handler, `SIG_IGN`).
* `read` steht unter `io.wait`. seccomp kann den Deskriptortyp nicht prüfen —
  das ist `read` auf **jeden offenen** Deskriptor: signalfd, eventfd, timerfd,
  aber auch stdin und geerbte Deskriptoren. Vertretbar, weil **Öffnen gesperrt
  bleibt**: `open`/`openat` gibt es nur mit `fs.read`/`fs.write`/`fs.create`,
  ein Dateisystemobjekt wird über `io.wait` also nicht erreichbar. Es ist das
  Gegenstück zu `write`, das auf jedem offenen Deskriptor implizit erlaubt
  ist. `pread64`, `readv` und `lseek` bleiben bei `fs.read`.
* `kill` und `tgkill` bleiben allein bei `process.signal`.

Festgehalten in `tests/capability_signalfd_test.sh` — mit beiden Seiten:
die Probe läuft unter `[io.wait, system.time]`, `kill`/`tgkill` auf einen
fremden Prozess und `open` sterben dort weiterhin an `SIGSYS`.

Auf `--target=lyxos` ändert sich nichts: weder `io.wait` noch
`process.signal` setzen ein CAPS-Bit, Signalmasken sind dort nicht über das
Manifest geregelt.

`fcntl` gehört **nicht** zu `io.fd`: es ist seit #1276 unter `fs.read` und
`fs.write` mit Argumentfilter freigegeben (`F_GETFD`, `F_SETFD`, `F_GETFL`,
`F_SETFL` und die Sperren).

#### Memory

| Capability | Beschreibung |
|-----------|-------------|
| `memory.mmap` | Datei-Mappings und gemeinsamer Speicher |
| `memory.lock` | Seiten fest im RAM halten |

#### Netzwerk

| Capability | Beschreibung |
|-----------|-------------|
| `network.tcp.bind` | TCP-Server (bind, listen, accept) |
| `network.tcp.connect` | TCP-Client (connect) |
| `network.udp.bind` | UDP-Empfangen |
| `network.udp.connect` | UDP-Senden |
| `network.unix` | Unix Domain Sockets |
| `network.raw` | Raw Sockets (erfordert `CAP_NET_RAW` des OS-Prozesses) |

Jede dieser Capabilities (außer `network.raw`) gibt zusätzlich die Datenübertragung auf bestehenden Sockets frei: `sendto`, `recvfrom`, `sendmsg`, `recvmsg`, `setsockopt`/`getsockopt`, `getsockname`/`getpeername`, `close`. Welche Sockets entstehen dürfen, bestimmen `socket()`, `connect()` und `bind()` der jeweiligen Capability (#2120: `sendto`/`recvfrom` fehlten bis 1.2.14C bei `network.unix` und `network.tcp.bind`).

#### Gruppen (versioniert)

Eine Gruppe steht für eine feste Liste von Rechten. Der Compiler setzt die Liste ein.
Danach verhält sich das Programm so, als stünden die Namen einzeln da.

| Gruppe | Version | Mitglieder |
|---|---:|---|
| `network` | 1 | `network.tcp.bind`, `network.tcp.connect`, `network.udp.bind`, `network.udp.connect`, `network.unix`, `network.raw` |
| `fs.mutate` | 1 | `fs.write`, `fs.create`, `fs.delete`, `fs.perm`, `fs.xattr` |

- Nur diese zwei Namen sind Gruppen. Es gibt keine Präfixregel.
- Eine Gruppe nimmt keine Argumente und kein `@fastpath` (`CDC005`).
- Ein Mitglied mit Argumenten neben seiner Gruppe ist ein Fehler (`CDC005`).
- `@cap` nimmt keine Gruppe (`CDC005`).
- Audit und `--effects` nennen die Gruppe mit Version, zum Beispiel `network@1`.
- Neue Mitglieder bekommen eine neue Gruppenversion.

#### Hardware

| Capability | Argument | Gerät | Beschreibung |
|-----------|---------|-------|-------------|
| `hardware.gpio` | `chip: N` (0..255, nur Ganzzahlliteral) | `/dev/gpiochipN`, ohne Angabe `gpiochip0` | GPIO |
| `hardware.i2c` | `bus: N` | `/dev/i2c-N` | I2C-Bus |
| `hardware.spi` | `bus: N, cs: M` | `/dev/spidevN.M` | SPI-Bus |
| `hardware.usb` | *(keine)* | `/dev/bus/usb` | USB-Gerät |
| `hardware.block` | *(keine)* | *(nur LyxOS)* | Rohzugriff auf Blockgeräte |

`pin:` weist der Compiler ab (#4116): Weder Kernel noch Proxy sehen die Leitung.
Ein Rechnername als `host:` wird ebenfalls abgewiesen.
Erlaubt sind IPv4- und IPv6-Adressen, Netze und `*`.

##### Gerätedatei öffnen (Linux x86-64, #4023)

`hardware.gpio`, `hardware.i2c`, `hardware.spi` und `hardware.usb` erlauben `open`, `read` und `close`.
Landlock begrenzt den Zugriff auf den Gerätepfad.
`O_CREAT` und `O_TRUNC` bleiben bei `fs.create` und `fs.write`.
Ohne Landlock bricht das Programm beim Start ab.
`hardware.block` nennt keinen Gerätepfad und erlaubt deshalb kein `open`.
Der Compiler meldet das.
Die Messwerte je Capability stehen in [cdc-registry.md](cdc-registry.md).

##### `path:` und Kürzen (Linux x86-64)

`fs.write(path:)` beschränkt auch `truncate`. Das braucht Landlock-ABI 3.
Auf einem Kernel mit älterem ABI bleibt das Kürzen außerhalb des Pfads möglich;
das Programm startet trotzdem (`--capability-profile=strict` gibt es noch nicht).

##### Was davon im LBF-Ziel ankommt (#1755)

`--target=lyxos` schreibt die Capabilities als Bitmaske in die CAPS-TLV des
Programms; der Kernel wertet sie beim Syscall aus. **Abgebildet sind nur diese:**

| Capability | Bit |
|---|---|
| `fs.read` | `0x1` |
| `fs.write` | `0x2` |
| `network.*` | `0x4` |
| `process.*` | `0x8` |
| `ki.embed` | `0x10` |
| `ki.graph` | `0x20` |
| `hardware.block` | `0x40` |
| `audio.*` | `0x80` (reserviert — es gibt derzeit keine `audio`-Capability) |
| `hardware.i2c`, `hardware.usb`, `hardware.gpio`, `hardware.spi` | `0x100` |

`hardware.i2c`, `hardware.usb`, `hardware.gpio` und `hardware.spi` teilen sich
`0x100` (#1759). Das ist Absicht: LyxOS kennt für den direkten Gerätezugriff
genau eine Klasse (`PLEDGE_DEVICE`), und feiner getrennte Bits wären eine
Zusage, die niemand durchsetzen könnte. Aufteilen lässt sich das später, ohne
die bestehenden Bedeutungen zu verschieben. `hardware.block` bleibt davon
getrennt — Blockgeräte sind im Kernel eine eigene Klasse (`PLEDGE_BLOCK`).

Capabilities, die **kein Bit setzen** — etwa `fs.create`, `fs.meta`,
`memory.mmap` —, sind für das Ziel gültig, aber wirkungslos; der Compiler warnt
beim Übersetzen darauf. `system.*` sind die impliziten Rechte (Programmende,
Heap, Zufall, Zeit); sie brauchen kein Bit und werden nicht gemeldet.

Ein Programm, dessen sämtliche Capabilities kein Bit setzen, kommt beim
Ladeprogramm an wie eines ohne Manifest und bekommt den Vorgabewert „nur
Standardausgabe".

#### Prozess

| Capability | Beschreibung |
|-----------|-------------|
| `process.fork` | Kindprozesse erzeugen |
| `process.exec` | Andere Programme ausführen |

Mit `process.exec` startet ein Helferprozess (Proxy) die Programme; der Hauptprozess selbst darf kein `execve` ausführen (#3386, Linux x86-64). `std.os.exec`, `std.process.run`, `spawn`, `shell` und `SpawnWithPipes` gehen darüber. Der Proxy läuft dabei **ohne Filter**, weil ein Filter an jedes gestartete Programm vererbt würde und es sonst beim ersten verbotenen Systemaufruf beendet. Folge: Die Rechte der gestarteten Programme sind nicht durch `@capabilities` begrenzt.
| `process.signal` | Signale an andere Prozesse senden (`kill`, `tgkill`); die eigene Signalmaske braucht es nicht, dafür reicht `io.wait` (#2111) |
| `process.sched` | Prozess-Priorität ändern und Planung abfragen |

##### Grenzen des Proxys (#3482)

Der Proxy prüft `host:` und `port:` vor `connect`, `bind` und `listen` (Linux x86-64).
Die vollständige Liste der Angaben steht in `docs/cdc-registry.md`.
Diese Grenzen bleiben so:

- `network.udp.bind(host:, port:)` begrenzt nur die eigene Adresse. `sys_sendto` sendet weiter an jede Adresse.
- Ein über `process.exec` gestartetes Programm unterliegt keiner `@capabilities`-Grenze. Das gilt auch für `host:` und `port:`.
- `std.os.exec` übergibt dem gestarteten Programm eine leere Umgebung, mit und ohne `@capabilities`.
- Der Proxy sendet keine Signale. `sys_kill` braucht `process.signal`, sonst endet das Programm mit `SIGSYS`. `process.signal` erlaubt Signale an jeden Prozess, den der Benutzer erreichen darf.
- Auf arm64 und riscv64 gibt es keinen Proxy. Der Compiler meldet `host:` und `port:` dort als „NICHT durchgesetzt“.

Nachweis: `tests/proxy_3386_test.sh`.

---

### Tonausgabe ueber das ALSA-Standardgeraet (#3901)

`audio.play` gibt auf Linux keinen Syscall frei (#1873). Wer mit
`std.audio.playback` ueber das Standardgeraet abspielt, deklariert die Rechte,
die das ALSA-Plugin braucht. Gemessen mit dem PipeWire-Plugin unter Linux x86-64
(Stille ueber `AudioPlayPCM`). Fuer das ALSA-`file`-Plugin genuegt dieselbe
Liste mit `AudioPlayWAV` und `AudioPlayMP3` (#4053):

`fs.read`, `fs.write`, `fs.meta`, `fs.create`, `io.wait`, `network.unix`,
`process.sched`, `process.fork`, `system.tty`, `memory.lock`.

Ein anderes Plugin kann andere Aufrufe verlangen; `--seccomp-trap` und `strace -f`
nennen den abgewiesenen. Das ist eine weite Rechtemenge. Wer sie nicht vergeben
will, legt die Tonausgabe in einen getrennt gestarteten Dienst ohne `@capabilities` —
kein Kindprozess des gehaerteten Programms, denn ein Kind erbt den Filter.

## 4. Capability-Argumente

Viele Capabilities akzeptieren Parameter zur Feinsteuerung des Zugriffs. Je präziser die Deklaration, desto höher der Security-Score.

```lyx
@capabilities([
  hardware.gpio,
  hardware.i2c(bus: 1, address: 0x48),
  hardware.spi(bus: 0, cs: 0, speed: 1000000),
  hardware.usb,
  fs.read(path: "/etc/config"),
  fs.write(path: "/var/log")
])
```

### Netzwerk-Adressfilter

Netzwerk-Capabilities können auf bestimmte Zieladressen und Ports eingeschränkt werden:

```lyx
@capabilities([
  network.tcp.connect(addr: "192.168.1.0/24", port: 8080),
  network.udp.connect(addr: "*", port: 5000)
])
```

Verbindungsversuche zu nicht deklarierten Adressen oder Ports werden zur Laufzeit abgelehnt.

### @fastpath — Proxy-Bypass für latenzempfindliche Pfade

```lyx
@capabilities([
  network.udp.connect @fastpath
])
fn highFreqPublisher(): void {
  // Direkter UDP-Syscall ohne Adress-/Port-Prüfung.
  // Security-Score: -3 pro Nutzung
}
```

`@fastpath` deaktiviert den Adressfilter für diese Capability. Nur verwenden, wenn Latenz kritisch ist und die Zieladressen anderweitig kontrolliert werden.

---

## 5. Grant-basiertes Vererbungsmodell

### 5.1 Das Prinzip

Module erben Capabilities **nicht automatisch**. Ein importiertes Modul erhält:

```
C(Modul) = C(Modul_deklariert) ∩ C(Eltermodul)
```

Mit explizitem `grant` vergibt der Importierende genau die erlaubten Capabilities:

```lyx
import
  std.hardware.gpio  grant [hardware.gpio],
  std.net.tcp        grant [network.tcp.connect],
  ThirdParty.Logger  restrict [fs.write];
```

### 5.2 Vererbungsregeln

| Situation | Regel | Effekt |
|-----------|-------|--------|
| Import ohne `grant`/`restrict` | `C(M) = C(M_decl) ∩ C(Parent)` | Deklariertes Minimum, gekappt auf Parent |
| Import mit `grant` | `C(M) = grant_set ∩ C(Parent)` | Exakte Vergabe |
| Import mit `restrict` | `C(M) = C(M_decl) ∩ C(Parent) ∩ restrict_set` | Zusätzliche Einschränkung |

**Invariante:** `C(M) ⊆ C(Parent)` — kein Modul kann mehr Rechte haben als sein Importierender.

### 5.3 Fehlende Grants

Ein Import ohne explizites `grant` erzeugt eine Compiler-Warnung:

```
warning: Import ohne explizites grant — mit `grant` wird die Deklaration des Moduls geprüft (#1340)
```

Das Programm kompiliert trotzdem. Die +10 des Score gibt es aber nur, wenn
**jeder** Import ein `grant` trägt — der Posten ist ganz oder gar nicht, nicht
anteilig.

### 5.4 Transitivität: das Grant gilt für die ganze Hülle

Ein `grant` bindet den Import **und alles, was dieser Import seinerseits
importiert**. Die Deklaration einer Unit nennt deshalb nicht nur ihren eigenen
Bedarf, sondern die transitive Hülle über ihre `import std.*`-Kanten:

```
std.cloud.gcp.compute → std.cloud.gcp.transport → std.cloud.gcp.credentials → std.fs
```

`std.cloud.gcp.compute` deklariert damit `fs.read`, obwohl in seiner eigenen
Quelle kein Dateizugriff steht — über drei Kanten kann einer stattfinden. Die
Alternative wäre gewesen, nur den eigenen Bedarf zu deklarieren; dann wäre die
Eindämmung bei der ersten Weiterreichung zu Ende, und `grant [network.tcp.connect]`
auf `std.cloud.gcp.compute` hätte eine Zusicherung ausgewiesen, die der Code
nicht hält (#1340, Punkt 4).

Der Preis ist Weite: wer über vier Ecken `std.fs` erreicht, führt dessen
Rechte. Wer enger will, importiert enger — die Hülle ist eine Aussage über den
Import-Graphen, nicht über den Stil der Unit.

Die Deklarationen in `std/` sind **gemessen, nicht geschätzt**: abgeleitet aus
den OS-Builtins, die eine Unit aufruft, dann transitiv fortgeschrieben. Zwei
Feinheiten, die eine grobe Ableitung falsch macht:

- `read`/`write`/`lseek` sagen nichts über das Dateisystem — auf einem
  Socket-Deskriptor sind sie Netzverkehr, auf stdout Ausgabe. Sie zählen nur
  als `fs.*`, wenn die Unit selbst einen Datei-Deskriptor öffnet.
- `memory.mmap` meint die datei- oder speichergestützte *geteilte* Abbildung.
  Die anonyme Heap-Abbildung fällt unter `system.memory.heap`; wer die
  Deklaration der Konstante `MMAP_SHARED` schon als Nutzung zählt, vererbt
  `memory.mmap` über `std.alloc` an praktisch jede Unit.

---

## 6. `@uses_caller_cap` — Capability-Leihe

Bibliotheksfunktionen, die Capabilities des **Aufrufers** benötigen (statt eigener), werden mit `@uses_caller_cap` annotiert:

```lyx
// In logging.lyx — das Modul selbst hat keine eigenen Capabilities
@uses_caller_cap([fs.write])
fn logEvent(event: pchar): void {
  // Benutzt fs.write des Aufrufers
}
```

Der Compiler prüft an jedem Aufruf-Site, ob der Aufrufer die geliehene Capability besitzt:

```lyx
// Korrekter Aufruf:
@capabilities([fs.write(path: "/var/log")])
fn main(): int64 {
  logEvent("app started"c);  // OK: Aufrufer hat fs.write
  return 0;
}
```

```lyx
// Fehler:
@capabilities([fs.read])
fn readAndLog(): void {
  logEvent("started"c);  // FEHLER: Aufrufer hat nur fs.read, nicht fs.write
}
```

Das Modul `logging.lyx` selbst hat `C(logging) = ∅` — es besitzt keine eigenen Capabilities, nutzt aber die des Aufrufers.

---

## 7. Klassen-Capabilities

Capabilities können auf Klassen-Ebene deklariert werden und gelten dann für alle Instanzmethoden:

```lyx
@capabilities([fs.write(path: "/var/log")])
class FileWriter {
  // Alle Instanzmethoden haben implizit fs.write(path: "/var/log")

  fn writeLog(msg: pchar): void {
    // Abgedeckt durch Klassen-Deklaration
  }

  @capabilities([network.tcp.connect])
  fn writeRemote(msg: pchar): void {
    // Vereinigung: fs.write + network.tcp.connect
  }

  static fn formatTimestamp(ts: int64): pchar {
    // Statische Methode: keine Instanz-Capabilities
  }
}
```

**Regel:** Instanzmethoden können Klassen-Capabilities **nicht einschränken**, nur erweitern.

---

## 8. Externe Funktionen (FFI)

Externe C-Funktionen werden automatisch in Sicherheitsklassen eingeteilt:

| Klasse | Beschreibung | Beispiele |
|--------|-------------|---------|
| **0: Safe** | Reine Berechnung | `memcpy`, `strlen`, `sin`, `snprintf` |
| **1: OS Resource** | Betriebsmittelzugriff | `open`, `read`, `socket` |
| **2: Process** | Prozesssteuerung | `fork`, `kill` |
| **3: Verboten** | Systemisch unsicher | `gets`, `system`, `sprintf`, `strcpy` |

Klasse-3-Funktionen lehnt der Compiler ab. Mit `@cap`-Annotation kann eine externe Funktion explizit einer Capability zugeordnet werden:

```lyx
@cap(fs.write)
extern fn fwrite(ptr: int64, size: int64, n: int64, f: int64): int64 link "libc.so.6";
```

**Immer blockiert (Klasse 3, keine Ausnahme):**
- `gets`, `system`, `popen`
- `sprintf`, `vsprintf`
- `strcpy`, `strcat`, `wcscpy`, `wcscat`
- `execve`, `execvp` (als direktes FFI — nur via `process.exec` erlaubt)

---

## 9. CLI-Werkzeuge

### 9.0 `@forbid` und `--capability-profile`

```lyx
@capabilities([fs.read(path: "/etc/myapp")])
@forbid([network, process.exec, fs.write])
import std.fs;
```

`@forbid` steht im Dateikopf, einmal je Datei, nur als Liste und ohne Argumente.
Ein erreichbarer verbotener Effekt bricht die Übersetzung ab (`CDC001`).
`lyxc --capability-profile=strict` verlangt zusätzlich, dass jeder erreichbare Effekt ein Recht hat.
Die Regeln stehen in [cdc-effekte.md](cdc-effekte.md).

### 9.1 `--migrate-capabilities`

Analysiert ein bestehendes Lyx-Programm ohne `@capabilities` und generiert ein minimales Manifest als Ausgangspunkt:

```bash
lyxc --migrate-capabilities my_program.lyx
```

**Beispielausgabe:**
```
@capabilities([
  fs.read(path: "/etc/config"),
  network.tcp.connect  // Adresse und Port manuell ergaenzen
])
```

Bei dynamisch konstruierten Pfaden erscheint:
```
Warnung: Dynamisch konstruierte Pfade erkannt -- manuell ergaenzen
```

Das erzeugte Manifest ist ein Startpunkt — Pfad-Argumente und Netzwerk-Adressen müssen manuell verfeinert werden.

### 9.2 `--capabilities=compat`

Kompiliert ein LCBS-Programm ohne Kernel-Durchsetzung zur Laufzeit. Nützlich für schrittweise Migration:

```bash
lyxc --capabilities=compat my_program.lyx -o my_program
```

- `@capabilities` wird akzeptiert und syntaktisch validiert
- Keine Kernel-seitige Durchsetzung zur Laufzeit
- Security-Score wird reduziert
- Der Security-Audit zeigt fehlende Schutzmechanismen

### 9.3 `--self-test`

Führt den LCBS-Integrationstest aus:

```bash
lyxc --self-test
```

Ergebnis: `LCBS SELF-TEST: PASSED` oder `FAILED`.

### 9.4 Security-Audit

Jeder Build gibt automatisch einen Audit-Report auf stderr aus:

```
=== LCBS Security Audit ==========================================
Programm:          my_program.lyx
Capability-Modell: Zero-Privilege (default deny), Grant-basiert

Implizite Capabilities (immer aktiv):
  o system.exit
  o system.memory.heap

Explizite Capabilities:
  + fs.read
  + hardware.gpio

Runtime-Schutz:
  + W^X / + RELRO / o PIE (statisch) / + seccomp / + landlock

Sicherheits-Score: 40/40
  +10: kein Klasse-3-Extern
  + 5: W^X, + 5: RELRO, + 0: PIE
  +10: alle Imports mit grant
  + 5: seccomp, + 5: landlock
==================================================================
```

---

## 10. Security-Score

Der Score bewertet die Qualität des Sicherheitsmodells (aktuell max. 40, mit optionalem Bonus):

| Kriterium | Punkte | Bedingung |
|-----------|--------|----------|
| Kein Klasse-3-Extern | +10 | Build ohne FFI-Blacklist-Treffer |
| W^X | +5 | Immer aktiv im generierten ELF |
| RELRO | +5 | Immer aktiv (kein GOT im statischen ELF) |
| PIE | +0 | Nicht implementiert (geplant) |
| Grant-Vollständigkeit | +10 | Nur wenn ALLE Imports ein `grant` tragen — sonst 0 (#1340) |
| seccomp | +5 | Bei aktivem LCBS (nicht `--capabilities=compat`) |
| landlock | +5 | Bei aktivem LCBS (Kernel ≥ 5.13) |
| Stack Canaries | +5 Bonus | Geplant |
| `@fastpath` | –3 | Pro Nutzung |

---

## 11. Capability-Referenz (IDs)

| ID | Capability | Domäne |
|----|-----------|--------|
| 0 | `system.exit` | Implizit |
| 1 | `system.memory.heap` | Implizit |
| 2 | `system.memory.stack` | Implizit |
| 3 | `system.time` | System |
| 4 | `system.env` | System |
| 5 | `system.rand` | System |
| 6 | `system.unsafe.format_string` | System |
| 7 | `fs.read` | Dateisystem |
| 8 | `fs.write` | Dateisystem |
| 9 | `fs.create` | Dateisystem |
| 10 | `fs.delete` | Dateisystem |
| 11 | `fs.meta` | Dateisystem |
| 12 | `fs.exec` | Dateisystem |
| 13 | `memory.mmap` | Memory |
| 14 | `memory.lock` | Memory |
| 15 | `network.tcp.bind` | Netzwerk |
| 16 | `network.tcp.connect` | Netzwerk |
| 17 | `network.udp.bind` | Netzwerk |
| 18 | `network.udp.connect` | Netzwerk |
| 19 | `network.unix` | Netzwerk |
| 20 | `network.raw` | Netzwerk |
| 21 | `hardware.gpio` | Hardware |
| 22 | `hardware.i2c` | Hardware |
| 23 | `hardware.spi` | Hardware |
| 24 | `hardware.usb` | Hardware |
| 31 | `hardware.block` | Hardware |
| 25 | `process.fork` | Prozess |
| 26 | `process.exec` | Prozess |
| 27 | `process.signal` | Prozess |
| 28 | `process.sched` | Prozess |
| 29 | `process.exit` | Prozess |
| 30 | `fs.perm` | Dateisystem |
| 32 | `system.config` | System |
| 33 | `ki.embed` | KI |
| 34 | `ki.graph` | KI |
| 35 | `audio.mic` | Audio |
| 36 | `audio.play` | Audio |
| 37 | `io.wait` | Ein-/Ausgabe |
| 38 | `io.fd` | Ein-/Ausgabe |
| 39 | `system.tty` | System |
| 40 | `process.privileges` | Prozess |
| 41 | `system.namespace` | System |
| 42 | `system.admin` | System |
| 43 | `ipc.shm` | IPC |
| 44 | `ipc.queue` | IPC |
| 45 | `ipc.sem` | IPC |
| 46 | `fs.xattr` | Dateisystem |
| 47 | `fs.watch` | Dateisystem |
| 48 | `fs.cwd` | Dateisystem |
| 49 | `debug.trace` | Beobachtung |
| 50 | `kernel.bpf` | Beobachtung |
| 51 | `ui.notify` | Oberfläche |

**`ui.notify` gilt nur auf LyxOS** (#1912). Es setzt Bit `0x800` im CAPS-TLV des
LBF-Manifests, das der Kernel auf `PLEDGE_NOTIFY` abbildet; damit ist
`sys_toast_post` (344) erreichbar. Unter Linux gibt der Name **keinen** Syscall
frei — es gibt dort keinen für systemweite Meldungen. Er ist trotzdem
deklarierbar, damit dasselbe Programm auf beiden Zielen übersetzt.

Das **Lesen** fremder Meldungen (`sys_toast_fetch` 345, `sys_toast_seq` 346) ist
ausdrücklich **nicht** enthalten: wer melden darf, darf deshalb nicht mitlesen.

---

## 12. Vollständige Beispiele

### 12.1 Robot Controller

```lyx
@capabilities([
  hardware.gpio,
  network.udp.connect(addr: "192.168.1.0/24", port: 5000),
  fs.read(path: "/etc/robot.conf")
])
fn main(): int64 {
  // GPIO, UDP, Config-Datei: alles deklariert, nichts anderes erlaubt
  return 0;
}
```

### 12.2 Modulares Programm mit Grant

```lyx
// robot_controller.lyx
import
  std.hardware.gpio  grant [hardware.gpio],
  std.net.udp        grant [network.udp.connect],
  std.config         grant [fs.read(path: "/etc/robot.conf")];

@capabilities([
  hardware.gpio,
  network.udp.connect,
  fs.read(path: "/etc/robot.conf")
])
fn main(): int64 {
  return 0;
}
```

### 12.3 Logging-Bibliothek mit Capability-Leihe

```lyx
// logging.lyx — keine eigenen Capabilities
@uses_caller_cap([fs.write])
fn logEvent(event: pchar): void {
  // Der Aufrufer stellt fs.write bereit
}
```

```lyx
// app.lyx
@capabilities([fs.write(path: "/var/log")])
fn main(): int64 {
  logEvent("app started"c);  // OK: Aufrufer hat fs.write
  return 0;
}
```

---

## 13. Fehlerbehebung

### Programm stirbt mit SIGSYS

Ein Syscall wurde zur Laufzeit blockiert. Typische Ursachen:
- Fehlende Capability (z. B. `fork` ohne `process.fork`)
- Externe Bibliothek ruft einen Syscall auf, der nicht im Capability-Set ist

**Diagnose:** `strace ./mein_programm 2>&1 | grep -i "SIGSYS\|killed"`

**Lösung:** Den fehlenden Syscall der richtigen Capability zuordnen und diese deklarieren.

### EACCES beim Dateizugriff

Der Pfad-Zugriff wird auf Kernel-Ebene blockiert. Typische Ursachen:
- Capability ohne Pfad-Argument deklariert, aber nur ein bestimmter Pfad ist tatsächlich erlaubt
- Hardware-Gerät nicht deklariert (z. B. `/dev/i2c-0` ohne `hardware.i2c(bus: 0)`)

**Lösung:** Capability-Argument mit dem benötigten Pfad ergänzen.

### Migration: Programm ohne `@capabilities`

1. Analyse starten:
   ```bash
   lyxc --migrate-capabilities my_program.lyx
   ```

2. Erzeugtes Manifest einfügen, zunächst im Compat-Modus testen:
   ```bash
   lyxc --capabilities=compat my_program.lyx -o my_program
   ```

3. Vollständig aktivieren und Audit-Output lesen:
   ```bash
   lyxc my_program.lyx -o my_program
   ```

4. Fehlende `grant`-Klauseln ergänzen, um den Security-Score zu maximieren.

### Kernel < 5.13

Der Compiler gibt eine Warnung aus. Pfad-basierte Einschränkungen sind dann nicht aktiv; nur Syscall-Filterung bleibt wirksam. Für volle LCBS-Garantien ist Kernel ≥ 5.13 erforderlich.

---

*Lyx LCBS v3.0 — Stand: Juni 2026*

## 14. Freigabeprofile: Zusage und Grenzen

Dieser Abschnitt richtet sich an Entwickler, die ein Programm mit festen Rechten ausliefern.
Er gilt für das Ziel Linux x86-64 mit statisch gebundenen Lyx-Units.
Für andere Ziele gibt `lyxc` keine Freigabe.

### 14.1 Profile

| Profil | Wirkung |
|---|---|
| `legacy` (Vorgabe) | Verhalten wie ohne Profil. `@forbid` gilt trotzdem. |
| `audit` | `lyxc` meldet Effekte ohne Recht und baut das Programm. Ein Verstoß gegen `@forbid` bricht ab. |
| `strict` | `lyxc` bricht bei einem Verstoß oder einem offenen Ziel ab. |

So bauen und prüfen Sie ein Programm:

1. Bauen Sie es mit `lyxc app.lyx --capability-profile=strict -o app`. Danach liegt der Bericht in `app.caps.json`.
2. Schreiben Sie die Richtlinie in eine Datei, ein Recht je Zeile.
3. Prüfen Sie mit `lyxc-capcheck --artifact app --report app.caps.json --policy p.txt --require-pass`. Die Ausgabe ist `ANGENOMMEN`.

Die Einzelheiten stehen in [cdc-effekte.md](cdc-effekte.md).

### 14.2 Annahmen

- Der Linux-Kernel setzt seccomp und Landlock richtig durch. Landlock braucht mindestens die Schnittstellenversion (ABI) 3.
- Funktionen in `std/` und `src/` mit `extern fn` tun, was sie angeben. Der Bericht nennt sie.
- Die Deskriptoren 0, 1 und 2 gehören zur Umgebung.
- Der Prüfer liest eine Richtlinie aus einer Quelle, der Sie vertrauen.
- Der Prüfer nimmt statisch gebundene Erzeugnisse an. Dynamisch gebundene nimmt er nur mit der Zeile `fremdcode` in der Richtlinie an (`docs/cdc-effekte.md`, „Worker prüfen“). Vor der Installation des Filters lässt er nur die Systemaufrufe zu, die Start und Installation brauchen (#4132). Dazu gehören `open`, `openat` und `write`. Ihre Argumente prüft er an dieser Stelle nicht.

### 14.3 Grenzen

- Es gibt keinen Schutz für den Informationsfluss. Ein erlaubtes Lesen kann erlaubt ausgegeben werden.
- Es gibt keine Trennung zwischen Units. Alle Rechte gelten für den ganzen Prozess.
- Mounts und harte Verweise in einem erlaubten Pfad zählen zu diesem Pfad.
- Unter `strict` ist ein wörtlicher absoluter Pfad außerhalb von `path:` ein Buildfehler (`CDC003`). `audit` meldet ihn.
- Berechnete Pfade, relative Pfade und Pfade mit `..` prüft erst der Kernel.
- Die Pfadprüfung folgt nur Parametern, die eine Funktion direkt weiterreicht.
- `strict` lässt `process.exec` sowie `host:` und `port:` nicht zu. Ausnahme: ein registrierter Worker (`docs/cdc-effekte.md`, #3686).
- Unter `strict` ist ein `path:` unter einem anderen `path:` desselben Rechts ein Buildfehler (`CDC005`).
- Der Prüfer kennt nur einen Teil der Rechte und lehnt indirekte Aufrufe ab. Ausnahme: Aufrufe über die GOT bei `fremdcode`.

Das Verfahren beruht auf bekannten Techniken. Es ist kein Anspruch auf Einzigartigkeit.

### 14.3a Rechte nach der Initialisierung abgeben: `cap_drop`

`cap_drop("fs.delete"c);` entzieht dem Prozess ein Recht aus `@capabilities`. Der Aufruf lädt
einen engeren seccomp-Filter für alle Fäden (`TSYNC`), auch für bereits gestartete. Ein Rückweg
besteht nicht. Wer das Recht danach nutzt, wird vom Kernel beendet (`SIGSYS`). Scheitert das Laden,
endet das Programm mit Code 126.

`lyxc` weist den Aufruf mit `CDC005` ab, wenn:

- `@capabilities` fehlt oder das Recht dort nicht steht,
- das Argument kein Zeichenkettenliteral ist,
- ein anderes erklärtes Recht dieselben Systemaufrufe öffnet,
- seccomp das Recht nicht trennt, etwa weil Landlock die Pfade regelt (`fs.read`),
- das Programm den Netzwerk- oder Exec-Proxy braucht.

Grenzen:

- Nur linux-x86_64.
- Bereits geöffnete Deskriptoren bleiben nutzbar.
- Der Compiler prüft nicht, ob der Code nach dem Aufruf mit den restlichen Rechten auskommt.
  Die Rechtemenge im Bericht gilt für den ganzen Lauf.

### 14.4 Messwerte

Die Zahlen erzeugt `tools/cdc_bench.sh -n 10`.
Gemessen wurde am 2026-12-27 mit `lyxc` 1.3.15B, Kernel 7.0.0-56, Intel Core i5-8250U.
Die Maschine war nicht leer. Zeiten schwanken deshalb.
Das Programm liest 20000-mal eine Datei mit 4096 Byte.

| Messgröße | `legacy` | `legacy` mit `--gc-functions` | `strict` mit `--gc-functions` |
|---|---:|---:|---:|
| Ausführbares Segment (Byte) | 200704 | 12288 | 16384 |
| Übersetzungszeit (ms) | 85 | 43 | 55 |
| Spitzen-RAM des Compilers (KiB) | 33320 | 26792 | 30500 |
| Laufzeit (ms) | 102,5 | 112,8 | 113,5 |

`strict` entfernt nicht von selbst. Die Verkleinerung stammt aus `--gc-functions`.
Von 300 erfassten Funktionen sind 188 unerreichbar.
Deklariert ist `fs.read`, benötigt werden `system.exit`, `system.memory.heap` und `fs.read`.
Der Bericht nennt 0 unbekannte Ziele, 0 angenommene `extern fn` und 0 unlesbare Aufrufstellen.

Aus diesen Werten folgt keine Zusage für die Laufzeit. Ziele werden erst nach dieser Basis festgelegt.
