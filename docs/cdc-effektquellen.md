# Effektquellen unter Linux x86-64 und Pilot `std.fs` (#3666)

Diese Referenz zählt auf, was in einem Erzeugnis Syscalls auslöst.
Gemessen mit lyxc 1.3.9A, Quellstand 8593d9855.
Status: Entwurf, Fachprüfung offen.

## Messweg

`tools/effekt_scan.py` dekodiert jede Funktion des Erzeugnisses einzeln mit `objdump`.
Es liest die Nummer aus dem letzten Schreibzugriff auf `rax` vor jedem `syscall`.
Die Funktionsgrenzen stammen aus `--map-file`.

Neu erzeugen: `python3 -I tools/effekt_scan.py liste`, `... laufzeit`, `... stdfs`.
Der Test `tests/effekt_inventur_test.sh` läuft in `make test`.

Die Liste nennt Syscalls, keine Flags. Ob `open` liest oder schreibt, entscheidet das Argument zur Laufzeit.

## Befunde

Jeder Befund ist ein Kandidat für ein eigenes Issue.

- `symlink` (88) gibt `fs.create` frei (#3817). Die Tabelle ist mit diesem Stand neu gemessen.
- `std.fs.Rename` braucht `fs.create` und `fs.delete` zusammen. Einzeln gibt keines `rename` frei.
  Das steht so auch in `docs/capabilities.md`.
- Das Konzept nennt `RenameFile`. Die Funktion heißt `Rename`.
- Mehrere `std.fs`-Funktionen erreichen `madvise` über den Allokator.
  `memory.mmap` und `process.fork` geben es frei (#4127).
  Ob der Aufruf im Lauf eintritt, ist nicht gemessen.
- `std.fs` deklariert `system.time`. Gebraucht wird es von `MkTemp` und `TmpFile`.
- Die Karte aus `--map-file` führt Helferblock (`__lyx_h_*`) und Proxy (`__lyx_proxy*`) eigens (#4108).
  Hinter einem Lambda erscheint der Name der äußeren Funktion ein zweites Mal mit Zeile 0.
  Die Tabelle „Startcode und Laufzeit“ ist mit diesem Stand neu gemessen, die übrigen Tabellen nicht.

## Wege, die kein Builtin sind

| Weg | Messung | Im Erzeugnis sichtbar |
|---|---|---|
| `extern fn ... link` | `getpid` aus libc: `strace` zeigt den Aufruf, das Erzeugnis enthält ihn nicht | nein |
| `asm` (x86-64) | `asm { "mov rax, 999" "syscall" }` wird abgewiesen: keine solche Mnemonic | entfällt |
| indirekte Aufrufe (`_indirect_call_N`, Funktionszeiger) | keine eigene Stelle; die Stelle liegt in der Zielfunktion | ja, ohne Aufrufziel |
| rohe `sys_*`-Builtins | Tabelle unten | ja |

Der Codegen kennt keinen Builtin mit frei wählbarer Syscall-Nummer: die Messung fand keine dynamische Stelle.
Thread-lokalen Speicher (TLS) hat die Sprache nicht.

## Startcode und Laufzeit (Kandidaten für R)

| Szenario | Funktion im Erzeugnis | Syscalls (Nummer), Stellen |
|---|---|---|
| leeres main | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| leeres main | `__lyx_h_print_str` | write (1) x1 |
| leeres main | `__lyx_h_print_int` | write (1) x1 |
| leeres main | `__lyx_h_eprint_str` | write (1) x1 |
| leeres main | `__lyx_h_eprint_int` | write (1) x1 |
| leeres main | `__lyx_h_map_new` | mmap (9) x2 |
| leeres main | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| leeres main | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| leeres main | `__lyx_canary_init` | getrandom (318) x1 |
| leeres main | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| leeres main | `__lyx_h_bumpalloc` | mmap (9) x1 |
| @capabilities([system.exit]) | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| @capabilities([system.exit]) | `__lyx_h_print_str` | write (1) x1 |
| @capabilities([system.exit]) | `__lyx_h_print_int` | write (1) x1 |
| @capabilities([system.exit]) | `__lyx_h_eprint_str` | write (1) x1 |
| @capabilities([system.exit]) | `__lyx_h_eprint_int` | write (1) x1 |
| @capabilities([system.exit]) | `__lyx_h_map_new` | mmap (9) x2 |
| @capabilities([system.exit]) | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| @capabilities([system.exit]) | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| @capabilities([system.exit]) | `__lyx_canary_init` | getrandom (318) x1 |
| @capabilities([system.exit]) | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| @capabilities([system.exit]) | `__lyx_h_bumpalloc` | mmap (9) x1 |
| @capabilities([system.exit]) | `main` | prctl (157) x3, openat (257) x1, close (3) x2, landlock_create_ruleset (444) x2, landlock_restrict_self (446) x1 |
| @capabilities([fs.read]) | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| @capabilities([fs.read]) | `__lyx_h_print_str` | write (1) x1 |
| @capabilities([fs.read]) | `__lyx_h_print_int` | write (1) x1 |
| @capabilities([fs.read]) | `__lyx_h_eprint_str` | write (1) x1 |
| @capabilities([fs.read]) | `__lyx_h_eprint_int` | write (1) x1 |
| @capabilities([fs.read]) | `__lyx_h_map_new` | mmap (9) x2 |
| @capabilities([fs.read]) | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| @capabilities([fs.read]) | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| @capabilities([fs.read]) | `__lyx_canary_init` | getrandom (318) x1 |
| @capabilities([fs.read]) | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| @capabilities([fs.read]) | `__lyx_h_bumpalloc` | mmap (9) x1 |
| @capabilities([fs.read]) | `main` | prctl (157) x3, openat (257) x1, close (3) x2, landlock_create_ruleset (444) x2, landlock_add_rule (445) x1, landlock_restrict_self (446) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_print_str` | write (1) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_print_int` | write (1) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_eprint_str` | write (1) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_eprint_int` | write (1) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_map_new` | mmap (9) x2 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_canary_init` | getrandom (318) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_h_bumpalloc` | mmap (9) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_proxy` | prctl (157) x3, exit_group (231) x1, close (3) x3, socket (41) x1, connect (42) x1, sendmsg (46) x1, recvmsg (47) x1, bind (49) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `__lyx_proxy_ruf` | sendmsg (46) x1, recvmsg (47) x1 |
| @capabilities([network.tcp.connect]) (Proxy) | `main` | prctl (157) x3, exit_group (231) x1, openat (257) x1, dup3 (292) x1, close (3) x5, landlock_create_ruleset (444) x2, landlock_restrict_self (446) x1, socketpair (53) x1, fork (57) x1 |
| Allokator: StrConcat | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| Allokator: StrConcat | `__lyx_h_print_str` | write (1) x1 |
| Allokator: StrConcat | `__lyx_h_print_int` | write (1) x1 |
| Allokator: StrConcat | `__lyx_h_eprint_str` | write (1) x1 |
| Allokator: StrConcat | `__lyx_h_eprint_int` | write (1) x1 |
| Allokator: StrConcat | `__lyx_h_map_new` | mmap (9) x2 |
| Allokator: StrConcat | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| Allokator: StrConcat | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| Allokator: StrConcat | `__lyx_canary_init` | getrandom (318) x1 |
| Allokator: StrConcat | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| Allokator: StrConcat | `__lyx_h_bumpalloc` | mmap (9) x1 |
| Allokator: StrConcat | `main` | write (1) x1, exit_group (231) x1, mmap (9) x1 |
| Allokator: Klasse mit new | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| Allokator: Klasse mit new | `__lyx_h_print_str` | write (1) x1 |
| Allokator: Klasse mit new | `__lyx_h_print_int` | write (1) x1 |
| Allokator: Klasse mit new | `__lyx_h_eprint_str` | write (1) x1 |
| Allokator: Klasse mit new | `__lyx_h_eprint_int` | write (1) x1 |
| Allokator: Klasse mit new | `__lyx_h_map_new` | mmap (9) x2 |
| Allokator: Klasse mit new | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| Allokator: Klasse mit new | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| Allokator: Klasse mit new | `__lyx_canary_init` | getrandom (318) x1 |
| Allokator: Klasse mit new | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| Allokator: Klasse mit new | `__lyx_h_bumpalloc` | mmap (9) x1 |
| Allokator: Klasse mit new | `main` | write (1) x1, exit_group (231) x1, mmap (9) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_print_str` | write (1) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_print_int` | write (1) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_eprint_str` | write (1) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_eprint_int` | write (1) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_map_new` | mmap (9) x2 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_canary_init` | getrandom (318) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| Initialisierer: globale Variable aus Aufruf | `__lyx_h_bumpalloc` | mmap (9) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_print_str` | write (1) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_print_int` | write (1) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_eprint_str` | write (1) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_eprint_int` | write (1) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_map_new` | mmap (9) x2 |
| --runtime-checks: Feldzugriff | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| --runtime-checks: Feldzugriff | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| --runtime-checks: Feldzugriff | `__lyx_canary_init` | getrandom (318) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| --runtime-checks: Feldzugriff | `__lyx_h_bumpalloc` | mmap (9) x1 |
| --runtime-checks: Feldzugriff | `main` | write (1) x2, exit_group (231) x2 |
| --profile | `__lyx_h_start` | exit_group (231) x1, prlimit64 (302) x1 |
| --profile | `__lyx_h_print_str` | write (1) x1 |
| --profile | `__lyx_h_print_int` | write (1) x1 |
| --profile | `__lyx_h_eprint_str` | write (1) x1 |
| --profile | `__lyx_h_eprint_int` | write (1) x1 |
| --profile | `__lyx_h_map_new` | mmap (9) x2 |
| --profile | `__lyx_h_oom` | write (1) x1, exit_group (231) x1 |
| --profile | `__lyx_stack_fail` | write (1) x1, exit_group (231) x1 |
| --profile | `__lyx_canary_init` | getrandom (318) x1 |
| --profile | `__lyx_h_map_kern` | munmap (11) x1, mmap (9) x1 |
| --profile | `__lyx_h_bumpalloc` | mmap (9) x1 |
| --profile | `__lyx_profile_report` | write (1) x9 |

## Builtins

### Grundlinie: Syscalls eines leeren `main`

| Nummer | Syscall | Stellen |
|---:|---|---:|
| 1 | write | 6 |
| 11 | munmap | 1 |
| 231 | exit_group | 3 |
| 302 | prlimit64 | 1 |
| 318 | getrandom | 1 |
| 9 | mmap | 4 |

### Builtins mit eigenen Syscall-Stellen (gemessen je Name)

| Builtin | Syscalls (Nummer) |
|---|---|
| `FileReadAll` | read (0), open (2), close (3), lseek (8), mmap (9) |
| `FileSize` | newfstatat (262) |
| `FileWriteAll` | write (1), open (2), close (3) |
| `IntToStr` | write (1), exit_group (231), mmap (9) |
| `PrintChar` | write (1) |
| `StrConcat` | write (1), exit_group (231), mmap (9) |
| `StrCopy` | mmap (9) |
| `StrFromInt` | write (1), exit_group (231), mmap (9) |
| `StrNew` | write (1), exit_group (231), mmap (9) |
| `VerifyIntegrity` | write (1), exit_group (231) |
| `assert` | write (1), exit_group (231) |
| `assertBounds` | write (1), exit_group (231) |
| `assertNotNull` | write (1), exit_group (231) |
| `assertNotZero` | write (1), exit_group (231) |
| `assertTrue` | write (1), exit_group (231) |
| `bf_cvt` | write (1), exit_group (231) |
| `bf_cvtn` | write (1), exit_group (231) |
| `bf_dot` | write (1), exit_group (231) |
| `bf_mmla` | write (1), exit_group (231) |
| `chmod` | chmod (90) |
| `chown` | chown (92) |
| `clmul` | write (1), exit_group (231) |
| `clmulh` | write (1), exit_group (231) |
| `clock_gettime` | clock_gettime (228) |
| `close` | close (3) |
| `crc32b` | write (1), exit_group (231) |
| `crc32cb` | write (1), exit_group (231) |
| `crc32cx` | write (1), exit_group (231) |
| `crc32x` | write (1), exit_group (231) |
| `divrem128` | write (1), exit_group (231) |
| `dot_s8` | write (1), exit_group (231) |
| `dot_u8` | write (1), exit_group (231) |
| `dot_us8` | write (1), exit_group (231) |
| `exit` | exit_group (231) |
| `fpcr_get` | write (1), exit_group (231) |
| `fpcr_set` | write (1), exit_group (231) |
| `fpsr_get` | write (1), exit_group (231) |
| `fpsr_set` | write (1), exit_group (231) |
| `getdents64` | getdents64 (217) |
| `getpid` | getpid (39) |
| `ioctl` | ioctl (16) |
| `lseek` | lseek (8) |
| `lstat` | lstat (6) |
| `mkdir` | mkdir (83) |
| `mmap` | mmap (9) |
| `mmla_s8` | write (1), exit_group (231) |
| `mmla_u8` | write (1), exit_group (231) |
| `mmla_us8` | write (1), exit_group (231) |
| `munmap` | munmap (11) |
| `nanosleep` | nanosleep (35) |
| `open` | open (2) |
| `panic` | write (1), exit_group (231) |
| `pipe` | pipe (22) |
| `read` | read (0) |
| `readlink` | readlink (89) |
| `rename` | rename (82) |
| `riscv_hwprobe` | write (1), exit_group (231) |
| `rmdir` | rmdir (84) |
| `sha256_sig0` | write (1), exit_group (231) |
| `sha256_sig1` | write (1), exit_group (231) |
| `sha256_sum0` | write (1), exit_group (231) |
| `sha256_sum1` | write (1), exit_group (231) |
| `sha512_compress` | write (1), exit_group (231) |
| `sha512_sig0` | write (1), exit_group (231) |
| `sha512_sig1` | write (1), exit_group (231) |
| `sha512_sum0` | write (1), exit_group (231) |
| `sha512_sum1` | write (1), exit_group (231) |
| `stat` | stat (4) |
| `symlink` | symlink (88) |
| `sys_accept` | accept (43) |
| `sys_accept4` | accept4 (288) |
| `sys_access` | access (21) |
| `sys_arch_prctl` | arch_prctl (158) |
| `sys_bind` | bind (49) |
| `sys_bpf` | bpf (321) |
| `sys_capget` | capget (125) |
| `sys_capset` | capset (126) |
| `sys_chdir` | chdir (80) |
| `sys_chroot` | chroot (161) |
| `sys_clock_gettime` | clock_gettime (228) |
| `sys_clock_nanosleep` | clock_nanosleep (230) |
| `sys_clone` | clone (56) |
| `sys_close` | close (3) |
| `sys_connect` | connect (42) |
| `sys_dup` | dup (32) |
| `sys_dup2` | dup2 (33) |
| `sys_dup3` | dup3 (292) |
| `sys_epoll_create1` | epoll_create1 (291) |
| `sys_epoll_ctl` | epoll_ctl (233) |
| `sys_epoll_pwait` | epoll_pwait (281) |
| `sys_epoll_pwait2` | epoll_pwait2 (441) |
| `sys_epoll_wait` | epoll_wait (232) |
| `sys_eventfd2` | eventfd2 (290) |
| `sys_execve` | execve (59) |
| `sys_exit` | exit (60) |
| `sys_exit_group` | exit_group (231) |
| `sys_fallocate` | fallocate (285) |
| `sys_fcntl` | fcntl (72) |
| `sys_fdatasync` | fdatasync (75) |
| `sys_fgetxattr` | fgetxattr (193) |
| `sys_flistxattr` | flistxattr (196) |
| `sys_fork` | fork (57) |
| `sys_fremovexattr` | fremovexattr (199) |
| `sys_fsetxattr` | fsetxattr (190) |
| `sys_fstat` | fstat (5) |
| `sys_fsync` | fsync (74) |
| `sys_ftruncate` | ftruncate (77) |
| `sys_futex` | futex (202) |
| `sys_futex_requeue` | futex_requeue (456) |
| `sys_futex_wait` | futex_wait (455) |
| `sys_futex_waitv` | futex_waitv (449) |
| `sys_futex_wake` | futex_wake (454) |
| `sys_get_mempolicy` | get_mempolicy (239) |
| `sys_getcpu` | getcpu (309) |
| `sys_getcwd` | getcwd (79) |
| `sys_getegid` | getegid (108) |
| `sys_geteuid` | geteuid (107) |
| `sys_getgid` | getgid (104) |
| `sys_getpeername` | getpeername (52) |
| `sys_getpgrp` | getpgrp (111) |
| `sys_getpid` | getpid (39) |
| `sys_getppid` | getppid (110) |
| `sys_getpriority` | getpriority (140) |
| `sys_getrandom` | getrandom (318) |
| `sys_getsockname` | getsockname (51) |
| `sys_getsockopt` | getsockopt (55) |
| `sys_gettid` | gettid (186) |
| `sys_gettimeofday` | gettimeofday (96) |
| `sys_getuid` | getuid (102) |
| `sys_getxattr` | getxattr (191) |
| `sys_inotify_add_watch` | inotify_add_watch (254) |
| `sys_inotify_init1` | inotify_init1 (294) |
| `sys_inotify_rm_watch` | inotify_rm_watch (255) |
| `sys_io_uring_enter` | io_uring_enter (426) |
| `sys_io_uring_register` | io_uring_register (427) |
| `sys_io_uring_setup` | io_uring_setup (425) |
| `sys_ioctl` | ioctl (16) |
| `sys_kill` | kill (62) |
| `sys_listen` | listen (50) |
| `sys_listxattr` | listxattr (194) |
| `sys_lseek` | lseek (8) |
| `sys_lstat` | lstat (6) |
| `sys_madvise` | madvise (28) |
| `sys_mbind` | mbind (237) |
| `sys_memfd_create` | memfd_create (319) |
| `sys_mincore` | mincore (27) |
| `sys_mkdir` | mkdir (83) |
| `sys_mlock` | mlock (149) |
| `sys_mount` | mount (165) |
| `sys_mq_getsetattr` | mq_getsetattr (245) |
| `sys_mq_open` | mq_open (240) |
| `sys_mq_timedreceive` | mq_timedreceive (243) |
| `sys_mq_timedsend` | mq_timedsend (242) |
| `sys_mq_unlink` | mq_unlink (241) |
| `sys_mremap` | mremap (25) |
| `sys_msgctl` | msgctl (71) |
| `sys_msgget` | msgget (68) |
| `sys_msgrcv` | msgrcv (70) |
| `sys_msgsnd` | msgsnd (69) |
| `sys_msync` | msync (26) |
| `sys_munlock` | munlock (150) |
| `sys_nanosleep` | nanosleep (35) |
| `sys_newfstatat` | newfstatat (262) |
| `sys_open` | open (2) |
| `sys_perf_event_open` | perf_event_open (298) |
| `sys_pidfd_getfd` | pidfd_getfd (438) |
| `sys_pidfd_open` | pidfd_open (434) |
| `sys_pidfd_send_signal` | pidfd_send_signal (424) |
| `sys_pipe` | pipe (22) |
| `sys_pipe2` | pipe2 (293) |
| `sys_poll` | poll (7) |
| `sys_ppoll` | ppoll (271) |
| `sys_prctl` | prctl (157) |
| `sys_pread64` | pread64 (17) |
| `sys_pselect6` | pselect6 (270) |
| `sys_ptrace` | ptrace (101) |
| `sys_pwrite64` | pwrite64 (18) |
| `sys_read` | read (0) |
| `sys_readlink` | readlink (89) |
| `sys_readlinkat` | readlinkat (267) |
| `sys_readv` | readv (19) |
| `sys_reboot` | reboot (169) |
| `sys_recv` | recvfrom (45) |
| `sys_recvfrom` | recvfrom (45) |
| `sys_recvmmsg` | recvmmsg (299) |
| `sys_recvmsg` | recvmsg (47) |
| `sys_removexattr` | removexattr (197) |
| `sys_rename` | rename (82) |
| `sys_rt_sigaction` | rt_sigaction (13) |
| `sys_rt_sigprocmask` | rt_sigprocmask (14) |
| `sys_rt_sigreturn` | rt_sigreturn (15) |
| `sys_sched_getaffinity` | sched_getaffinity (204) |
| `sys_sched_setaffinity` | sched_setaffinity (203) |
| `sys_sched_yield` | sched_yield (24) |
| `sys_seek` | lseek (8) |
| `sys_select` | select (23) |
| `sys_semctl` | semctl (66) |
| `sys_semget` | semget (64) |
| `sys_semop` | semop (65) |
| `sys_send` | sendto (44) |
| `sys_sendfile` | sendfile (40) |
| `sys_sendmmsg` | sendmmsg (307) |
| `sys_sendmsg` | sendmsg (46) |
| `sys_sendto` | sendto (44) |
| `sys_setgid` | setgid (106) |
| `sys_sethostname` | sethostname (170) |
| `sys_setns` | setns (308) |
| `sys_setpgid` | setpgid (109) |
| `sys_setpriority` | setpriority (141) |
| `sys_setsid` | setsid (112) |
| `sys_setsockopt` | setsockopt (54) |
| `sys_setuid` | setuid (105) |
| `sys_setxattr` | setxattr (188) |
| `sys_shmat` | shmat (30) |
| `sys_shmctl` | shmctl (31) |
| `sys_shmdt` | shmdt (67) |
| `sys_shmget` | shmget (29) |
| `sys_shutdown` | shutdown (48) |
| `sys_sigaltstack` | sigaltstack (131) |
| `sys_signalfd4` | signalfd4 (289) |
| `sys_socket` | socket (41) |
| `sys_socketpair` | socketpair (53) |
| `sys_stat` | stat (4) |
| `sys_statfs` | statfs (137) |
| `sys_sync` | sync (162) |
| `sys_tgkill` | tgkill (234) |
| `sys_timerfd_create` | timerfd_create (283) |
| `sys_timerfd_gettime` | timerfd_gettime (287) |
| `sys_timerfd_settime` | timerfd_settime (286) |
| `sys_truncate` | truncate (76) |
| `sys_umask` | umask (95) |
| `sys_umount2` | umount2 (166) |
| `sys_uname` | uname (63) |
| `sys_unlink` | unlink (87) |
| `sys_unshare` | unshare (272) |
| `sys_wait4` | wait4 (61) |
| `sys_write` | write (1) |
| `sys_writev` | writev (20) |
| `trace` | write (1) |
| `trace_int` | write (1) |
| `trace_str` | write (1) |
| `truncate` | truncate (76) |
| `unlink` | unlink (87) |
| `write` | write (1) |
| `write_raw` | write (1) |
| `xperm8` | write (1), exit_group (231) |

### Ohne zusaetzliche Syscall-Stelle (146)

`ArgvGet` `ArgvGetStr` `EPrint` `EPrintBool` `EPrintFloat` `EPrintInt` `EPrintLn` `EPrintStr` `EPrintStrLn` `FloatToStr` `FunktionenPruefen` `FunktionenUeberwacht` `GetArg` `GetArgC` `GetArgV` `GetEnvBlock` `GetResTable` `IOResult` `Inspect` `MemCopy` `MemSet` `MemZero` `Print` `PrintBool` `PrintF64` `PrintFloat` `PrintInt` `PrintLn` `PrintStr` `Printf` `Println` `Random` `RandomSeed` `StrAppend` `StrAppendStr` `StrCharAt` `StrEndsWith` `StrEq` `StrEquals` `StrFind` `StrFindChar` `StrFree` `StrLen` `StrLength` `StrSetChar` `StrSplit` `StrStartsWith` `StrSub` `StrTrim` `TmrAktiv` `TmrGekippt` `_indirect_call_0` `_indirect_call_1` `_indirect_call_2` `_indirect_call_3` `_indirect_call_4` `aes_dec2_block` `aes_dec4_block` `aes_dec_block` `aes_enc2_block` `aes_enc4_block` `aes_enc_block` `aes_imc` `aes_subword` `andn` `append` `atomic_cas` `atomic_fetch_add` `atomic_load` `atomic_store` `blsi` `blsmsk` `blsr` `breakpoint` `bswap64` `buf_get_byte` `buf_put_byte` `clz` `cpu_id` `cpu_pause` `cpu_xgetbv` `crc32c` `ctz` `fAbs` `fAdd` `fCeil` `fDiv` `fEq` `fFloor` `fGe` `fGt` `fLe` `fLt` `fMul` `fNeg` `fRound` `fSub` `fToInt` `fence_lfence` `fence_mfence` `fence_sfence` `fma` `ghash_blocks` `inst_barrier` `mem_barrier` `memcpy` `memset` `mp_add` `mp_mul_add` `mp_sub` `mulhi` `mxcsr_get` `mxcsr_set` `pdep` `peek16` `peek32` `peek32f` `peek64` `peek8` `peekf64` `pext` `poke16` `poke32` `poke32f` `poke64` `poke8` `pokef64` `pop` `popcount` `profile_enter` `profile_leave` `profile_report` `push` `rdrand64` `rdseed64` `rotl` `rotl32` `rotr` `rotr32` `sha256_compress` `sizeof` `sqrt` `umulhi` `v_add_i16` `v_sub_i16` `v_mulhi_i16` `v_min_u8` `v_max_u8` `v_movemask8` `v_shuffle8` `v_unpack_lo8` `v_unpack_hi8` `v_pack_u8s` `v_add_u8s` `v_sub_u8s` `v_width`

### Nicht gemessen: Probe uebersetzt fuer Linux x86-64 nicht (181)

`FD_NONE` `MAP_ANON` `MAP_ANONYMOUS` `MAP_PRIVATE` `MAP_SHARED` `McdcAuswertungen` `McdcWahr` `O_APPEND` `O_CREAT` `O_RDONLY` `O_RDWR` `O_TRUNC` `O_WRONLY` `PROT_NONE` `PROT_READ` `PROT_RW` `PROT_WRITE` `TmrFaultR12` `TmrFaultR13` `TmrFaultR14` `cap` `cpu_cli` `cpu_hlt` `cpu_rdmsr` `cpu_sti` `cpu_wrmsr` `is_tmr` `len` `sys_affinity_hint` `sys_ai_ctx_create` `sys_ai_ctx_destroy` `sys_ai_embed` `sys_ai_index_create` `sys_ai_index_delete` `sys_ai_index_insert` `sys_ai_infer` `sys_ai_infer_sync` `sys_ai_model_info` `sys_ai_model_load` `sys_ai_model_unload` `sys_ai_search` `sys_ai_token_count` `sys_cap_create` `sys_cap_restrict` `sys_cap_rights` `sys_channel_create` `sys_channel_recv` `sys_channel_send` `sys_clock_get` `sys_clock_set` `sys_content_id` `sys_context_pop` `sys_context_push` `sys_cpu_count` `sys_cpu_topology` `sys_debug_print` `sys_dns_query` `sys_dream_register` `sys_dream_unregister` `sys_envlist` `sys_envlistbuf` `sys_event_recv` `sys_event_recv_pid` `sys_event_recv_timeout` `sys_event_send` `sys_fb_map_user` `sys_get_mouse_btn` `sys_get_mouse_x` `sys_get_mouse_y` `sys_getenv` `sys_gid_get` `sys_graph_edge_add` `sys_graph_edge_remove` `sys_graph_node_create` `sys_graph_query` `sys_icmp_ping` `sys_intent_cancel` `sys_intent_submit` `sys_intent_wait` `sys_iofs_compact` `sys_iofs_mount` `sys_iofs_page_info` `sys_iofs_sandbox_enter` `sys_iofs_sandbox_exit` `sys_iofs_select` `sys_iofs_vol_active` `sys_iofs_vol_count` `sys_irq_bind` `sys_kbd_poll` `sys_lyra_event` `sys_memory_recall` `sys_memory_search` `sys_memory_store` `sys_mmap_device` `sys_mount_count` `sys_mount_dev` `sys_mount_list` `sys_mutex_lock` `sys_mutex_unlock` `sys_net_get_dns` `sys_net_get_gw` `sys_net_get_info` `sys_net_get_ip` `sys_net_get_mac` `sys_net_get_mask` `sys_net_recv` `sys_net_send` `sys_net_set` `sys_notify_create` `sys_notify_recv` `sys_notify_send` `sys_numa_alloc` `sys_perf_counter` `sys_pledge` `sys_port_in` `sys_port_out` `sys_power` `sys_priority` `sys_rdtsc` `sys_readdir` `sys_rtc_datetime` `sys_rtc_read` `sys_seccomp` `sys_sem_annotate` `sys_sem_create` `sys_sem_destroy` `sys_sem_post` `sys_sem_query` `sys_sem_wait` `sys_set_console` `sys_set_mouse_bounds` `sys_setenv` `sys_shm_create` `sys_shm_map` `sys_shm_unmap` `sys_sig_poll` `sys_sig_post` `sys_signal_mask` `sys_sleep_ns` `sys_spawn` `sys_stack_trace` `sys_symlink` `sys_task_await` `sys_task_cancel` `sys_task_group_add` `sys_task_group_await` `sys_task_group_create` `sys_task_spawn` `sys_tcp_close` `sys_tcp_connect` `sys_tcp_recv` `sys_tcp_send` `sys_tcp_status` `sys_thread_exit` `sys_thread_spawn` `sys_time_ns` `sys_timeline_query` `sys_timer_create` `sys_timer_set` `sys_timer_wait` `sys_trace_event` `sys_udp_close` `sys_udp_open` `sys_uid_get` `sys_umount` `sys_unveil` `sys_utime_fd` `sys_version` `sys_vsync_wait` `sys_wait` `sys_watchpoint_clear` `sys_watchpoint_set` `sys_win_create` `sys_win_destroy` `sys_win_get_fb` `sys_win_get_table_phys` `sys_win_move` `sys_win_raise` `sys_win_resize` `sys_yield` `tmr_upgrade`

## Pilot std.fs

Gemessen mit \`--gc-functions\` gegen eine Grundlinie, die nur \`std.fs\` importiert.
Stellen der Grundlinie fehlen in der Spalte.
Die Rechtespalte nennt \`fs.*\`-Namen, sobald einer den Syscall freigibt.

| Funktion | Syscalls (Nummer) | Recht laut Filter (Grundlinie = ohne) |
|---|---|---|
| `ODirectoryFlag` | - | - |
| `StatOffMode` | - | - |
| `IsValidFd` | - | - |
| `FileExists` | open (2), close (3) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `IsDirectory` | open (2), close (3) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `IsFile` | open (2), close (3) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `Mkdir` | mkdir (83) | mkdir: `fs.create` |
| `Rmdir` | rmdir (84) | rmdir: `fs.delete` |
| `Remove` | rmdir (84), unlink (87) | rmdir: `fs.delete`; unlink: `fs.delete` |
| `Rename` | rename (82) | rename: `fs.create` und `fs.delete` |
| `Chmod` | chmod (90) | chmod: `fs.perm` |
| `FileCopy` | read (0), write (1), munmap (11), gettid (186), open (2), exit_group (231), newfstatat (262), madvise (28), close (3), stat (4), mmap (9), chmod (90) | read: `fs.read` oder `fs.write`; open: `fs.read` oder `fs.write` oder `fs.create`; newfstatat: `fs.read` oder `fs.write` oder `fs.meta`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write`; stat: `fs.meta`; chmod: `fs.perm` |
| `FileMove` | read (0), write (1), munmap (11), gettid (186), open (2), exit_group (231), newfstatat (262), madvise (28), close (3), stat (4), rename (82), rmdir (84), unlink (87), mmap (9), chmod (90) | read: `fs.read` oder `fs.write`; open: `fs.read` oder `fs.write` oder `fs.create`; newfstatat: `fs.read` oder `fs.write` oder `fs.meta`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write`; stat: `fs.meta`; rename: `fs.create` und `fs.delete`; rmdir: `fs.delete`; unlink: `fs.delete`; chmod: `fs.perm` |
| `FileReadFree` | munmap (11), mmap (9) | - |
| `ReadFile` | read (0), open (2), close (3) | read: `fs.read` oder `fs.write`; open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `WriteFile` | write (1), open (2), close (3) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `AppendFile` | write (1), open (2), close (3) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write` |
| `DeleteFile` | unlink (87) | unlink: `fs.delete` |
| `FileSize` | write (1), munmap (11), gettid (186), exit_group (231), newfstatat (262), madvise (28), stat (4), mmap (9) | newfstatat: `fs.read` oder `fs.write` oder `fs.meta`; madvise: `memory.mmap` oder `process.fork`; stat: `fs.meta` |
| `StdoutWrite` | write (1) | - |
| `StderrWrite` | write (1) | - |
| `PutChar` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), mmap (9) | madvise: `memory.mmap` oder `process.fork` |
| `PathNormalize` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), mmap (9) | madvise: `memory.mmap` oder `process.fork` |
| `PathContainedIn` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), mmap (9) | madvise: `memory.mmap` oder `process.fork` |
| `PathDir` | - | - |
| `PathExt` | - | - |
| `PathBase` | - | - |
| `DirList` | write (1), munmap (11), gettid (186), open (2), getdents64 (217), exit_group (231), madvise (28), close (3), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; getdents64: `fs.meta`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write` |
| `DirListTruncated` | - | - |
| `DirEntryCount` | - | - |
| `DirEntryType` | - | - |
| `DirEntryName` | - | - |
| `DirEntryTypeAt` | - | - |
| `DirFree` | munmap (11), mmap (9) | - |
| `PathResolve` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), mmap (9) | madvise: `memory.mmap` oder `process.fork` |
| `PathJoin` | - | - |
| `IsAbsolutePath` | - | - |
| `FileStat` | stat (4) | stat: `fs.meta` |
| `FileSizeFast` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), stat (4), mmap (9) | madvise: `memory.mmap` oder `process.fork`; stat: `fs.meta` |
| `FileModTime` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), stat (4), mmap (9) | madvise: `memory.mmap` oder `process.fork`; stat: `fs.meta` |
| `FileAccessTime` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), stat (4), mmap (9) | madvise: `memory.mmap` oder `process.fork`; stat: `fs.meta` |
| `FilePerm` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), stat (4), mmap (9) | madvise: `memory.mmap` oder `process.fork`; stat: `fs.meta` |
| `IsLink` | write (1), munmap (11), gettid (186), exit_group (231), madvise (28), lstat (6), mmap (9) | madvise: `memory.mmap` oder `process.fork`; lstat: `fs.meta` |
| `Symlink` | symlink (88) | symlink: `fs.create` |
| `ReadLink` | readlink (89) | readlink: `fs.read` |
| `ReadLinkStr` | readlink (89) | readlink: `fs.read` |
| `MkdirAll` | open (2), close (3), mkdir (83) | open: `fs.read` oder `fs.write` oder `fs.create`; close: `fs.read` oder `fs.write`; mkdir: `fs.create` |
| `DirWalk` | write (1), munmap (11), gettid (186), open (2), getdents64 (217), exit_group (231), madvise (28), close (3), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; getdents64: `fs.meta`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write` |
| `DirWalkTruncated` | - | - |
| `DirWalkCount` | - | - |
| `DirWalkPath` | - | - |
| `DirWalkType` | - | - |
| `DirWalkFree` | munmap (11), mmap (9) | - |
| `MkDirAll` | write (1), munmap (11), gettid (186), open (2), exit_group (231), madvise (28), close (3), mkdir (83), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write`; mkdir: `fs.create` |
| `Readlink` | readlink (89) | readlink: `fs.read` |
| `MkTemp` | write (1), munmap (11), gettid (186), open (2), clock_gettime (228), exit_group (231), madvise (28), getpid (39), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; clock_gettime: `system.time`; madvise: `memory.mmap` oder `process.fork` |
| `TmpFile` | write (1), munmap (11), gettid (186), open (2), clock_gettime (228), exit_group (231), madvise (28), close (3), getpid (39), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; clock_gettime: `system.time`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write` |
| `GlobMatch` | - | - |
| `FileGlob` | write (1), munmap (11), gettid (186), open (2), getdents64 (217), exit_group (231), madvise (28), close (3), mmap (9) | open: `fs.read` oder `fs.write` oder `fs.create`; getdents64: `fs.meta`; madvise: `memory.mmap` oder `process.fork`; close: `fs.read` oder `fs.write` |
| `GlobTruncated` | - | - |
| `GlobCount` | - | - |
| `GlobGet` | - | - |
| `GlobFree` | munmap (11), mmap (9) | - |
