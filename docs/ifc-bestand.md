# Information Flow Contracts: Bestand für Typidentität, Senken und Quellen (#3705)

Diese Referenz hält fest, wo lyxc Typidentität behält und wohin Daten heute gelangen.
Gemessen mit lyxc 1.3.9A, Quellstand e2855e1b1, Linux x86-64.
Status: Entwurf, Fachprüfung offen. Das Compilerverhalten ist unverändert.

Die Tabellen erzeugt `tools/ifc_inventur.py` (`typen`, `senken`, `std`, `abgleich`).
Die Probequellen stehen im Werkzeug.

## Befunde

Die Prämissen des Issues stimmen (Sonden T1 bis T8).
Die Identität von Struct-Typen ging an diesen Stellen verloren (T14 bis T20, ohne T15):
Indexausdruck, `return`, Funktionszeiger, Cast und importierte Typen. Seit #3819 prüft sema
alle außer dem Cast (T18); der Cast ist die ausdrückliche Umwandlung und bleibt offen.
Die Feldzuweisung (T15) prüft seit #2826 den Typ des Feldes und weist `w.b := a` ab.
Ein Typalias eines Grundtyps ist durchsichtig. Darauf kann ein Label nicht aufbauen.

## Wo die Identität im Quelltext steht

| Stelle | Verhalten |
|---|---|
| `UserTypeSym` in `src/sema.lyx` | liefert ein Symbol nur für benannte `struct`, `enum` und `class` |
| `_exprUserSym` in `src/sema.lyx` | deckt nur einzelne Ausdrucksformen ab; sonst -1 und damit keine Prüfung |
| `_userIdentMismatch` in `src/sema.lyx` | überspringt Casts; importierte Deklarationen sind unentscheidbar |
| `src/ir_lower.lyx` | kennt `UserTypeSym` nicht; `_localTypeNode` dient nur dem Layout |

## Sonden zur Typidentität und zu Umgehungen

Stand nach #3712. Vor #3708 waren T1 und T2 ein „unbekanntes Attribut“.

