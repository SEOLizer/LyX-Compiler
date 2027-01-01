// #3785: Verteiler fuer macos-arm64. EmitARM64 setzt an jede Syscall-Stelle
// `bl dispatch` statt `svc #0`; x8 = Linux-arm64-Nummer, x0..x5 = Argumente.
// Ergebnis in x0, Fehler als -errno (BSD: Carry + positives errno). Alle
// anderen Register und NZCV bleiben wie beim Linux-Kern erhalten.
// Nach Aenderungen: tests/macos_dispatch_3785_test.sh --neu erzeugt die Bytes
// in macos_dispatch.lyx neu.
.macro bsd nr
  mov x16, #\nr
  svc #0x80
  b.cc 1f
  neg x0, x0
1:
.endm
.macro wenn nr, ziel
  cmp x8, #\nr
  b.ne 9f
  b \ziel
9:
.endm
.macro einfach linux, nr
  cmp x8, #\linux
  b.ne 9f
  bsd \nr
  b ende
9:
.endm

dispatch:
  stp x29, x30, [sp, #-16]!
  sub sp, sp, #144
  stp x1, x2, [sp]
  stp x3, x4, [sp, #16]
  stp x5, x6, [sp, #32]
  stp x7, x8, [sp, #48]
  stp x9, x10, [sp, #64]
  stp x11, x12, [sp, #80]
  stp x13, x14, [sp, #96]
  stp x15, x16, [sp, #112]
  mrs x9, nzcv
  stp x17, x9, [sp, #128]

  wenn 93, l_exit
  wenn 94, l_exit
  einfach 63, 3            // read
  einfach 64, 4            // write
  einfach 57, 6            // close
  einfach 62, 199          // lseek
  einfach 172, 20          // getpid
  einfach 129, 37          // kill
  einfach 215, 73          // munmap
  einfach 226, 74          // mprotect
  einfach 23, 41           // dup
  einfach 46, 201          // ftruncate
  einfach 82, 95           // fsync
  einfach 83, 187          // fdatasync
  einfach 173, 39          // getppid
  einfach 174, 24          // getuid
  einfach 176, 47          // getgid
  einfach 166, 60          // umask
  einfach 221, 59          // execve
  einfach 260, 7           // wait4
  einfach 45, 200          // truncate
  einfach 49, 12           // chdir
  einfach 65, 120          // readv
  einfach 66, 121          // writev
  einfach 67, 153          // pread64
  einfach 68, 154          // pwrite64
  einfach 204, 32          // getsockname
  einfach 205, 31          // getpeername
  wenn 36, l_symlinkat
  wenn 48, l_faccessat
  wenn 53, l_fchmodat
  wenn 78, l_readlinkat
  wenn 233, l_madvise
  einfach 198, 97          // socket
  einfach 199, 135         // socketpair
  einfach 200, 104         // bind
  einfach 201, 106         // listen
  einfach 202, 30          // accept
  einfach 203, 98          // connect
  einfach 206, 133         // sendto
  einfach 207, 29          // recvfrom
  einfach 208, 105         // setsockopt
  einfach 209, 118         // getsockopt
  einfach 210, 134         // shutdown
  wenn 24, l_dup3
  wenn 25, l_fcntl
  wenn 34, l_mkdirat
  wenn 35, l_unlinkat
  wenn 56, l_openat
  wenn 59, l_pipe2
  wenn 61, l_getdents
  wenn 79, l_fstatat
  wenn 80, l_fstat
  wenn 101, l_nanosleep
  wenn 113, l_clock
  wenn 115, l_clock_nanosleep
  wenn 220, l_clone
  wenn 222, l_mmap
  wenn 276, l_renameat2
  wenn 278, l_getrandom
  b l_unbekannt

ende:                      // -BSD-errno -> -Linux-errno (dieselbe Tabelle wie x86)
  cmn x0, #106
  b.lt 1f
  tbz x0, #63, 1f
  neg x9, x0
  adr x10, errtab - 1
  ldrb w0, [x10, x9]
  neg x0, x0
1:
  ldp x17, x9, [sp, #128]
  msr nzcv, x9
  ldp x1, x2, [sp]
  ldp x3, x4, [sp, #16]
  ldp x5, x6, [sp, #32]
  ldp x7, x8, [sp, #48]
  ldp x9, x10, [sp, #64]
  ldp x11, x12, [sp, #80]
  ldp x13, x14, [sp, #96]
  ldp x15, x16, [sp, #112]
  add sp, sp, #144
  ldp x29, x30, [sp], #16
  ret

einval:
  mov x0, #-22
  b ende
enosys:                    // BSD ENOSYS 78 -> Linux 38
  mov x0, #-78
  b ende

l_exit:
  mov x16, #1
  svc #0x80
  brk #0

errtab:                    // Index = BSD-errno 1..106, Wert = Linux-errno
  .byte 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 35, 12, 13, 14, 15, 16
  .byte 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32
  .byte 33, 34, 11, 115, 114, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98
  .byte 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 40, 36, 112
  .byte 113, 39, 11, 87, 122, 116, 66, 71, 71, 71, 71, 71, 37, 38, 22, 13
  .byte 13, 5, 5, 75, 8, 8, 8, 8, 125, 43, 42, 84, 61, 74, 72, 61
  .byte 67, 63, 60, 71, 62, 95, 1, 131, 130, 105
  .balign 4

.macro atfd reg
  cmn \reg, #100
  b.ne 2f
  mov \reg, #-2
2:
.endm
l_symlinkat:               // (ziel, dirfd, pfad)
  atfd x1
  bsd 474
  b ende
l_readlinkat:
  atfd x0
  bsd 473
  b ende
l_faccessat:               // der Linux-Syscall hat kein flags-Argument
  atfd x0
  mov x3, #0
  bsd 466
  b ende
l_fchmodat:
  atfd x0
  mov x3, #0
  bsd 467
  b ende
l_madvise:                 // Werte 0..4 sind gleich, sonst EINVAL
  cmp x2, #4
  b.hi einval
  bsd 75
  b ende

l_dup3:                    // dup3(old, neu, flags): flags nur 0
  cbnz x2, einval
  bsd 90
  b ende

// AT_FDCWD: Linux -100, BSD -2

l_mkdirat:
  atfd x0
  bsd 475
  b ende
l_unlinkat:                // AT_REMOVEDIR: Linux 0x200, BSD 0x80
  atfd x0
  cbz x2, 3f
  cmp x2, #0x200
  b.ne einval
  mov x2, #0x80
3:
  bsd 472
  b ende
l_renameat2:
  cbnz x4, enosys
  atfd x0
  atfd x2
  bsd 465
  b ende

// O_*-Flags Linux (arm64 und x86-Werte fuer DIRECTORY/NOFOLLOW) -> BSD.
.macro flag lin, bsdw
  tst x2, #\lin
  b.eq 4f
  mov x10, #\bsdw
  orr x9, x9, x10
4:
.endm
l_openat:
  atfd x0
  movz x9, #0xCFC3
  movk x9, #0xB, lsl #16
  bics xzr, x2, x9
  b.ne einval
  and x9, x2, #3
  flag 0x40, 0x200         // O_CREAT
  flag 0x80, 0x800         // O_EXCL
  flag 0x200, 0x400        // O_TRUNC
  flag 0x400, 0x8          // O_APPEND
  flag 0x800, 0x4          // O_NONBLOCK
  flag 0x4000, 0x100000    // O_DIRECTORY (arm64)
  flag 0x10000, 0x100000   // O_DIRECTORY (x86-Wert der stdlib)
  flag 0x8000, 0x100       // O_NOFOLLOW (arm64)
  flag 0x20000, 0x100      // O_NOFOLLOW (x86-Wert)
  flag 0x80000, 0x1000000  // O_CLOEXEC
  mov x2, x9
  bsd 463
  b ende

l_fcntl:                   // F_GETFL/F_SETFL: O_NONBLOCK/O_APPEND umrechnen
  cmp x1, #1030            // F_DUPFD_CLOEXEC: BSD 67
  b.ne 9f
  mov x1, #67
  b 5f
9:
  cmp x1, #4               // Linux-Sperrkommandos (5..) heissen unter BSD anderes
  b.hi einval
  b.ne 5f
  mov x9, #~0xC03
  tst x2, x9
  b.ne einval
  and x9, x2, #3
  tbz x2, #11, 6f
  orr x9, x9, #4
6:
  tbz x2, #10, 7f
  orr x9, x9, #8
7:
  mov x2, x9
5:
  cmp x1, #3
  b.eq 8f
  bsd 92
  b ende
8:
  bsd 92
  tbnz x0, #63, ende
  and x9, x0, #3
  tbz x0, #2, 6f
  orr x9, x9, #0x800
6:
  tbz x0, #3, 7f
  orr x9, x9, #0x400
7:
  mov x0, x9
  b ende

l_mmap:                    // MAP_ANONYMOUS 0x20 -> MAP_ANON 0x1000
  tbz x3, #5, 3f
  and x3, x3, #~0x20
  orr x3, x3, #0x1000
3:
  bsd 197
  b ende

l_getrandom:               // getentropy(buf, <= 256) in Stuecken
  mov x9, x0               // buf
  mov x10, x1              // len
  mov x11, x1              // Rest
2:
  cbz x11, 3f
  mov x0, x9
  mov x1, x11
  cmp x1, #256
  b.ls 4f
  mov x1, #256
4:
  mov x12, x1
  mov x16, #500
  svc #0x80
  b.cs 5f
  add x9, x9, x12
  sub x11, x11, x12
  b 2b
3:
  mov x0, x10
  b ende
5:
  neg x0, x0
  b ende

l_nanosleep:               // select(0,0,0,0,timeval); ts = {sec, nsec}
  sub sp, sp, #32
l_nanosleep_frei:          // x0 = ts, [sp..sp+32) gehoert diesem Rumpf
  ldp x9, x10, [x0]
  tbnz x9, #63, 7f
  movz x11, #0xCA00
  movk x11, #0x3B9A, lsl #16
  cmp x10, x11
  b.hs 7f
  movz x11, #0xE100        // select nimmt hoechstens 1e8 s
  movk x11, #0x5F5, lsl #16
  cmp x9, x11
  csel x9, x11, x9, gt
  add x10, x10, #999       // aufrunden auf Mikrosekunden
  mov x11, #1000
  udiv x10, x10, x11
  stp x9, x10, [sp]
  mov x0, #0
  mov x1, #0
  mov x2, #0
  mov x3, #0
  mov x4, sp
  mov x16, #93
  svc #0x80
  add sp, sp, #32
  b.cc 6f
  neg x0, x0
  b ende
6:
  mov x0, #0
  b ende
7:
  add sp, sp, #32
  b einval

l_clock:                   // clock_gettime(id, ts)
  bl jetzt
  b ende
jetzt:                     // x0 = clk, x1 = ts; x0 = 0 oder -errno
  cmp x0, #0
  b.eq 2f
  cmp x0, #5               // REALTIME_COARSE
  b.eq 2f
  cmp x0, #1               // MONOTONIC, RAW, COARSE, BOOTTIME: Zaehler des Kerns
  b.eq 3f
  cmp x0, #4
  b.eq 3f
  cmp x0, #6
  b.eq 3f
  cmp x0, #7
  b.eq 3f
  mov x0, #-22
  ret
3:
  mrs x9, cntvct_el0
  mrs x10, cntfrq_el0
  udiv x11, x9, x10
  msub x12, x11, x10, x9
  movz x13, #0xCA00
  movk x13, #0x3B9A, lsl #16
  mul x12, x12, x13
  udiv x12, x12, x10
  stp x11, x12, [x1]
  mov x0, #0
  ret
2:
  mov x9, x1
  sub sp, sp, #16
  stp xzr, xzr, [sp]
  mov x0, sp
  mov x1, #0
  mov x2, #0
  mov x16, #116            // gettimeofday
  svc #0x80
  b.cs 5f
  ldr x10, [sp]
  ldr w11, [sp, #8]
  mov x12, #1000
  mul x11, x11, x12
  stp x10, x11, [x9]
  add sp, sp, #16
  mov x0, #0
  ret
5:
  add sp, sp, #16
  neg x0, x0
  ret

l_clock_nanosleep:         // (clk, flags, req, rem); TIMER_ABSTIME = Differenz warten
  cbz x1, 6f
  cmp x1, #1
  b.ne einval
  sub sp, sp, #32
  str x2, [sp, #16]
  mov x1, sp
  bl jetzt
  cbnz x0, 5f
  ldr x2, [sp, #16]
  ldp x9, x10, [x2]
  ldp x11, x12, [sp]
  sub x9, x9, x11
  subs x10, x10, x12
  b.ge 4f
  movz x11, #0xCA00
  movk x11, #0x3B9A, lsl #16
  add x10, x10, x11
  sub x9, x9, #1
4:
  tbnz x9, #63, 7f
  stp x9, x10, [sp]
  mov x0, sp
  b l_nanosleep_frei
7:
  mov x0, #0
5:
  add sp, sp, #32
  b ende
6:
  mov x0, x2
  b l_nanosleep

l_pipe2:                   // BSD pipe liefert die Deskriptoren in x0/x1
  cbnz x1, einval
  mov x9, x0
  mov x16, #42
  svc #0x80
  b.cs 5f
  stp w0, w1, [x9]
  mov x0, #0
  b ende
5:
  neg x0, x0
  b ende

l_clone:                   // nur fork: flags == SIGCHLD, kein Kind-Stack
  cmp x0, #17
  b.ne enosys
  cbnz x1, enosys
  mov x16, #2
  svc #0x80
  b.cs 5f
  cbz x1, ende             // x1 = 1 im Kind
  mov x0, #0
  b ende
5:
  neg x0, x0
  b ende

l_getdents:                // getdirentries64; d_type 20->18, Name 21->19
  sub sp, sp, #16
  mov x3, sp
  mov x16, #344
  svc #0x80
  add sp, sp, #16
  b.cc 2f
  neg x0, x0
  b ende
2:
  ldr x1, [sp]             // buf (gerettetes x1)
  add x2, x1, x0           // Ende
3:
  cmp x1, x2
  b.hs ende
  ldrh w9, [x1, #16]       // d_reclen
  cbz w9, ende
  ldrb w10, [x1, #20]
  strb w10, [x1, #18]
  add x11, x1, #21
  add x12, x1, #19
4:
  ldrb w10, [x11], #1
  strb w10, [x12], #1
  cbnz w10, 4b
  add x1, x1, x9
  b 3b

// BSD stat64 (144 Byte) -> Linux asm-generic struct stat (128 Byte).
l_fstat:
  mov x9, x1
  sub sp, sp, #144
  mov x1, sp
  mov x16, #339
  svc #0x80
  b wandeln
l_fstatat:                 // AT_SYMLINK_NOFOLLOW: Linux 0x100, BSD 0x20
  atfd x0
  cbz x3, 2f
  cmp x3, #0x100
  b.ne einval
  mov x3, #0x20
2:
  mov x9, x2
  sub sp, sp, #144
  mov x2, sp
  mov x16, #470
  svc #0x80
wandeln:
  b.cc 2f
  add sp, sp, #144
  neg x0, x0
  b ende
2:
  ldrsw x10, [sp]
  str x10, [x9]            // st_dev
  ldr x10, [sp, #8]
  str x10, [x9, #8]        // st_ino
  ldrh w10, [sp, #4]
  str w10, [x9, #16]       // st_mode
  ldrh w10, [sp, #6]
  str w10, [x9, #20]       // st_nlink
  ldr x10, [sp, #16]
  str x10, [x9, #24]       // st_uid, st_gid
  ldrsw x10, [sp, #24]
  str x10, [x9, #32]       // st_rdev
  str xzr, [x9, #40]
  ldr x10, [sp, #96]
  str x10, [x9, #48]       // st_size
  ldr w10, [sp, #112]
  str x10, [x9, #56]       // st_blksize
  ldr x10, [sp, #104]
  str x10, [x9, #64]       // st_blocks
  ldp x10, x11, [sp, #32]
  stp x10, x11, [x9, #72]  // atime
  ldp x10, x11, [sp, #48]
  stp x10, x11, [x9, #88]  // mtime
  ldp x10, x11, [sp, #64]
  stp x10, x11, [x9, #104] // ctime
  str xzr, [x9, #120]
  add sp, sp, #144
  mov x0, #0
  b ende

l_unbekannt:               // laut: "lyxc-macOS: Linux-Syscall N ..." und exit 1
  sub sp, sp, #32
  add x10, sp, #31
  mov w11, #10
  strb w11, [x10]
  mov x9, x8
  mov x12, #10
2:
  udiv x11, x9, x12
  msub x13, x11, x12, x9
  add w13, w13, #48
  strb w13, [x10, #-1]!
  mov x9, x11
  cbnz x9, 2b
  mov x14, x10
  mov x0, #2
  adr x1, text
  mov x2, #textende - text
  mov x16, #4
  svc #0x80
  mov x0, #2
  mov x1, x14
  add x2, sp, #32
  sub x2, x2, x14
  mov x16, #4
  svc #0x80
  mov x0, #1
  mov x16, #1
  svc #0x80
  brk #0
text:
  .ascii "lyxc-macOS: Syscall ohne BSD-Entsprechung (#3785), Linux-Nummer "
textende:
  .balign 4