| Nr. | Gruppe | Sonde | Ergebnis | Meldung |
|---:|---|---|---|---|
| T1 | Attribute | `@confidential` vor `type` | uebersetzt |  |
| T2 | Attribute | `@confidential` vor `fn` | abgewiesen | Parse error at line 1: LYX-IFC-002: @confidential gilt nur fuer struct type-Aliase, nicht fuer eine Funktion (#3706) |
| T3 | Attribute | Attribut an einem Struct-Feld | abgewiesen | Parse error at line 1: expected IDENT, got @ '@' |
| T4 | Attribute | Parametertyp `string` | abgewiesen | sema error (line 1): unknown param type 'string' |
| T5 | Alias | Alias `Password` an `var s: pchar` | uebersetzt |  |
| T6 | Alias | Alias an Parameter `pchar` | uebersetzt |  |
| T7 | Alias | Alias `Password` an Alias `Name` | uebersetzt |  |
| T8 | Alias | Alias `Pin` an Alias `Alter` (int64) | uebersetzt |  |
| T9 | Struct | Variable als Argument | abgewiesen | sema error (line 4): Argument: anderer benannter Typ |
| T10 | Struct | Initialisierung `var b: B := a` | abgewiesen | sema error (line 3): Initialisierung: anderer benannter Typ |
| T11 | Struct | Zuweisung `b := a` | abgewiesen | sema error (line 3): Zuweisung: anderer benannter Typ |
| T12 | Struct | Feld als Argument `f(w.a)` | abgewiesen | sema error (line 5): Argument: anderer benannter Typ |
| T13 | Struct | Aufrufergebnis `f(mk())` | abgewiesen | sema error (line 5): Argument: anderer benannter Typ |
| T14 | Struct | Indexausdruck `f(a[0])` | abgewiesen | sema error (line 4): Argument: anderer benannter Typ |
| T15 | Struct | Feldzuweisung `w.b := a` | abgewiesen | sema error (line 4): Zuweisung: anderer benannter Typ |
| T16 | Struct | `return a` in `fn g(): B` | abgewiesen | sema error (line 3): Rueckgabe: anderer benannter Typ (#3819) |
| T17 | Struct | Aufruf ueber Funktionszeiger | abgewiesen | sema error (line 4): Argument: anderer benannter Typ |
| T18 | Struct | Cast `a as B` | uebersetzt |  |
| T19 | Struct | importierte Typen: Variable `f(a)` | abgewiesen | sema error (line 2): Argument: anderer benannter Typ |
| T20 | Struct | importierte Typen: `f(mk())` | abgewiesen | sema error (line 2): Argument: anderer benannter Typ |
| T21 | Enum | Variable an anderes Enum | abgewiesen | sema error (line 4): Argument: anderer benannter Typ |
| T22 | Klasse | Variable an andere Klasse | abgewiesen | sema error (line 4): Argument: anderer benannter Typ |
| T23 | Umgehung | Cast ueber `int64` und zurueck | uebersetzt |  |
| T24 | Umgehung | Rohspeicher `poke64`/`peek64` | uebersetzt |  |
| T25 | Umgehung | `asm` mit Ausgabeoperand | uebersetzt |  |
| T26 | Umgehung | Funktionszeiger auf eigene Senke | uebersetzt |  |
| T27 | Umgehung | Builtin `PrintLn` als Funktionszeiger | abgewiesen | error: codegen: Bezeichner 'PrintLn' als Wert hat keine bekannte Herkunft (Local/Global/Konstante/Funktion) |
| T28 | Umgehung | FFI `puts` mit `@cap` | uebersetzt |  |
| T29 | Umgehung | FFI `dlopen` | abgewiesen | sema error (line 1): extern fn in FFI-Blacklist (Klasse 3) -- direkter Aufruf verboten |

## Senken: Builtins und `std.log`

Je Zeile wurde ein Markerwert übergeben und in der `strace`-Spur gesucht.
„an Kernel“ heißt: Der Wert erreicht den Kernel und wird nicht dauerhaft geschrieben.

| Senke | Parameter | Klasse | Ziel (Syscall-Spur) |
|---|---|---|---|
| `PrintStr` | s | uebertragen | stdout |
| `PrintLn` | s | uebertragen | stdout |
| `Print` | s | uebertragen | stdout |
| `Println` | s | uebertragen | stdout |
| `Printf` | fmt | uebertragen | stdout |
| `Printf` | Argument | uebertragen | stdout |
| `EPrint` | s | uebertragen | stderr |
| `EPrintLn` | s | uebertragen | stderr |
| `EPrintStr` | s | uebertragen | stderr |
| `EPrintStrLn` | s | uebertragen | stderr |
| `panic` | Fehlertext | uebertragen | stderr |
| `PrintInt` | n=424242 | uebertragen | stdout |
| `Inspect` | Wert | uebertragen | stderr |
| `trace_str` | s | uebertragen | stderr |
| `write` | buf | uebertragen | stdout |
| `write_raw` | buf | uebertragen | stdout |
| `sys_write` | buf | uebertragen | stdout |
| `open` | path | an Kernel | Pfad in open |
| `sys_open` | path | an Kernel | Pfad in open |
| `FileReadAll` | path | an Kernel | Pfad in open |
| `FileWriteAll` | path | gespeichert | Dateiname (open) |
| `FileWriteAll` | data | gespeichert | Dateiinhalt |
| `mkdir` | path | gespeichert | Dateiname (mkdir) |
| `rmdir` | path | an Kernel | Pfad in rmdir |
| `unlink` | path | an Kernel | Pfad in unlink |
| `rename` | alt | gespeichert | Dateiname (rename) |
| `rename` | neu | gespeichert | Dateiname (rename) |
| `symlink` | ziel | gespeichert | Dateiname (symlink) |
| `symlink` | link | gespeichert | Dateiname (symlink) |
| `chmod` | path | an Kernel | Pfad in chmod |
| `stat` | path | an Kernel | Pfad in stat |
| `readlink` | path | an Kernel | Pfad in readlink |
| `sys_execve` | path | uebertragen | anderes Programm |
| `sys_execve` | argv[0] | uebertragen | anderes Programm |
| `sys_execve` | argv[1] | uebertragen | anderes Programm |
| `sys_execve` | envp[0] | uebertragen | anderes Programm |
| `sys_sendto` | buf | uebertragen | Netz |
| `sys_send` | buf | uebertragen | Netz |
| `StrConcat` | a | nur lokal (in keinem Syscall) | - |
| `StrConcat` | b | nur lokal (in keinem Syscall) | - |
| `StrCopy` | src | nur lokal (in keinem Syscall) | - |
| `std.log log_debug` | msg | uebertragen | stdout |
| `std.log log_info` | msg | uebertragen | stdout |
| `std.log log_warn` | msg | uebertragen | stdout |
| `std.log log_error` | msg | uebertragen | stdout |
| `std.log log_fatal` | msg | uebertragen | stdout |
| `std.log log_infof` | msg | uebertragen | stdout |
| `std.log log_infof` | n=424242 | uebertragen | stdout |
| `std.log log_info_kv` | event | uebertragen | stdout |
| `std.log log_info_kv` | key | uebertragen | stdout |
| `std.log log_info_kv` | value | uebertragen | stdout |
| `std.log log_section_enter` | name | uebertragen | stdout |
| `std.log log_app_start` | name | uebertragen | stdout |
| `std.log log_set_file + log_info` | path | gespeichert | Dateiname (open) |
| `std.log log_set_file + log_info` | msg | gespeichert | Dateiinhalt |
| `PrintBool` | b=true | uebertragen | stdout |
| `EPrintBool` | b=true | uebertragen | stderr |
| `EPrintInt` | n=424242 | uebertragen | stderr |
| `EPrintFloat` | x=424242 | uebertragen | stderr |
| `PrintFloat` | x=424242 | uebertragen | stdout |
| `PrintF64` | x=424242 | uebertragen | stdout |
| `PrintChar` | c=Q | uebertragen | stdout |
| `trace` | Text=TRACE | uebertragen | stderr |
| `trace_int` | n=424242 | uebertragen | stderr |
| `sys_bind` | addr (sun_path) | uebertragen | Netz |
| `sys_connect` | addr (sun_path) | uebertragen | Netz |
| `sys_pwrite64` | buf | gespeichert | Dateiinhalt |
| `sys_writev` | iov | uebertragen | stdout |
| `sys_sendmsg` | iov | uebertragen | Netz |
| `sys_sendmmsg` | iov | uebertragen | Netz |
| `sys_mkdir` | path | gespeichert | Dateiname (mkdir) |
| `sys_rename` | alt | gespeichert | Dateiname (rename) |
| `sys_rename` | neu | gespeichert | Dateiname (rename) |
| `sys_mount` | source | an Kernel | Pfad in mount |
| `sys_mount` | target | an Kernel | Pfad in mount |
| `sys_mount` | fstype | an Kernel | Pfad in mount |
| `sys_setxattr` | path | gespeichert | Dateiattribut |
| `sys_setxattr` | name | gespeichert | Dateiattribut |
| `sys_setxattr` | value | gespeichert | Dateiattribut |
| `sys_setsockopt` | optval | uebertragen | Netz |
| `sys_msgsnd` | msgp | uebertragen | anderes Programm |
| `sys_mq_timedsend` | msg | uebertragen | anderes Programm |
| `sys_ptrace` | data=0x67932 | an Kernel | Argument in ptrace |
| `sys_sendfile` | Inhalt der Quelldatei | uebertragen | stdout |
| `sys_io_uring_enter` | fd=424242 | an Kernel | Argument in io_uring_enter |

## Abgleich der Senkenliste gegen den Baum

Sendende Builtins laut Baum: 50, davon mit Markersonde: 50.

Die Markersonde belegt je Parameter, wohin der Wert geht. Zwei Grenzen:
`trace` hat keinen Parameter, und `sys_sendfile` kopiert im Kernel
(Nachweis an der Ausgabe, nicht an der Spur).

## Quellen

| Quelle | Beleg |
|---|---|
| Eingabe: `read`, `sys_read`, `sys_pread64`, `sys_readv`, `FileReadAll` | Syscall in `docs/cdc-effektquellen.md` |
| Netzempfang: `sys_recv`, `sys_recvfrom`, `sys_recvmsg` | Syscall in `docs/cdc-effektquellen.md` |
| Verzeichnis und Verweise: `getdents64`, `sys_readlinkat` | Syscall in `docs/cdc-effektquellen.md` |
| Prozessumgebung: `GetArg`, `GetArgV`, `GetEnvBlock` | Sonde übersetzt, kein Syscall |
| Datenbank | nur über `std.db`, siehe Kanaltabelle |
| Rohspeicher: `peek64` | Sonde T24 |

## Umgehungswege

| Weg | Sonde | Folge |
|---|---|---|
| Cast über `int64` | T23 | Identität weg |
| Rohspeicher | T24 | Identität weg |
| `asm` | T25 | Wert verlässt die Typprüfung |
| Funktionszeiger | T17, T26 | Senke nicht statisch bekannt |
| FFI | T28 | Ziel außerhalb des Compilers |
| Dynamisches Laden | T29 | `dlopen` abgewiesen |

## Kanäle der `std`-Funktionen

Je Funktion zählt, welche Syscalls sie über die Grundlinie des Imports hinaus erreichbar macht.
Das ist eine Aussage je Funktion, nicht je Parameter. Klassenmethoden fehlen.

Gemessen: 1429 Funktionen, nicht messbar: 0.
Die Probe übergibt Nullwerte, `"x"c` oder `0 as T`.
Nicht erfasst sind 11 Klassenmethoden. Sie gelten als mögliche Senke und Quelle.
`std/fs*` mit Rechten je Funktion steht außerdem in `docs/cdc-effektquellen.md`.

| Datei | Funktion | Parameter | Kanal (erreichbare Syscalls ueber der Import-Grundlinie) |
|---|---|---|---|
| `std/log.lyx` | `log_level_to_string` | level: int64 | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `set_log_level` | level: int64 | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `get_log_level` | - | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `log_debug` | msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_info` | msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_warn` | msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_error` | msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_fatal` | msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_debug_if` | cond: bool; msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_info_if` | cond: bool; msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_warn_if` | cond: bool; msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_error_if` | cond: bool; msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_section_enter` | name: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_section_exit` | name: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_app_start` | name: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_app_end` | code: int64 | Ausgabe (write/send) |
| `std/log.lyx` | `register_log_callback` | fn_ptr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `unregister_log_callback` | - | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `has_log_callback` | - | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `invoke_log_callback` | msg: pchar | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `log_set_file` | path: pchar | Datei |
| `std/log.lyx` | `log_set_color` | enabled: bool | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `log_set_timestamp` | enabled: bool | kein Ein-/Ausgabe-Syscall |
| `std/log.lyx` | `log_emit` | level: int64; msg: pchar | Ausgabe (write/send) |
| `std/log.lyx` | `log_debugf` | msg: pchar; n: int64 | Ausgabe (write/send) |
| `std/log.lyx` | `log_infof` | msg: pchar; n: int64 | Ausgabe (write/send) |
| `std/log.lyx` | `log_warnf` | msg: pchar; n: int64 | Ausgabe (write/send) |
| `std/log.lyx` | `log_errorf` | msg: pchar; n: int64 | Ausgabe (write/send) |
| `std/log.lyx` | `log_info_kv` | event: pchar; key: pchar; value: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintIntLn` | n: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintStrLn` | s: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `Print` | s: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintFloatLn` | x: f64 | kein Ein-/Ausgabe-Syscall |
| `std/io.lyx` | `PrintBoolLn` | b: bool | kein Ein-/Ausgabe-Syscall |
| `std/io.lyx` | `ExitProc` | code: int64 | kein Ein-/Ausgabe-Syscall |
| `std/io.lyx` | `BoolToStr` | b: bool | kein Ein-/Ausgabe-Syscall |
| `std/io.lyx` | `FloatToStr` | val: f64; prec: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfS` | fmt: pchar; a1: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfI` | fmt: pchar; a1: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfF` | fmt: pchar; a1: f64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfB` | fmt: pchar; a1: bool | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfSS` | fmt: pchar; a1: pchar; a2: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfSI` | fmt: pchar; a1: pchar; a2: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfIS` | fmt: pchar; a1: int64; a2: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfII` | fmt: pchar; a1: int64; a2: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfIF` | fmt: pchar; a1: int64; a2: f64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfFF` | fmt: pchar; a1: f64; a2: f64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfSSS` | fmt: pchar; a1: pchar; a2: pchar; a3: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfSIS` | fmt: pchar; a1: pchar; a2: int64; a3: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfISI` | fmt: pchar; a1: int64; a2: pchar; a3: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfIII` | fmt: pchar; a1: int64; a2: int64; a3: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfFFF` | fmt: pchar; a1: f64; a2: f64; a3: f64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfSSSS` | fmt: pchar; a1: pchar; a2: pchar; a3: pchar; a4: pchar | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfIIII` | fmt: pchar; a1: int64; a2: int64; a3: int64; a4: int64 | Ausgabe (write/send) |
| `std/io.lyx` | `PrintfISIF` | fmt: pchar; a1: int64; a2: pchar; a3: int64; a4: f64 | Ausgabe (write/send) |
| `std/fs.lyx` | `ODirectoryFlag` | - | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `StatOffMode` | - | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `IsValidFd` | f: fd | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `FileExists` | path: pchar | Datei |
| `std/fs.lyx` | `IsDirectory` | path: pchar | Datei |
| `std/fs.lyx` | `IsFile` | path: pchar | Datei |
| `std/fs.lyx` | `Mkdir` | path: pchar; mode: int64 | Datei |
| `std/fs.lyx` | `Rmdir` | path: pchar | Datei |
| `std/fs.lyx` | `Remove` | path: pchar | Datei |
| `std/fs.lyx` | `Rename` | oldPath: pchar; newPath: pchar | Datei |
| `std/fs.lyx` | `Chmod` | path: pchar; mode: int64 | Datei |
| `std/fs.lyx` | `FileCopy` | src: pchar; dest: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs.lyx` | `FileMove` | src: pchar; dest: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs.lyx` | `FileReadFree` | data: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `ReadFile` | path: pchar; buf: pchar; max_len: int64 | Datei, Eingabe (read/recv) |
| `std/fs.lyx` | `WriteFile` | path: pchar; buf: pchar; len: int64 | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `AppendFile` | path: pchar; buf: pchar; len: int64 | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `DeleteFile` | path: pchar | Datei |
| `std/fs.lyx` | `FileSize` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `StdoutWrite` | buf: pchar; len: int64 | Ausgabe (write/send) |
| `std/fs.lyx` | `StderrWrite` | buf: pchar; len: int64 | Ausgabe (write/send) |
| `std/fs.lyx` | `PutChar` | c: int64 | Ausgabe (write/send) |
| `std/fs.lyx` | `PathNormalize` | dest: pchar; src: pchar | Ausgabe (write/send) |
| `std/fs.lyx` | `PathContainedIn` | root: pchar; path: pchar | Ausgabe (write/send) |
| `std/fs.lyx` | `PathDir` | dest: pchar; path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `PathExt` | dest: pchar; path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `PathBase` | dest: pchar; path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirList` | path: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs.lyx` | `DirListTruncated` | dirlist: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirEntryCount` | dirlist: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirEntryType` | dirlist: int64; name: pchar; nameLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirEntryName` | dirlist: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirEntryTypeAt` | dirlist: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirFree` | dirlist: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `PathResolve` | dest: pchar; base: pchar; relative: pchar | Ausgabe (write/send) |
| `std/fs.lyx` | `PathJoin` | dest: pchar; a: pchar; b: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `IsAbsolutePath` | path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `FileStat` | path: pchar; statBuf: int64 | Datei |
| `std/fs.lyx` | `FileSizeFast` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `FileModTime` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `FileAccessTime` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `FilePerm` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `IsLink` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `Symlink` | target: pchar; linkPath: pchar | Datei |
| `std/fs.lyx` | `ReadLink` | path: pchar; buf: pchar; bufLen: int64 | Datei, Eingabe (read/recv) |
| `std/fs.lyx` | `ReadLinkStr` | path: pchar; buf: pchar; bufLen: int64 | Datei, Eingabe (read/recv) |
| `std/fs.lyx` | `MkdirAll` | path: pchar; mode: int64 | Datei |
| `std/fs.lyx` | `DirWalk` | root: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs.lyx` | `DirWalkTruncated` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirWalkCount` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirWalkPath` | result: int64; index: int64; outBuf: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirWalkType` | result: int64; index: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `DirWalkFree` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `MkDirAll` | path: pchar | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `Readlink` | path: pchar; buf: pchar; bufLen: int64 | Datei, Eingabe (read/recv) |
| `std/fs.lyx` | `MkTemp` | pathBuf: int64 | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `TmpFile` | - | Datei, Ausgabe (write/send) |
| `std/fs.lyx` | `GlobMatch` | pattern: pchar; name: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `FileGlob` | pattern: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs.lyx` | `GlobTruncated` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `GlobCount` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `GlobGet` | result: int64; index: int64; outBuf: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs.lyx` | `GlobFree` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Fstat` | fd: int64; statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `StatFileSize` | statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `StatMtime` | statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `StatMode` | statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `StatIsDir` | statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `StatIsFile` | statBuf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `PRead` | fd: int64; buf: int64; n: int64; off: int64 | Eingabe (read/recv) |
| `std/fs_ext.lyx` | `PWrite` | fd: int64; buf: int64; n: int64; off: int64 | Ausgabe (write/send) |
| `std/fs_ext.lyx` | `IovecSet` | buf: int64; idx: int64; base: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `IovecBase` | buf: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `IovecLen` | buf: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `ReadV` | fd: int64; iov: int64; iovcnt: int64 | Eingabe (read/recv) |
| `std/fs_ext.lyx` | `WriteV` | fd: int64; iov: int64; iovcnt: int64 | Ausgabe (write/send) |
| `std/fs_ext.lyx` | `FileAccess` | path: pchar; mode: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `FileReadable` | path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `FileWritable` | path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Fsync` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Fdatasync` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Truncate` | path: pchar; length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Ftruncate` | fd: int64; length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `GetCwd` | buf: int64; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Chdir` | path: pchar | kein Ein-/Ausgabe-Syscall |
| `std/fs_ext.lyx` | `Sendfile` | outFd: int64; inFd: int64; offsetPtr: int64; count: int64 | Ausgabe (write/send) |
| `std/fs/exfat.lyx` | `ExfatValid` | vol: ExfatVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/exfat.lyx` | `ExfatBytesPerCluster` | vol: ExfatVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/exfat.lyx` | `ExfatClusterSector` | vol: ExfatVolume; cluster: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/exfat.lyx` | `ExfatMount` | fd: int64; byteOffset: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatNextCluster` | vol: ExfatVolume; cluster: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatDirOpen` | vol: ExfatVolume; cluster: int64 | Ausgabe (write/send) |
| `std/fs/exfat.lyx` | `ExfatDirClose` | vol: ExfatVolume; ref d: ExfatDir | kein Ein-/Ausgabe-Syscall |
| `std/fs/exfat.lyx` | `ExfatDirNext` | vol: ExfatVolume; ref d: ExfatDir; ref e: ExfatEntry; nameBuf: int64; nameMax: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatVolumeLabel` | vol: ExfatVolume; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatSystemStream` | vol: ExfatVolume; art: int64; ref e: ExfatEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatUpcaseStoredChecksum` | vol: ExfatVolume | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatChecksum32` | daten: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/exfat.lyx` | `ExfatReadFile` | vol: ExfatVolume; e: ExfatEntry; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatFindInDir` | vol: ExfatVolume; dirCluster: int64; name: pchar; ref e: ExfatEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/exfat.lyx` | `ExfatFindPath` | vol: ExfatVolume; path: pchar; ref e: ExfatEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4Valid` | vol: Ext4Volume | kein Ein-/Ausgabe-Syscall |
| `std/fs/ext4.lyx` | `Ext4Mount` | fd: int64; byteOffset: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4InodeFree` | ino: Ext4Inode | kein Ein-/Ausgabe-Syscall |
| `std/fs/ext4.lyx` | `Ext4ReadInode` | vol: Ext4Volume; nr: int64; ref out: Ext4Inode | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4BlockOf` | vol: Ext4Volume; ino: Ext4Inode; logisch: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4ReadFile` | vol: Ext4Volume; ino: Ext4Inode; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4ReadLink` | vol: Ext4Volume; ino: Ext4Inode; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4DirOpen` | vol: Ext4Volume; ino: Ext4Inode | Ausgabe (write/send) |
| `std/fs/ext4.lyx` | `Ext4DirClose` | vol: Ext4Volume; ref d: Ext4Dir | Ausgabe (write/send) |
| `std/fs/ext4.lyx` | `Ext4DirNext` | vol: Ext4Volume; ref d: Ext4Dir; ref e: Ext4Entry; nameBuf: int64; nameMax: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4FindInDir` | vol: Ext4Volume; dir: Ext4Inode; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4FindPath` | vol: Ext4Volume; path: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ext4.lyx` | `Ext4VolumeLabel` | vol: Ext4Volume; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatClusterSector` | vol: FatVolume; cluster: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatVolumeValid` | vol: FatVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatBytesPerCluster` | vol: FatVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatMount` | fd: int64; lbaOffset: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatNextCluster` | vol: FatVolume; cluster: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatChainLength` | vol: FatVolume; start: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatDirOpen` | vol: FatVolume; cluster: int64 | Ausgabe (write/send) |
| `std/fs/fat.lyx` | `FatDirClose` | vol: FatVolume; ref d: FatDir | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatDirNext` | vol: FatVolume; ref d: FatDir; ref e: FatEntry; nameBuf: int64; nameMax: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatFindInDir` | vol: FatVolume; dirCluster: int64; name: pchar; ref e: FatEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatFindPath` | vol: FatVolume; path: pchar; ref e: FatEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatReadFile` | vol: FatVolume; e: FatEntry; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/fat.lyx` | `FatDateYear` | datum: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatDateMonth` | datum: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatDateDay` | datum: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatTimeHour` | zeit: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatTimeMinute` | zeit: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/fat.lyx` | `FatTimeSecond` | zeit: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsValid` | vol: NtfsVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsMount` | fd: int64; byteOffset: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsUnmount` | ref vol: NtfsVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsReadRecord` | vol: NtfsVolume; nr: int64; puffer: int64 | Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsRecordInUse` | satz: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsRecordIsDir` | satz: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsFindAttr` | vol: NtfsVolume; satz: int64; typ: int64; runPuffer: int64; ref a: NtfsAttr | kein Ein-/Ausgabe-Syscall |
| `std/fs/ntfs.lyx` | `NtfsReadAttr` | vol: NtfsVolume; a: NtfsAttr; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsReadFile` | vol: NtfsVolume; mftNr: int64; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsFileSize` | vol: NtfsVolume; mftNr: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsDirCount` | vol: NtfsVolume; dirNr: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsFindInDir` | vol: NtfsVolume; dirNr: int64; name: pchar; ref e: NtfsEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsFindPath` | vol: NtfsVolume; path: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/ntfs.lyx` | `NtfsVolumeLabel` | vol: NtfsVolume; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/part.lyx` | `PartCrc32` | daten: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartIstErweitert` | typ: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartScan` | fd: int64; sectorSize: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/part.lyx` | `PartFree` | ref t: PartTable | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartValid` | t: PartTable | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartCount` | t: PartTable | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartSchema` | t: PartTable | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartGet` | t: PartTable; idx: int64; ref e: PartEntry | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartByteOffset` | t: PartTable; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartByteSize` | t: PartTable; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/part.lyx` | `PartName` | t: PartTable; idx: int64; buf: int64; max: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/part.lyx` | `PartTypeGuid` | t: PartTable; idx: int64; buf: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashMount` | fd: int64; versatz: int64; ref vol: SquashVolume | Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashValid` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashBlockSize` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashInodeCount` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashCompression` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashCompressionUnterstuetzt` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashCompressionName` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashRefBlock` | ref_: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashRefOffset` | ref_: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashRootRef` | vol: SquashVolume | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashInode` | vol: SquashVolume; ref_: int64; ref e: SquashEntry | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashEntryFreigeben` | ref e: SquashEntry | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashDirOpen` | vol: SquashVolume; e: SquashEntry; ref d: SquashDir | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashDirClose` | ref d: SquashDir | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashDirNext` | ref d: SquashDir; ref de: SquashDirEntry; name: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashReadFile` | vol: SquashVolume; e: SquashEntry; ziel: int64; zielMax: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashReadLink` | e: SquashEntry; ziel: int64; zielMax: int64 | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashSymlinkLen` | e: SquashEntry | kein Ein-/Ausgabe-Syscall |
| `std/fs/squashfs.lyx` | `SquashFindInDir` | vol: SquashVolume; e: SquashEntry; name: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/fs/squashfs.lyx` | `SquashFindPath` | vol: SquashVolume; pfad: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/arp.lyx` | `ArpBuildRequest` | buf: int64; srcMac: int64; srcIP: int64; dstIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/arp.lyx` | `ArpBuildReply` | buf: int64; srcMac: int64; srcIP: int64; dstMac: int64; dstIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/arp.lyx` | `ArpParse` | buf: int64; len: int64; result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/arp.lyx` | `ArpResolve` | ip: int64; result: int64 | Netz, Ausgabe (write/send) |
| `std/net/arp/frame.lyx` | `ArpBuildRequest` | buf: int64; srcMac: int64; srcIP: int64; dstIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/arp/frame.lyx` | `ArpBuildReply` | buf: int64; srcMac: int64; srcIP: int64; dstMac: int64; dstIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/arp/frame.lyx` | `ArpParse` | buf: int64; len: int64; result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1WriteLength` | buf: int64; pos: int64; length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1ReadLength` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1LengthSize` | length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeInteger` | buf: int64; pos: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeOctetString` | buf: int64; pos: int64; str: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeNull` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeOID` | buf: int64; pos: int64; oid: int64; oidLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeSequenceHeader` | buf: int64; pos: int64; innerLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodePDUHeader` | buf: int64; pos: int64; pduType: int64; innerLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeIPAddress` | buf: int64; pos: int64; a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeCounter32` | buf: int64; pos: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeGauge32` | buf: int64; pos: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1EncodeTimeTicks` | buf: int64; pos: int64; ticks: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1DecodeInteger` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1ContentStart` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/asn1.lyx` | `ASN1SkipValue` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPBuildHeader` | msgType: int64; length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPBuildOpen` | version: int64; asNum: int64; holdTime: int64; bgpId: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPBuildKeepalive` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPBuildNotification` | errCode: int64; errSubcode: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPBuildUpdate` | prefix: int64; prefixLen: int64; nextHop: int64; origin: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPGetMessageType` | msg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPGetMessageLength` | msg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPParseOpen` | msg: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPParseOpenFull` | msg: int64; len: int64; remoteAS: int64; holdTime: int64; bgpId: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPConnect` | peerIp: int64; localAS: int64; remoteAS: int64 | Netz, Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPSendOpen` | ref peer: BGPPeer | Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPSendKeepalive` | peer: BGPPeer | Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPSendNotification` | peer: BGPPeer; errCode: int64; errSubcode: int64 | Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPAdvertiseRoute` | peer: BGPPeer; prefix: int64; prefixLen: int64; nextHop: int64 | Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPWithdrawRoute` | peer: BGPPeer; prefix: int64; prefixLen: int64 | Ausgabe (write/send) |
| `std/net/bgp.lyx` | `BGPRecvMessage` | peer: BGPPeer | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/bgp.lyx` | `BGPPerformOpenExchange` | ref peer: BGPPeer | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/bgp.lyx` | `BGPWaitEstablished` | ref peer: BGPPeer | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/bgp.lyx` | `BGPIPv4` | a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPFormatIPv4` | ip: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/bgp.lyx` | `BGPDisconnect` | ref peer: BGPPeer | Ausgabe (write/send) |
| `std/net/dhcp.lyx` | `DhcpBuildDiscover` | buf: int64; mac: int64; xid: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dhcp.lyx` | `DhcpBuildRequest` | buf: int64; mac: int64; xid: int64; offeredIP: int64; serverIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dhcp.lyx` | `DhcpParseReply` | buf: int64; len: int64; result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dhcp.lyx` | `DhcpDiscover` | mac: int64; xid: int64; result: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dhcp.lyx` | `DhcpRequest` | mac: int64; xid: int64; result: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dhcp.lyx` | `DhcpLease` | mac: int64; result: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dhcp/frame.lyx` | `DhcpBuildDiscover` | buf: int64; mac: int64; xid: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dhcp/frame.lyx` | `DhcpBuildRequest` | buf: int64; mac: int64; xid: int64; offeredIP: int64; serverIP: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dhcp/frame.lyx` | `DhcpParseReply` | buf: int64; len: int64; result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResolve` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveEx` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; queryType: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveAAAA` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveAAAAGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveAAAACoudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCNAME` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCNAMEGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCNAMECloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveMX` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveMXGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveMXCloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveNS` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveNSGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveNSCloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveTXT` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveTXTGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveTXTCloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSOA` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSOAGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSOACloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolvePTR` | ip: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolvePTRGoogle` | ip: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSRV` | service: int64; serviceLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSRVGoogle` | service: int64; serviceLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSRVCloudflare` | service: int64; serviceLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCAA` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCAAGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDS` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDSGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDNSKEY` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDNSKEYGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveGoogle` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveCloudflare` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `GetHostByName` | hostname: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `ResolveHost` | hostname: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `GetHostByNameV6` | hostname: int64; outHi: int64; outLo: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSPrintIP` | ip: int64 | Ausgabe (write/send) |
| `std/net/dns.lyx` | `DNSPrintIPV6` | data: int64 | Ausgabe (write/send) |
| `std/net/dns.lyx` | `DNSResultGetIPv4` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResultGetIPv6Hi` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResultGetIPv6Lo` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResultGetTTL` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResultGetType` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResultIsSuccess` | resultPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSCacheClear` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dns.lyx` | `DNSResolveWithCache` | hostname: int64; hostnameLen: int64; dnsServerIP: int64; queryType: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSystem` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveSystemEx` | hostname: int64; hostnameLen: int64; queryType: int64; resultPtr: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolvePtr6` | ip6: int64; dnsServerIP: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolvePtr6Google` | ip6: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolvePtr6Cloudflare` | ip6: int64; resultPtr: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDoH` | hostname: int64; hostnameLen: int64; resultPtr: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `DNSResolveDoHEx` | hostname: int64; hostnameLen: int64; queryType: int64; resultPtr: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dns.lyx` | `TCPConnectHostIPv6` | hostname: int64; port: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/dtls13.lyx` | `DtlsFehlerText` | rc: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTypAlert` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTypHandschlag` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTypDaten` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTypAck` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSchreiben` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsLesen` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsAesGcm` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsChaCha` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSpeicherBedarf` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsNeu` | cfg: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsFrei` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSchluesselSetzen` | z: int64; richtung: int64; epoche: int64; secret: int64; hashLen: int64; keyLen: int64; aead: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsLeseSchluesselNeben` | z: int64; epoche: int64; secret: int64; hashLen: int64; keyLen: int64; aead: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsFensterHoch` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFensterMaske` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsLeseSaetze` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsLeseSatzEpoche` | z: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFensterHochEpoche` | z: int64; epoche: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsAckAnzahl` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsAckBauen` | z: int64; out: int64; outCap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsRecordSchreiben` | z: int64; typ: int64; daten: int64; len: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsRecordLesen` | z: int64; paket: int64; len: int64; typOut: int64; rumpf: int64; rumpfCap: int64; verbrauchtOut: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsCidEigenSetzen` | z: int64; cid: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCidPeerSetzen` | z: int64; cid: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCidEigenLaenge` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCidPeerLaenge` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCidMax` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerWiederholt` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerAusserFenster` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerFragmente` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerNachrichten` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerDoppelt` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsSenden` | z: int64; typ: int64; rumpf: int64; len: int64; mtu: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsHsSendenMitSeq` | z: int64; typ: int64; rumpf: int64; len: int64; seq: int64; mtu: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsHsSeqSchreiben` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsFragmentEinspeisen` | z: int64; daten: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsFertig` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsTyp` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsLen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsSeq` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsRumpf` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsPlaetzeAktiv` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsPlaetze` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerPlatzVoll` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHsVerbrauchen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCookieLaenge` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCookieSchluessel` | z: int64; key: int64; frist: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsCookieBauen` | z: int64; jetzt: int64; adresse: int64; adrLen: int64; transkript: int64; tLen: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsCookiePruefen` | z: int64; jetzt: int64; adresse: int64; adrLen: int64; transkript: int64; tLen: int64; cookie: int64; ckLen: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsFristen` | z: int64; anfangMs: int64; deckelMs: int64; grenze: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugMerken` | z: int64; daten: int64; len: int64; jetztMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFristFaellig` | z: int64; jetztMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugWiederholen` | z: int64; jetztMs: int64; out: int64; outCap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsAckLesen` | z: int64; rumpf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugEintragEpoche` | z: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugEintragSeqVon` | z: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugEintragSeqBis` | z: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugEintragBestaetigt` | z: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugAlleBestaetigt` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugOffen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugBestaetigt` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZaehlerWiederholungen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugVersuche` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugFrist` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHandschlagBedarf` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHandschlagNeu` | cfg: int64; rolle: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsZustand` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFertig` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteAes128Gcm` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteAes256Gcm` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteChaCha` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuitenAnzahl` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteNachRang` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteHashLen` | suite: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteKeyLen` | suite: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuiteAead` | suite: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSuite` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsNurSuite` | z: int64; suite: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsGruppe` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSigAlg` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsPeerZertifikatDa` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsZertifikatVerlangt` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsNurGruppe` | z: int64; grp: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketDa` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketLaenge` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketSuite` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsWiederaufgenommen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketFruehMax` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketFruehMaxEinsetzen` | z: int64; max: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketRoh` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketPsk` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTicketEinsetzen` | z: int64; tkt: int64; tktLen: int64; suite: int64; hashLen: int64; ageAdd: int64; psk: int64; pskLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFlugNachrichten` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsRecordLaenge` | p: int64; rest: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSchritt` | z: int64; out: int64; outCap: int64; mtu: int64; jetztMs: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsLese` | z: int64; buf: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsLeseVerworfen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSchreibe` | z: int64; daten: int64; len: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsPaketLesen` | z: int64; paket: int64; len: int64; out: int64; outCap: int64; mtu: int64; jetztMs: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsEigenerSkalar` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsPeerAnteil` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsGemeinsamesGeheimnis` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsTranskriptHash` | z: int64; out: int64; cap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsTranskriptSchnappschuss` | z: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsHandschlaggeheimnis` | z: int64; eigen: bool; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsSchreibeFrueh` | z: int64; daten: int64; len: int64; out: int64; outCap: int64 | Ausgabe (write/send) |
| `std/net/dtls13.lyx` | `DtlsFruehZustand` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFruehAngenommen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsLetzteLeseFrueh` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFruehGelesen` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFruehGesendet` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsFruehAngeboten` | z: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/dtls13.lyx` | `DtlsAnwendungsgeheimnis` | z: int64; eigen: bool; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollCreate` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollAdd` | epFd: int64; fd: int64; events: int64; data: int64 | Ausgabe (write/send) |
| `std/net/epoll.lyx` | `EpollMod` | epFd: int64; fd: int64; events: int64; data: int64 | Ausgabe (write/send) |
| `std/net/epoll.lyx` | `EpollDel` | epFd: int64; fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollWait` | epFd: int64; evBuf: int64; maxEvents: int64; timeoutMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollEventFlags` | evBuf: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollEventData` | evBuf: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EpollEventFd` | evBuf: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EventFdCreate` | initVal: int64; flags: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/epoll.lyx` | `EventFdSignal` | fd: int64 | Ausgabe (write/send) |
| `std/net/epoll.lyx` | `EventFdRead` | fd: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/eth.lyx` | `EthBuildFrame` | buf: int64; dst_mac: int64; src_mac: int64; ethertype: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/eth.lyx` | `EthBroadcastMac` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/eth.lyx` | `EthZeroMac` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/eth.lyx` | `EthCopyMac` | dst: int64; src: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/eth.lyx` | `EthReadType` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPSetTimeout` | ms: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPTimeout` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPRequestBuild` | req: HTTPRequest | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPParseResponse` | response: HTTPResponse; buf: int64; totalRead: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPBodyRest` | buf: int64; totalRead: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPSend` | request: HTTPRequest | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPResponseFree` | response: HTTPResponse | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPGet` | host: pchar; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPPost` | host: pchar; path: pchar; body: int64; bodySize: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPPut` | host: pchar; path: pchar; body: int64; bodySize: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPDelete` | host: pchar; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPPatch` | host: pchar; path: pchar; body: int64; bodySize: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPHead` | host: pchar; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPSetHeader` | hdrs: int64; name: pchar; value: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPHeaderPairsToStr` | pairs: int64; count: int64 | Ausgabe (write/send) |
| `std/net/http.lyx` | `HTTPMethodFromStr` | m: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPHeadersFree` | hdrs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPSetBearerToken` | hdrs: int64; token: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPSetBasicAuth` | hdrs: int64; user: pchar; pass: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPGetHeader` | resp: HTTPResponse; name: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/http.lyx` | `HTTPSendWithRedirects` | request: HTTPRequest | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPGetWithRedirects` | host: pchar; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPDeleteH` | host: pchar; path: pchar; headers: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPGetH` | host: pchar; path: pchar; headers: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/http.lyx` | `HTTPPostH` | host: pchar; path: pchar; body: int64; bodySize: int64; headers: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/https.lyx` | `HTTPSGet` | host: pchar; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/https.lyx` | `HTTPSSend` | req: HTTPRequest | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/https.lyx` | `HTTPSPost` | host: int64; path: int64; body: int64; bodySize: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPReadLine` | conn: IMAPConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPSendCmd` | conn: IMAPConn; cmd: int64; len: int64 | Ausgabe (write/send) |
| `std/net/imap.lyx` | `IMAPStrLen` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/imap.lyx` | `IMAPBuildTaggedCmd` | conn: IMAPConn; cmd: pchar | Ausgabe (write/send) |
| `std/net/imap.lyx` | `IMAPIsTagged` | line: int64; tag: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/imap.lyx` | `IMAPParseResponse` | line: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/imap.lyx` | `IMAPReadResponse` | conn: IMAPConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPExtractNumber` | line: int64; keyword: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/imap.lyx` | `IMAPConnect` | host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPConnectTLS` | host: int64; port: int64; ctx: TLSContext; hostname: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPConnectSTARTTLS` | host: int64; port: int64; ctx: TLSContext; hostname: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPLogin` | ref conn: IMAPConn; user: int64; pass: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPSelect` | ref conn: IMAPConn; mailbox: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPFetchRaw` | ref conn: IMAPConn; msgNum: int64; items: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPLogout` | ref conn: IMAPConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPList` | ref conn: IMAPConn; reference: int64; pattern: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/imap.lyx` | `IMAPClose` | conn: IMAPConn | Ausgabe (write/send) |
| `std/net/internal/syscalls_android.lyx` | `sca_socket` | domain: int64; socktype: int64; protocol: int64 | Netz |
| `std/net/internal/syscalls_android.lyx` | `sca_bind` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_android.lyx` | `sca_listen` | sockfd: int64; backlog: int64 | Netz |
| `std/net/internal/syscalls_android.lyx` | `sca_accept` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_android.lyx` | `sca_connect` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_android.lyx` | `sca_recvfrom` | sockfd: int64; buf: int64; len: int64; flags: int64; src_addr: int64; addrlen: int64 | Netz, Eingabe (read/recv) |
| `std/net/internal/syscalls_android.lyx` | `sca_sendto` | sockfd: int64; buf: int64; len: int64; flags: int64; dest_addr: int64; addrlen: int64 | Netz, Ausgabe (write/send) |
| `std/net/internal/syscalls_android.lyx` | `sca_close` | sockfd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_setsockopt` | sockfd: int64; level: int64; optname: int64; optval: int64; optlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_getsockopt` | sockfd: int64; level: int64; optname: int64; optval: int64; optlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_set_nonblock` | sockfd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_shutdown` | sockfd: int64; how: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_fork_unsupported` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_vfork_unsupported` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_ptrace_unsupported` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_personality_unsupported` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_android.lyx` | `sca_reboot_unsupported` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_linux.lyx` | `sc_socket` | domain: int64; socktype: int64; protocol: int64 | Netz |
| `std/net/internal/syscalls_linux.lyx` | `sc_bind` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_linux.lyx` | `sc_listen` | sockfd: int64; backlog: int64 | Netz |
| `std/net/internal/syscalls_linux.lyx` | `sc_accept` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_linux.lyx` | `sc_connect` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/internal/syscalls_linux.lyx` | `sc_recvfrom` | sockfd: int64; buf: int64; len: int64; flags: int64; src_addr: int64; addrlen: int64 | Netz, Eingabe (read/recv) |
| `std/net/internal/syscalls_linux.lyx` | `sc_sendto` | sockfd: int64; buf: int64; len: int64; flags: int64; dest_addr: int64; addrlen: int64 | Netz, Ausgabe (write/send) |
| `std/net/internal/syscalls_linux.lyx` | `sc_close` | sockfd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_linux.lyx` | `sc_setsockopt` | sockfd: int64; level: int64; optname: int64; optval: int64; optlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_linux.lyx` | `sc_getsockopt` | sockfd: int64; level: int64; optname: int64; optval: int64; optlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_linux.lyx` | `sc_set_nonblock` | sockfd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/internal/syscalls_linux.lyx` | `sc_shutdown` | sockfd: int64; how: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ipv4.lyx` | `IpAddr` | a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ipv4.lyx` | `IpBroadcast` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ipv4.lyx` | `IpChecksum` | hdr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ipv4.lyx` | `IpBuildHeader` | buf: int64; src: int64; dst: int64; proto: int64; payload_len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPNextMsgId` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPStrLen` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPConnect` | host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPSetRecvTimeout` | conn: LDAPConn; sek: int64 | Ausgabe (write/send) |
| `std/net/ldap.lyx` | `LDAPSetTLS` | ref conn: LDAPConn; hostname: pchar | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPSetTLSMitStore` | ref conn: LDAPConn; trust: int64; n: int64; hostname: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPMsgLen` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildModifyRequest` | dn: int64; attrType: int64; attrValue: int64; op: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPIsReady` | conn: LDAPConn | Ausgabe (write/send) |
| `std/net/ldap.lyx` | `LDAPIsTLS` | conn: LDAPConn | Ausgabe (write/send) |
| `std/net/ldap.lyx` | `LDAPGetSASLMechanismName` | mech: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildBindRequest` | dn: pchar; password: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildUnbindRequest` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPFilterLen` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildFilter` | filter: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildSearchRequest` | baseDN: pchar; filter: pchar; scope: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPSendRecv` | conn: LDAPConn; msg: int64; msgLen: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPFreeResponse` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPParseBindResponse` | buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPParseSearchResultDone` | buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBind` | conn: LDAPConn; dn: pchar; password: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPSearch` | conn: LDAPConn; baseDN: int64; filter: int64; scope: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ldap.lyx` | `LDAPUnbind` | ref conn: LDAPConn | Ausgabe (write/send) |
| `std/net/ldap.lyx` | `LDAPClose` | conn: LDAPConn | Ausgabe (write/send) |
| `std/net/ldap.lyx` | `LDAPBuildFilterEqual` | attr: pchar; value: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPBuildFilterPresent` | attr: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPStrEscapeFilter` | input: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPStrEscapeDN` | input: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPParseSearchEntry` | buf: int64; bufSize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPGetEntryAttr` | entry: LDAPSearchResult; attr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPErrorToStr` | code: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPCountRDNs` | dn: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPGetRDNAt` | dn: pchar; index: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ldap.lyx` | `LDAPGetResultCode` | buf: int64; bufSize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoConnect` | host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mongo.lyx` | `MongoDisconnect` | ref conn: MongoConn | Ausgabe (write/send) |
| `std/net/mongo.lyx` | `MongoIsConnected` | conn: MongoConn | Ausgabe (write/send) |
| `std/net/mongo.lyx` | `MongoDocNew` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoDocAddString` | ref doc: MongoDoc; key: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoDocAddInt32` | ref doc: MongoDoc; key: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoDocAddBinary` | ref doc: MongoDoc; key: int64; data: int64; datalen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoDocFinalize` | ref doc: MongoDoc | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoSend` | conn: MongoConn; data: int64; len: int64 | Ausgabe (write/send) |
| `std/net/mongo.lyx` | `MongoRead` | conn: MongoConn; data: int64; len: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mongo.lyx` | `MongoCollectionName` | db: int64; coll: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mongo.lyx` | `MongoConnectTLS` | host: int64; port: int64; hostname: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mongo.lyx` | `MongoAuth` | conn: MongoConn; username: int64; password: int64; authdb: int64; authMechanism: int64 | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mqtt.lyx` | `MQTTStrLen` | s: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTWriteRemainingLen` | buf: int64; pos: int64; length: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTReadRemainingLen` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTWriteString` | buf: int64; pos: int64; str: pchar; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTReadString` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTNextPacketId` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTBuildConnect` | clientId: pchar; keepAlive: int64; username: pchar; password: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTPublish` | topic: pchar; payload: int64; payloadLen: int64; qos: int64; retain: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTBuildSubscribe` | topic: pchar; qos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTBuildUnsubscribe` | topic: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTBuildPingReq` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTBuildDisconnect` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTSend` | conn: TCPConn; pkt: int64; pktLen: int64 | Ausgabe (write/send) |
| `std/net/mqtt.lyx` | `MQTTRecv` | conn: TCPConn | Eingabe (read/recv) |
| `std/net/mqtt.lyx` | `MQTTParseConnack` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTParsePublish` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/mqtt.lyx` | `MQTTConnect` | host: int64; port: int64; clientId: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mqtt.lyx` | `MQTTSubscribe` | mqtt: MQTTConn; topic: pchar; qos: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mqtt.lyx` | `MQTTPublishMsg` | mqtt: MQTTConn; topic: pchar; payload: int64; payloadLen: int64; qos: int64 | Ausgabe (write/send) |
| `std/net/mqtt.lyx` | `MQTTReceive` | mqtt: MQTTConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/mqtt.lyx` | `MQTTSendPing` | mqtt: MQTTConn | Ausgabe (write/send) |
| `std/net/mqtt.lyx` | `MQTTDisconnect` | ref mqtt: MQTTConn | Ausgabe (write/send) |
| `std/net/mqtt.lyx` | `MQTTPacketFree` | pkt: MQTTPacket | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPJetzt` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPReadTS64` | buf: int64; offset: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPWriteTS64` | buf: int64; offset: int64; ts: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPBuildRequest` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPReadU32BE` | buf: int64; offset: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPReadTimestamp` | buf: int64; offset: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPParseResponse` | buf: int64; T1: int64; T4: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ntp.lyx` | `NTPGetTime` | host: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ntp.lyx` | `NTPGetTimeFromIP` | ip: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ntp.lyx` | `NTPFormatTime` | unixTime: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICWriteVarint` | buf: int64; pos: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICReadVarint` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICVarintSize` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICBuildInitialPacket` | destConnId: int64; destLen: int64; srcConnId: int64; srcLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICBuildStreamFrame` | streamId: int64; data: int64; dataLen: int64; fin: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICBuildPaddingFrame` | len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICBuildAckFrame` | largestAcked: int64; ackDelay: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICBuildConnectionClose` | errorCode: int64; reason: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICDeriveKeys` | secret32: int64; outKey16: int64; outIV12: int64; outHP16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICDeriveInitialVersion` | version: int64; dcid: int64; dcidLen: int64; client: int64; outSecret32: int64; outKey16: int64; outIV12: int64; outHP16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICDeriveInitial` | dcid: int64; dcidLen: int64; client: int64; outSecret32: int64; outKey16: int64; outIV12: int64; outHP16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICNextSecret` | secret32: int64; out32: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICHeaderMask` | hp16: int64; sample16: int64; outMask5: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICHeaderProtect` | pkt: int64; pktLen: int64; pnOffset: int64; pnLen: int64; hp16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICHeaderUnprotect` | pkt: int64; pktLen: int64; pnOffset: int64; hp16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICDecodePN` | largest: int64; truncated: int64; pnLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICPacketSeal` | key16: int64; iv12: int64; hp16: int64; hdr: int64; hdrLen: int64; pnLen: int64; pn: int64; payload: int64; payloadLen: int64; out: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICPacketOpen` | key16: int64; iv12: int64; hp16: int64; pkt: int64; pktLen: int64; pnOffset: int64; largest: int64; pnOut: int64; out: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICReplayNew` | - | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICReplayFree` | w: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICReplayCheck` | w: int64; pn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICRetryTag` | version: int64; odcid: int64; olen: int64; paket: int64; len: int64; out16: int64 | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICConnect` | host: int64; port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICConnectTls` | ip: int64; port: int64; cfg: int64; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICConnectVersion` | ip: int64; port: int64; cfg: int64; erste: int64; wunsch: int64; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICVersion` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICListenerRetry` | l: QUICListener; an: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICListenerVersion` | l: QUICListener; version: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICListen` | ip: int64; port: int64; cfg: int64 | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICListenerAccept` | l: QUICListener; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICListenerClose` | ref l: QUICListener | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICAccept` | ip: int64; port: int64; cfg: int64; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICSitzungExport` | conn: QUICConn; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICConnectFrueh` | ip: int64; port: int64; cfg: int64; sitzung: int64; sitzungLen: int64; data: int64; len: int64; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICStreamFrueh` | stream: QUICStream | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICFruehZustand` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICOpenStream` | ref conn: QUICConn | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICOpenUniStream` | ref conn: QUICConn | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICAcceptStream` | conn: QUICConn; ms: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICFruehStream` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICStreamWrite` | ref stream: QUICStream; data: int64; len: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICStreamRead` | stream: QUICStream; buf: int64; bufsize: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICCloseStream` | stream: QUICStream | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICMigrate` | conn: QUICConn; zeitMs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICEcn` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICEcnCe` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICStauFenster` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICImFlug` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICPump` | conn: QUICConn; ms: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/quic.lyx` | `QUICKeyUpdate` | conn: QUICConn | Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICKeyPhase` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICSuite` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICTlsAlert` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICPeerFehler` | conn: QUICConn | kein Ein-/Ausgabe-Syscall |
| `std/net/quic.lyx` | `QUICDisconnect` | ref conn: QUICConn | Netz, Ausgabe (write/send) |
| `std/net/quic.lyx` | `QUICFehlerText` | rc: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestClientInit` | client: int64; baseUrl: pchar; token: pchar | Ausgabe (write/send) |
| `std/net/rest.lyx` | `RestClientSetBearerToken` | client: int64; token: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestClientSetApiKey` | client: int64; headerName: pchar; value: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestClientFree` | client: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestBuildPath` | client: int64; path: int64; out: int64; outMax: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestGet` | client: int64; path: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestPost` | client: int64; path: int64; body: int64; bodyLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestPut` | client: int64; path: int64; body: int64; bodyLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestDelete` | client: int64; path: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestPatch` | client: int64; path: int64; body: int64; bodyLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestJsonPost` | client: int64; path: int64; json: int64; jsonLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestJsonPut` | client: int64; path: int64; json: int64; jsonLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/rest.lyx` | `RestQueryAppend` | buf: int64; bufMax: int64; key: pchar; value: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestIsSuccess` | statusCode: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestIsClientError` | statusCode: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/rest.lyx` | `RestIsServerError` | statusCode: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPNextCseq` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPGenerateRandom` | len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPStrLen` | s: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPWriteStr` | buf: int64; pos: int64; str: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPWriteLit` | buf: int64; pos: int64; str: pchar; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPBuildRequestLine` | buf: int64; pos: int64; method: int64; uri: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPBuildRegister` | user: pchar; domain: pchar; contact: pchar; callId: pchar; cseq: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPBuildRegisterAuth` | user: pchar; domain: pchar; contact: pchar; callId: pchar; cseq: int64; authz: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPBuildMessage` | fromUser: pchar; toUser: pchar; toDomain: pchar; body: pchar; callId: pchar; cseq: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPBuildOptions` | user: pchar; domain: pchar; callId: pchar; cseq: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPParseStatusCode` | msg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPParseHeader` | msg: int64; header: int64; headerLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPConnect` | host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/sip.lyx` | `SIPSend` | conn: SIPConn; msg: int64 | Netz, Ausgabe (write/send) |
| `std/net/sip.lyx` | `SIPReceive` | conn: SIPConn | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/sip.lyx` | `SIPMd5Hex` | data: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/sip.lyx` | `SIPDigestResponseEx` | alg: int64; user: pchar; realm: pchar; pass: pchar; method: pchar; uri: pchar; nonce: pchar; nc: pchar; cnonce: pchar; qop: pchar; body: int64; bodyLen: int64 | Ausgabe (write/send) |
| `std/net/sip.lyx` | `SIPDigestResponse` | user: pchar; realm: pchar; pass: pchar; method: pchar; uri: pchar; nonce: pchar; nc: pchar; cnonce: pchar; qop: pchar | Ausgabe (write/send) |
| `std/net/sip.lyx` | `SIPRegister` | ref conn: SIPConn; user: pchar; pass: pchar; domain: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/sip.lyx` | `SIPSendMessage` | ref conn: SIPConn; fromUser: pchar; toUser: pchar; toDomain: pchar; body: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/sip.lyx` | `SIPOptions` | ref conn: SIPConn; user: pchar; domain: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/sip.lyx` | `SIPDisconnect` | ref conn: SIPConn | Ausgabe (write/send) |
| `std/net/smtp.lyx` | `SMTPReadResponse` | conn: SMTPConn; buf: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPSendCmd` | conn: SMTPConn; cmd: int64; len: int64 | Ausgabe (write/send) |
| `std/net/smtp.lyx` | `SMTPStrLen` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/smtp.lyx` | `SMTPBuildEhlo` | hostname: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/smtp.lyx` | `SMTPBuildMailFrom` | sender: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/smtp.lyx` | `SMTPBuildRcptTo` | recipient: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/smtp.lyx` | `SMTPBuildMessage` | email: SMTPEmail | kein Ein-/Ausgabe-Syscall |
| `std/net/smtp.lyx` | `SMTPConnect` | host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPConnectTLS` | host: int64; port: int64; ctx: TLSContext; hostname: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPConnectSTARTTLS` | host: int64; port: int64; ctx: TLSContext; hostname: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPEhlo` | conn: SMTPConn; hostname: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPAuth` | ref conn: SMTPConn; user: int64; pass: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPMailFrom` | conn: SMTPConn; sender: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPRcptTo` | conn: SMTPConn; recipient: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPDataStart` | conn: SMTPConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPSendMessage` | conn: SMTPConn; email: SMTPEmail | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPSend` | conn: SMTPConn; email: SMTPEmail | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPQuit` | conn: SMTPConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/smtp.lyx` | `SMTPClose` | conn: SMTPConn | Ausgabe (write/send) |
| `std/net/snmp.lyx` | `SNMPNextRequestId` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPBuildGetRequest` | version: int64; community: pchar; oid: pchar; oidLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPBuildGetNextRequest` | version: int64; community: int64; oid: int64; oidLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPGet` | host: int64; community: int64; oid: int64; oidLen: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/snmp.lyx` | `SNMPParseResponse` | respBuf: int64; nread: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPResponseFree` | resp: SNMPResponse | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPCreateOID` | len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPSetOIDSubId` | oid: int64; index: int64; value: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPResponseAsString` | resp: SNMPResponse | kein Ein-/Ausgabe-Syscall |
| `std/net/snmp.lyx` | `SNMPResponseAsInteger` | resp: SNMPResponse | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `BufferAlloc` | size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `BufferFree` | buf: int64; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPListenerNew` | - | Netz |
| `std/net/socket.lyx` | `TCPListenerSetReuseAddr` | listener: TCPListener | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPListenerSetReusePort` | listener: TCPListener | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPListenerSetBacklog` | listener: TCPListener; backlog: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerBind` | listener: TCPListener; addr: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerBindTo` | listener: TCPListener; ip: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerListen` | listener: TCPListener; backlog: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerAccept` | listener: TCPListener | Netz |
| `std/net/socket.lyx` | `TCPListenerClose` | listener: TCPListener | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnRead` | conn: TCPConn; buf: pchar; n: int64 | Eingabe (read/recv) |
| `std/net/socket.lyx` | `TCPConnWrite` | conn: TCPConn; buf: pchar; n: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `TCPConnClose` | conn: TCPConn | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetNodelay` | conn: TCPConn; enable: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetKeepAlive` | conn: TCPConn; enable: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnGetError` | conn: TCPConn | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetRecvBuf` | conn: TCPConn; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetSendBuf` | conn: TCPConn; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetReuseAddr` | conn: TCPConn; enable: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetRecvTimeout` | conn: TCPConn; sek: int64; mikrosek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnSetSendTimeout` | conn: TCPConn; sek: int64; mikrosek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPListenerSetAcceptTimeout` | listener: TCPListener; sek: int64; mikrosek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnect` | ip: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `TCPConnectMitZeitlimit` | ip: int64; port: int64; ms: int64 | Netz |
| `std/net/socket.lyx` | `TCPConnectAddr` | ipAddr: IPAddr | Netz |
| `std/net/socket.lyx` | `UDPSocketNew` | - | Netz |
| `std/net/socket.lyx` | `UDPSocketBind` | sock: UDPSocket; addr: int64 | Netz |
| `std/net/socket.lyx` | `UDPSocketBindTo` | sock: UDPSocket; ip: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `UDPSocketSendTo` | sock: UDPSocket; buf: int64; n: int64; dest: pchar | Netz, Ausgabe (write/send) |
| `std/net/socket.lyx` | `UDPSocketSendToAddr` | sock: UDPSocket; buf: int64; n: int64; ip: int64; port: int64 | Netz, Ausgabe (write/send) |
| `std/net/socket.lyx` | `UDPSocketRecvFrom` | sock: UDPSocket; buf: int64; n: int64; src: int64; addrlen: int64 | Netz, Eingabe (read/recv) |
| `std/net/socket.lyx` | `UDPSocketRecv` | sock: UDPSocket; buf: int64; n: int64; senderIP: int64; senderPort: int64 | Netz, Eingabe (read/recv) |
| `std/net/socket.lyx` | `UDPSocketClose` | sock: UDPSocket | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetReuseAddr` | sock: UDPSocket | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetBroadcast` | sock: UDPSocket; an: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetRecvBuf` | sock: UDPSocket; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetSendBuf` | sock: UDPSocket; size: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetRecvTimeout` | sock: UDPSocket; sek: int64; mikrosek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketSetSendTimeout` | sock: UDPSocket; sek: int64; mikrosek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UDPSocketGetError` | sock: UDPSocket | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `RawSocketNew` | protocol: int64 | Netz |
| `std/net/socket.lyx` | `RawSocketSendTo` | sock: RawSocket; buf: int64; n: int64; destAddr: int64 | Netz, Ausgabe (write/send) |
| `std/net/socket.lyx` | `RawSocketRecvFrom` | sock: RawSocket; buf: int64; n: int64; srcAddr: int64; addrlen: int64 | Netz, Eingabe (read/recv) |
| `std/net/socket.lyx` | `RawSocketClose` | sock: RawSocket | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `ICMPMakeEchoRequest` | id: int64; seq: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `ICMPChecksum` | data: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `ICMPRangeHat` | range: pchar; gid: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `ICMPPingErlaubt` | - | Datei, Eingabe (read/recv) |
| `std/net/socket.lyx` | `ICMPPing` | destIP: int64; id: int64; seq: int64; timeoutSecs: int64 | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/socket.lyx` | `EthernetHeaderCreate` | dstMac: MacAddr; srcMac: MacAddr; ethertype: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `ARPMakeRequest` | senderMac: MacAddr; senderIP: int64; targetIP: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `ARPMakeReply` | senderMac: MacAddr; senderIP: int64; targetMac: MacAddr; targetIP: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `ARPSerializePacket` | eth: EthernetHeader; arp: ARPPacket; buf: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `MacBroadcast` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `IPPack` | a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `IPUnpack` | ip: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketSetNonBlocking` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketSetBlocking` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketIsNonBlocking` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketPoll` | fds: int64; nfds: int64; timeout: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `PollFDReadable` | fds: int64; index: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `PollFDWritable` | fds: int64; index: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `PollFDError` | fds: int64; index: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `FDSetZero` | fdSet: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `FDSet` | fd: int64; fdSet: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `FDClr` | fd: int64; fdSet: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `FDIsSet` | fd: int64; fdSet: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnectNonBlocking` | ip: int64; port: int64; timeoutMs: int64 | Netz |
| `std/net/socket.lyx` | `SocketCanRead` | fd: int64; timeoutMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketCanWrite` | fd: int64; timeoutMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UnixSocketNew` | - | Netz |
| `std/net/socket.lyx` | `UnixSocketBind` | sock: UnixConn; path: int64 | Netz |
| `std/net/socket.lyx` | `UnixSocketListen` | sock: UnixConn; backlog: int64 | Netz |
| `std/net/socket.lyx` | `UnixSocketAccept` | sock: UnixConn | Netz |
| `std/net/socket.lyx` | `UnixSocketConnect` | path: int64 | Netz |
| `std/net/socket.lyx` | `UnixSocketRead` | conn: UnixConn; buf: int64; n: int64 | Eingabe (read/recv) |
| `std/net/socket.lyx` | `UnixSocketWrite` | conn: UnixConn; buf: int64; n: int64 | Ausgabe (write/send) |
| `std/net/socket.lyx` | `UnixSocketClose` | conn: UnixConn | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `UnixSocketGetPeerCred` | conn: UnixConn; pid: int64; uid: int64; gid: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `TCPConnectIPv6` | ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerBindIPv6` | listener: TCPListener; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerNewIPv6` | - | Netz |
| `std/net/socket.lyx` | `UDPSocketNewIPv6` | - | Netz |
| `std/net/socket.lyx` | `UDPSocketSendToIPv6` | sock: UDPSocket; buf: int64; n: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz, Ausgabe (write/send) |
| `std/net/socket.lyx` | `UDPSocketBindIPv6` | sock: UDPSocket; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `SocketNewV6` | - | Netz |
| `std/net/socket.lyx` | `BindV6` | fd: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `ConnectV6` | fd: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `SocketNew6` | - | Netz |
| `std/net/socket.lyx` | `BindAddr6` | fd: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `ConnectAddr6` | fd: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | Netz |
| `std/net/socket.lyx` | `TCPListenerAcceptIPv6` | listener: TCPListener; outHi: int64; outLo: int64; outPort: int64 | Netz |
| `std/net/socket.lyx` | `UDPSocketRecvFromIPv6` | sock: UDPSocket; buf: int64; n: int64; outHi: int64; outLo: int64; outPort: int64 | Netz, Eingabe (read/recv) |
| `std/net/socket.lyx` | `SocketGetPeerAddrIPv6` | fd: int64; outHi: int64; outLo: int64; outPort: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketGetOwnAddrIPv6` | fd: int64; outHi: int64; outLo: int64; outPort: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketGetOwnAddr` | fd: int64; addrBuf: int64; addrLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SocketGetPeerAddr` | fd: int64; addrBuf: int64; addrLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `AcceptNonBlocking` | fd: int64; addrBuf: int64; addrLen: int64 | Netz |
| `std/net/socket.lyx` | `AcceptBlocking` | fd: int64; addrBuf: int64; addrLen: int64 | Netz |
| `std/net/socket.lyx` | `MmsgAlloc` | vlen: int64; iovOut: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `MmsgFree` | vec: int64; iov: int64; vlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `MmsgSetBuf` | iov: int64; idx: int64; buf: int64; bufLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `MmsgGetLen` | vec: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket.lyx` | `SendMmsg` | fd: int64; vec: int64; vlen: int64; flags: int64 | Netz, Ausgabe (write/send) |
| `std/net/socket.lyx` | `RecvMmsg` | fd: int64; vec: int64; vlen: int64; flags: int64 | Netz, Eingabe (read/recv) |
| `std/net/socket_win.lyx` | `WinsockInit` | - | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinsockBereit` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinsockStartFehler` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinsockEnde` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinsockLetzterFehler` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinPortNetz` | port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinSockaddrIn` | puffer: int64; ip: int64; port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinIPPack` | a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinTCPSocket` | - | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPConnect` | ip: int64; port: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPConnectV4` | a: int64; b: int64; c: int64; d: int64; port: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPRead` | s: int64; buf: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinTCPWrite` | s: int64; buf: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinTCPWriteAll` | s: int64; buf: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinTCPClose` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/socket_win.lyx` | `WinTCPSetRecvTimeout` | s: int64; ms: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPSetSendTimeout` | s: int64; ms: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPSetNodelay` | s: int64; an: bool | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPSetReuseAddr` | s: int64; an: bool | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPFehler` | s: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPListen` | ip: int64; port: int64; backlog: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPAccept` | listener: int64 | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinResolve` | host: pchar | Ausgabe (write/send) |
| `std/net/socket_win.lyx` | `WinTCPConnectHost` | host: pchar; port: int64 | Ausgabe (write/send) |
| `std/net/ssh.lyx` | `SSHStrLen` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHGlobalInit` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHGlobalCleanup` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHSessionNew` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHConnect` | ref session: SSHSession; host: int64; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ssh.lyx` | `SSHAuth` | ref session: SSHSession; username: int64; password: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHOpenShell` | session: SSHSession | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHExec` | session: SSHSession; command: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHRead` | channel: SSHChannel; buf: int64; bufsize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHWrite` | channel: SSHChannel; buf: int64; bufsize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHEof` | channel: SSHChannel | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHSendEof` | channel: SSHChannel | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHClose` | ref channel: SSHChannel | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHDisconnect` | ref session: SSHSession | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHFree` | ref session: SSHSession | kein Ein-/Ausgabe-Syscall |
| `std/net/ssh.lyx` | `SSHExecOutput` | session: SSHSession; command: int64; maxOutput: int64 | Ausgabe (write/send) |
| `std/net/ssh.lyx` | `SSHConnectVerified` | ref session: SSHSession; host: int64; port: int64; policy: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/ssh.lyx` | `SSHAuthPublicKey` | ref session: SSHSession; username: int64; privateKeyPath: int64; passphrase: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `Socket` | domain: int64; socktype: int64; protocol: int64 | Netz |
| `std/net/syscalls.lyx` | `Bind` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/syscalls.lyx` | `Listen` | sockfd: int64; backlog: int64 | Netz |
| `std/net/syscalls.lyx` | `Accept` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/syscalls.lyx` | `NetConnect` | sockfd: int64; addr: int64; addrlen: int64 | Netz |
| `std/net/syscalls.lyx` | `RecvFrom` | sockfd: int64; buf: pchar; len: int64; flags: int64; src_addr: int64; addrlen: int64 | Netz, Eingabe (read/recv) |
| `std/net/syscalls.lyx` | `SendTo` | sockfd: int64; buf: int64; len: int64; flags: int64; dest_addr: int64; addrlen: int64 | Netz, Ausgabe (write/send) |
| `std/net/syscalls.lyx` | `NetClose` | fd: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `SetSockOpt` | sockfd: int64; level: int64; optname: int64; optval: int64; optlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `GetSockOpt` | sockfd: int64; level: int64; optname: int64; optval: int64; addrlen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `Fcntl` | fd: int64; cmd: int64; arg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `Shutdown` | sockfd: int64; how: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `Poll` | fds: int64; nfds: int64; timeoutMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `Select` | nfds: int64; readfds: int64; writefds: int64; exceptfds: int64; timeout: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/syscalls.lyx` | `NetRead` | fd: int64; buf: int64; count: int64 | Eingabe (read/recv) |
| `std/net/syscalls.lyx` | `NetWrite` | fd: int64; buf: int64; count: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetConnectRaw` | ip: int64; port: int64 | Netz, Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetConnect` | host: pchar; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/telnet.lyx` | `TelnetRead` | conn: TelnetConn; buf: int64; bufsize: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/telnet.lyx` | `TelnetWrite` | conn: TelnetConn; buf: int64; bufsize: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetWriteByte` | conn: TelnetConn; b: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetSendCommand` | conn: TelnetConn; cmd: int64; opt: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetWill` | conn: TelnetConn; opt: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetWont` | conn: TelnetConn; opt: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetDo` | conn: TelnetConn; opt: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetDont` | conn: TelnetConn; opt: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetNegotiate` | conn: TelnetConn | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetSendLine` | conn: TelnetConn; line: int64; len: int64 | Ausgabe (write/send) |
| `std/net/telnet.lyx` | `TelnetClose` | conn: TelnetConn | Ausgabe (write/send) |
| `std/net/tls.lyx` | `TLSInit` | - | Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/tls.lyx` | `TLSConnect` | ctx: TLSContext; fd: int64; hostname: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/tls.lyx` | `TLSRead` | conn: TLSConn; buf: int64; bufsize: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/tls.lyx` | `TLSWrite` | conn: TLSConn; buf: int64; bufsize: int64 | Ausgabe (write/send) |
| `std/net/tls.lyx` | `TLSClose` | conn: TLSConn | Ausgabe (write/send) |
| `std/net/tls.lyx` | `TLSFree` | ctx: TLSContext | kein Ein-/Ausgabe-Syscall |
| `std/net/tls.lyx` | `TLSInitMitStore` | trust: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls.lyx` | `TLSTrustAnzahl` | ctx: TLSContext | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12FehlerText` | rc: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Ok` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12WantRead` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12WantWrite` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12SpeicherBedarf` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Neu` | cfg: int64 | Ausgabe (write/send) |
| `std/net/tls12.lyx` | `Tls12Frei` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12UebernehmenClient` | c: int64; crand: int64; grp: int64; sk: int64; pk: int64; ch: int64; chLen: int64 | Ausgabe (write/send) |
| `std/net/tls12.lyx` | `Tls12FuetterHandschlag` | c: int64; buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Zustand` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Fertig` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Suite` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Gruppe` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12EMS` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12AlpnPos` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12AlpnLen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12SniLen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12SniPos` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12PeerZertifikat` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Fuetter` | c: int64; buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Ausgabe` | c: int64; buf: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12AusgabeOffen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls12.lyx` | `Tls12Schritt` | c: int64 | Ausgabe (write/send) |
| `std/net/tls12.lyx` | `Tls12Schreibe` | c: int64; buf: int64; len: int64 | Ausgabe (write/send) |
| `std/net/tls12.lyx` | `Tls12Lese` | c: int64; buf: int64; cap: int64 | Ausgabe (write/send) |
| `std/net/tls12.lyx` | `Tls12Schliessen` | c: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsOk` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsWantRead` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsWantWrite` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFehlerText` | rc: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsSpeicherBedarf` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsNeu` | cfg: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsFrei` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsZustand` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFertig` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsSuite` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsVersion` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsAlpnPos` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsAlpnLen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketSiegeln` | c: int64; jetzt: int64; nonce: int64; nonceLen: int64; out: int64; cap: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsTicketOeffnen` | c: int64; tkt: int64; tktLen: int64; jetzt: int64; suiteOut: int64; hlOut: int64; secOut: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsTicketMax` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketDa` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsWiederaufgenommen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsGesendet` | c: int64; typ: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketEinsetzen` | c: int64; tkt: int64; tktLen: int64; psk: int64; hl: int64; suite: int64; ageAdd: int64; empfangen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketFruehMax` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketFruehMaxEinsetzen` | c: int64; max: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketSuite` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketAgeAdd` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketZeit` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketRoh` | c: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsTicketPsk` | c: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsWiederaufnahmeGeheimnis` | c: int64; out: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsPeerAlert` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsPeerAlertStufe` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsGruppe` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsSniPos` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsSniLen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsPeerZertifikat` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFuetter` | c: int64; buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsAusgabe` | c: int64; buf: int64; cap: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsAusgabeOffen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsExportKeyingMaterial` | c: int64; label: int64; labelLen: int64; kontext: int64; kontextLen: int64; out: int64; outLen: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsSchritt` | c: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsSchreibe` | c: int64; buf: int64; len: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsLese` | c: int64; buf: int64; cap: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsKeyUpdateSenden` | c: int64; anfordern: bool | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsSchreibeFrueh` | c: int64; buf: int64; len: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsFruehZustand` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFruehAngenommen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsLetzteLeseFrueh` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFruehGelesen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsFruehGesendet` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsVerworfeneRecords` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsSchliessen` | c: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsQuicEin` | c: int64; tp: int64; tpLen: int64; peer: int64; peerCap: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsQuicVersion` | c: int64; version: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsQuicPeerTpLen` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsQuicAlert` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsQuicLeseStufe` | c: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls13.lyx` | `TlsQuicFuetter` | c: int64; stufe: int64; buf: int64; len: int64 | Ausgabe (write/send) |
| `std/net/tls13.lyx` | `TlsQuicSecret` | c: int64; stufe: int64; senden: bool; out: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsVersion12` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsVersion13` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsGruppeX25519` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsGruppeSecp256r1` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsGruppeX25519MLKEM768` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigGroesse` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigTicketSchluessel` | cfg: int64; gen: int64; schluessel: int64; lebensdauer: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigTicketSchluesselAlt` | cfg: int64; gen: int64; schluessel: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgTicketGen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgTicketLeben` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgTicketKey` | cfg: int64; gen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsKetteEintragGroesse` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigNeu` | cfg: int64; rolle: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigKette` | cfg: int64; kette: int64; ketteN: int64; key: int64; keyLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigKetten` | cfg: int64; tabelle: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsKetteEintrag` | tabelle: int64; idx: int64; name: int64; nameLen: int64; kette: int64; ketteN: int64; key: int64; keyLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigWiderrufHook` | cfg: int64; hook: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigGruppen` | cfg: int64; maske: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsSchemaBekannt` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigSignaturVerfahren` | cfg: int64; liste: int64; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgSigN` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgSigEintrag` | cfg: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgGrosseSignatur` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgSchemaErlaubt` | cfg: int64; s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigOcspAntwort` | cfg: int64; der: int64; derLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigOcspModus` | cfg: int64; modus: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigTrust` | cfg: int64; trust: int64; trustN: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigHost` | cfg: int64; host: int64; hostLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigAlpn` | cfg: int64; alpn: int64; alpnLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigClientAuth` | cfg: int64; modus: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigZeit` | cfg: int64; jetzt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigKettePruefen` | cfg: int64; an: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigMinVersion` | cfg: int64; ver: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigMaxVersion` | cfg: int64; ver: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgMinVersion` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgMaxVersion` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgErlaubt12` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgErlaubt13` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgRolle` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgCert` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgCertN` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgKey` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgKeyLen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgTrust` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgTrustN` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgHost` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgHostLen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgAlpn` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgAlpnLen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgClientAuth` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgJetzt` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgPruefen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgKetten` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgKettenN` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgWiderruf` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgGruppen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgOcsp` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgOcspLen` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgOcspModus` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigFrueheDaten` | cfg: int64; maxBytes: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsConfigWiederholungsschutz` | cfg: int64; speicher: int64; kapazitaet: int64; fensterSek: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsArSlotGroesse` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgFruehMax` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgArPtr` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgArKap` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgArFenster` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsCfgFruehAn` | cfg: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_config.lyx` | `TlsArVermerken` | cfg: int64; id: int64; jetzt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGrpX25519` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGrpSecp256r1` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGrpSecp384r1` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGruppenAnzahl` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGruppeNachRang` | i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGruppenRohLen` | grp: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGruppenGeheimLen` | grp: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkGruppenKurve` | grp: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketFassung` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketKopf` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketTag` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketRumpfFest` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketMax` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkTicketSiegeln` | cfg: int64; suite: int64; hashLen: int64; praefix: int64; resSecret: int64; jetzt: int64; tnonce: int64; tnonceLen: int64; scr: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkTicketOeffnen` | cfg: int64; tkt: int64; tktLen: int64; jetzt: int64; suiteOut: int64; hlOut: int64; secOut: int64; auszeitOut: int64; scr: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkByte` | buf: int64; pos: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkW16` | buf: int64; pos: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkW24` | buf: int64; pos: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkBytes` | buf: int64; pos: int64; src: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkR16` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkR24` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSuchen` | buf: int64; pos: int64; len: int64; typ: int64; lenPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkHashLeer` | hashLen: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkHash` | hashLen: int64; daten: int64; len: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkVerkehrsSchluessel` | hashLen: int64; keyLen: int64; secret: int64; keyOut: int64; ivOut: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkPlanEarly` | hashLen: int64; psk: int64; pskLen: int64; null64: int64; early: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkPraefixTls` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkPraefixDtls` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkFinishedKey` | hashLen: int64; praefix: int64; secret: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkBinderKey` | hashLen: int64; praefix: int64; psk: int64; pskLen: int64; leer64: int64; early64: int64; bk64: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkNonce` | iv: int64; seq: int64; out: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenGroesse` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenGroesseDtls` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenRandom` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenSidPos` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenSidLen` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenSuitePos` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenSuiteLen` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenExtPos` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenExtLen` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenOk` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenKurz` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenSidZuLang` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenKomp` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkChRahmen` | pos: int64; len: int64; r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkChRahmenDtls` | pos: int64; len: int64; r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenCookiePos` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkRahmenCookieLen` | r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkShRahmen` | pos: int64; len: int64; r: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkHrrRandom` | out: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkIstHrr` | zufall: int64; scr32: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSupportedVersionsCh` | buf: int64; pos: int64; mit12: bool | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSupportedVersionsSh` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkDtlsFassung` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkDtlsLegacyFassung` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSupportedVersionsChDtls` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSupportedVersionsShDtls` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSupportedGroups` | buf: int64; pos: int64; maske: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtKeyShareCh` | buf: int64; pos: int64; gruppe: int64; pk: int64; pkLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtKeyShareChHybrid` | buf: int64; pos: int64; pk: int64; pkLen: int64; xPk: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtKeyShareSh` | buf: int64; pos: int64; gruppe: int64; pk: int64; pkLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtKeyShareHrr` | buf: int64; pos: int64; gruppe: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSni` | buf: int64; pos: int64; host: int64; hostLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtAlpn` | buf: int64; pos: int64; liste: int64; listeLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtSigAlgs` | buf: int64; pos: int64; schemata: int64; anzahl: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtLeer` | buf: int64; pos: int64; typ: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtPskModes` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtPskVorspann` | buf: int64; pos: int64; tkt: int64; tktLen: int64; alter: int64; binderLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtPskLaenge` | tktLen: int64; binderLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtCookie` | buf: int64; pos: int64; cookie: int64; ckLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtEarlyLeer` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtEarlyMax` | buf: int64; pos: int64; max: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkExtStatusRequest` | buf: int64; pos: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkSignaturInhalt` | serverRolle: bool; transkript: int64; hashLen: int64; out: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkFinishedWert` | hashLen: int64; praefix: int64; secret: int64; transkript: int64; fk64: int64; out: int64 | Ausgabe (write/send) |
| `std/net/tls_kern.lyx` | `TkCvRumpf` | buf: int64; pos: int64; schema: int64; sig: int64; sigLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_kern.lyx` | `TkCertEinEintrag` | buf: int64; pos: int64; der: int64; derLen: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSInit` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSConnect` | ctx: TLSContext; fd: int64; hostname: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSRead` | conn: TLSConn; buf: int64; bufsize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSWrite` | conn: TLSConn; buf: int64; bufsize: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSClose` | conn: TLSConn | kein Ein-/Ausgabe-Syscall |
| `std/net/tls_openssl.lyx` | `TLSFree` | ctx: TLSContext | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `Htons` | port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `Ntohs` | port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `ParseIPAddr` | s: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `MakeSockAddr` | ip: IPAddr | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv4ToStr` | ip: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `SockAddrInCreate` | addr: int64; ip: int64; port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `TimeValCreate` | addr: int64; timeoutMs: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `SockAddrUnCreate` | addr: int64; path: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6MakeHi` | a: int64; b: int64; c: int64; d: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6MakeLo` | e: int64; f: int64; g: int64; h: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6GetGroup` | ip6Hi: int64; ip6Lo: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6LoopbackHi` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6LoopbackLo` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6AnyHi` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6AnyLo` | - | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `SockAddrIn6Create` | addr: int64; ip6Hi: int64; ip6Lo: int64; port: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `ParseIPv6` | s: int64; len: int64; outHi: int64; outLo: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/types.lyx` | `IPv6Format` | ip6Hi: int64; ip6Lo: int64; buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/udp.lyx` | `UdpBuildHeader` | buf: int64; src_port: int64; dst_port: int64; payload_len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/udp.lyx` | `UdpReadSrcPort` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/udp.lyx` | `UdpReadDstPort` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/udp.lyx` | `UdpReadLength` | buf: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/wait.lyx` | `SelectTimeval` | nfds: int64; readfds: int64; writefds: int64; exceptfds: int64; tv: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/wait.lyx` | `SelectTimespec` | nfds: int64; readfds: int64; writefds: int64; exceptfds: int64; ts: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/whois.lyx` | `WhoisStrLen` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/whois.lyx` | `WhoisQuery` | server: int64; query: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/whois.lyx` | `WhoisFree` | resp: WhoisResponse | kein Ein-/Ausgabe-Syscall |
| `std/net/whois.lyx` | `WhoisServerForDomain` | domain: pchar | kein Ein-/Ausgabe-Syscall |
| `std/net/whois.lyx` | `WhoisLookup` | domain: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/whois.lyx` | `WhoisLookupIP` | ip: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/net/whois.lyx` | `WhoisFormatIPv4` | ip: int64 | kein Ein-/Ausgabe-Syscall |
| `std/net/whois.lyx` | `WhoisExtractField` | data: int64; field: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLSendPacket` | ref conn: MySQLConn; data: int64; len: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLReadPacket` | ref conn: MySQLConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLConnect` | host: pchar; port: int64; user: pchar; pass: pchar; db: pchar | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLClose` | ref conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLQuery` | ref conn: MySQLConn; sql: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLError` | conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLErrno` | conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLAffectedRows` | conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLInsertId` | conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLNumFields` | res: MySQLResult | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLNumRows` | res: MySQLResult | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLFreeResult` | ref res: MySQLResult | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLFetchRow` | ref res: MySQLResult | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLDataSeek` | ref res: MySQLResult; rowNum: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLGetFieldName` | res: MySQLResult; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLGetFieldType` | res: MySQLResult; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLGetFieldLength` | res: MySQLResult; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLGetRowStr` | res: MySQLResult; row: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLGetRowInt` | res: MySQLResult; row: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLIsNull` | res: MySQLResult; row: int64; idx: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLBegin` | ref conn: MySQLConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLCommit` | ref conn: MySQLConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLRollback` | ref conn: MySQLConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLSetAutoCommit` | ref conn: MySQLConn; enable: bool | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLInTransaction` | conn: MySQLConn | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLStmtPrepare` | ref conn: MySQLConn; sql: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLStmtExecute` | ref conn: MySQLConn; stmt: MySQLStmt | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLStmtBindParam` | stmt: MySQLStmt; paramIdx: int64; typeCode: int64; buffer: int64; bufferLen: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtBindNull` | stmt: MySQLStmt; paramIdx: int64; isNull: bool | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtBindInt` | stmt: MySQLStmt; paramIdx: int64; value: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtBindStr` | stmt: MySQLStmt; paramIdx: int64; str: pchar | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtBindResult` | stmt: MySQLStmt; idx: int64; typeCode: int64; buffer: int64; bufferLen: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtFetch` | stmt: MySQLStmt | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtIsNull` | stmt: MySQLStmt; idx: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtClose` | ref stmt: MySQLStmt | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLStmtReset` | stmt: MySQLStmt | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/mysql.lyx` | `MySQLPoolCreate` | maxConnections: int64 | Ausgabe (write/send) |
| `std/db/mysql.lyx` | `MySQLPoolDestroy` | poolHandle: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/mysql.lyx` | `MySQLExecutePrepared` | ref conn: MySQLConn; sql: pchar; params: int64; nparams: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgWriteInt32BE` | buf: int64; off: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgReadInt32BE` | buf: int64; off: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgWriteInt16BE` | buf: int64; off: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgReadInt16BE` | buf: int64; off: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgBufNew` | - | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufFree` | b: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgBufReset` | b: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgBufAppend8` | b: int64; v: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufAppend16BE` | b: int64; v: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufAppend32BE` | b: int64; v: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufAppendStr` | b: int64; s: pchar | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufAppendBytes` | b: int64; src: int64; n: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgBufLen` | b: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgBufData` | b: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgTCPConnect` | host: pchar; port: int64 | Netz, Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgSendRaw` | fd: int64; buf: int64; len: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgRecvRaw` | fd: int64; buf: int64; len: int64 | Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgSendMsg` | fd: int64; msgType: int64; payload: int64; payloadLen: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgSendMsgBuf` | fd: int64; msgType: int64; b: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgSendStartup` | fd: int64; user: pchar; database: pchar | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgRecvMsg` | fd: int64; outType: int64; outBuf: int64; outLen: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgFreeMsg` | buf: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgSkipUntil` | fd: int64; stopType: int64; outBuf: int64; outLen: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgErrorField` | payload: int64; payloadLen: int64; fieldType: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgProbe` | host: pchar; port: int64; user: pchar; database: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgMD5AuthResponse` | password: pchar; user: pchar; salt: int64; out: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgSendPassword` | fd: int64; password: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgHandleParamStatus` | c: int64; payload: int64; payloadLen: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGScramClientFinal` | password: pchar; clientFirstBare: pchar; serverFirst: pchar; outServerSig: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `pgHandshake` | conn: int64; user: pchar; password: pchar; database: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGConnect` | host: pchar; port: int64; user: pchar; password: pchar; database: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGClose` | conn: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGError` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGErrorMessage` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGErrno` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGIsConnected` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGServerVersion` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGBackendPID` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetHost` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetPort` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetUser` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetDatabase` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetTxStatus` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgConnMsgBuf` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGFreeResult` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGQuery` | conn: int64; sql: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGNumRows` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGNumFields` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGAffectedRows` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGFetchRow` | result: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetStr` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetBytes` | result: int64; col: int64; outLen: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGGetInt` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetFloat` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetBool` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGIsNull` | result: int64; row: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetFieldName` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGGetFieldTypeOid` | result: int64; col: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGDataSeek` | result: int64; row: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGStmtReset` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGStmtFree` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGStmtPrepare` | conn: int64; name: pchar; sql: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGStmtExecute` | conn: int64; stmt: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGStmtClose` | conn: int64; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGStmtDescribe` | conn: int64; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `pgFormatInt64` | val: int64; buf: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindInt` | stmt: int64; i: int64; v: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindFloat` | stmt: int64; i: int64; v: f64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindStr` | stmt: int64; i: int64; v: pchar | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindBool` | stmt: int64; i: int64; v: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindBytes` | stmt: int64; i: int64; ptr: int64; len: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBindNull` | stmt: int64; i: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGBegin` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGCommit` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGRollback` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGBeginReadOnly` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGBeginSerializable` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGSavepoint` | conn: int64; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGRollbackTo` | conn: int64; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGReleaseSavepoint` | conn: int64; name: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGInTransaction` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGTxFailed` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGSetAutoCommit` | conn: int64; on: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGChanges` | conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGLastInsertId` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGEscapeStr` | dst: int64; src: pchar | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGTableExists` | conn: int64; table: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGColumnExists` | conn: int64; table: pchar; column: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGDropTable` | conn: int64; table: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGPoolCreate` | size: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGPoolDestroy` | pg: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGPoolAcquire` | pg: int64; host: pchar; port: int64; user: pchar; password: pchar; database: pchar | Netz, Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGPoolRelease` | pg: int64; conn: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGListen` | conn: int64; channel: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGUnlisten` | conn: int64; channel: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGNotify` | conn: int64; channel: pchar; payload: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGGetNotification` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGFreeNotification` | notif: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGWaitNotification` | conn: int64; timeout_ms: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGNotifPid` | notif: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGNotifChannel` | notif: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGNotifPayload` | notif: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `pgCsvEscape` | dst: int64; src: pchar | kein Ein-/Ausgabe-Syscall |
| `std/db/postgres.lyx` | `PGCopyBegin` | conn: int64; table: pchar; columns: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGCopyRow` | conn: int64; values: int64; count: int64 | Ausgabe (write/send) |
| `std/db/postgres.lyx` | `PGCopyEnd` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGCopyAbort` | conn: int64; errmsg: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/postgres.lyx` | `PGPing` | conn: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `redisParseInt` | s: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `appendDec` | buf: int64; pos: int64; val: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `appendBulk` | buf: int64; pos: int64; s: pchar | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `redisLeseRahmen` | conn: RedisConn | Eingabe (read/recv) |
| `std/db/redis.lyx` | `parseResp` | conn: RedisConn; n: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `RedisArrayGet` | reply: RedisReply; index: int64; outPtr: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `sendRaw` | conn: RedisConn; reqbuf: int64; req_len: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisConnect` | host: pchar; port: int64 | Netz, Datei, Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisClose` | conn: RedisConn | kein Ein-/Ausgabe-Syscall |
| `std/db/redis.lyx` | `RedisPing` | conn: RedisConn | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSet` | conn: RedisConn; key: pchar; value: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisGet` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisDel` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisExists` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisLPush` | conn: RedisConn; key: pchar; value: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisRPush` | conn: RedisConn; key: pchar; value: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisLPop` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisRPop` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisLRange` | conn: RedisConn; key: pchar; start: int64; stop: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisLLen` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisHSet` | conn: RedisConn; key: pchar; field: pchar; value: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisHGet` | conn: RedisConn; key: pchar; field: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisHGetAll` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisHDel` | conn: RedisConn; key: pchar; field: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisHIncrBy` | conn: RedisConn; key: pchar; field: pchar; increment: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSAdd` | conn: RedisConn; key: pchar; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSRem` | conn: RedisConn; key: pchar; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSIsMember` | conn: RedisConn; key: pchar; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSInter` | conn: RedisConn; key1: pchar; key2: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSUnion` | conn: RedisConn; key1: pchar; key2: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisZAdd` | conn: RedisConn; key: pchar; score: int64; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisZRange` | conn: RedisConn; key: pchar; start: int64; stop: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisZRevRank` | conn: RedisConn; key: pchar; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisExpire` | conn: RedisConn; key: pchar; seconds: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisPExpire` | conn: RedisConn; key: pchar; ms: int64 | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisTTL` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisUnlink` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisIncr` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisDecr` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSCard` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisZScore` | conn: RedisConn; key: pchar; member: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/redis.lyx` | `RedisSMembers` | conn: RedisConn; key: pchar | Ausgabe (write/send), Eingabe (read/recv) |
| `std/db/sqlite.lyx` | `SQLiteOpen` | path: pchar | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteClose` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteExec` | db: int64; sql: pchar | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteExecParam` | db: int64; sql: pchar; params: int64; nparams: int64 | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteErrmsg` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteErrno` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteStmtPrepare` | db: int64; sql: pchar | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteStmtFinalize` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteStmtReset` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteClearBindings` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBindInt` | stmt: int64; i: int64; v: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBindFloat` | stmt: int64; i: int64; v: f64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBindStr` | stmt: int64; i: int64; v: pchar | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBindNull` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteStmtStep` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnInt` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnFloat` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnText` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnIsNull` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnType` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnCount` | stmt: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnName` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBegin` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteCommit` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteRollback` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBeginImmediate` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteBeginExclusive` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteInTransaction` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteLastInsertId` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteChanges` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteTableExists` | db: int64; table: pchar | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteDropTable` | db: int64; table: pchar | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteVacuum` | db: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteSetJournalMode` | db: int64; mode: pchar | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteSetCacheSize` | db: int64; pages: int64 | Ausgabe (write/send) |
| `std/db/sqlite.lyx` | `SQLiteBindBlob` | stmt: int64; i: int64; ptr: int64; len: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnBlob` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
| `std/db/sqlite.lyx` | `SQLiteColumnBytes` | stmt: int64; i: int64 | kein Ein-/Ausgabe-Syscall |
