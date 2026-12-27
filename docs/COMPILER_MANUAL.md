# Lyx Compiler Manual

## Document Information

| Field | Value |
|-------|-------|
| **Document** | COMPILER-MANUAL-001 |
| **Version** | 0.7.0-aerospace |
| **Date** | 2026-04-03 |
| **Status** | historisch -- Momentaufnahme, siehe Hinweis unter dieser Tabelle |
| **Compiler** | Lyx Compiler (lyxc) v0.7.0-aerospace |
| **DO-178C** | nicht qualifiziert; Einordnung siehe den Hinweis unter dieser Tabelle (DO-330 Criterion 1, bei DAL A also TQL-1) |


> **Stand und Geltung (#2937).** Version, Datum und Zahlen dieses Dokuments
> beziehen sich auf `0.7.0-aerospace` vom 2026-04-03 und bleiben als
> Zeitpunkt stehen. Der Compiler ist seither bei **1.2.62A**; die Zahlen
> gelten für ein Erzeugnis, das es nicht mehr gibt, und sind nicht
> nachfahrbar — das Dokument nennt keinen Befehl, keine Testdatei und kein
> Make-Ziel. Es wird deshalb **nicht weitergepflegt** und ist kein Nachweis.
>
> Vor allem: **lyxc ist nicht qualifiziert.** Eine Qualifizierung nach DO-330
> ist keine Eigenschaft, die ein Werkzeug von sich aus hat, und keine, die
> der Hersteller sich selbst bescheinigt — sie entsteht in einem
> Zertifizierungsvorhaben, gegen Werkzeuganforderungen, mit einem von der
> Zulassungsbehörde akzeptierten Qualifizierungspaket, und gilt nur für
> dessen Kontext. Die frühere Kopfzeile „TQL-5 Qualified" war zudem sachlich
> die falsche Stufe: lyxc **erzeugt Code** und kann damit einen Fehler ins
> Erzeugnis einbringen (DO-330 Criterion 1, bei DAL A also TQL-1). TQL-5 wäre
> die Einstufung für ein Werkzeug, das Verifikation automatisiert, ohne Code
> zu erzeugen. Die Werkzeuganforderungen, gegen die geprüft würde, existieren
> nicht (#2921).
>
> Der offene Stand steht in den Issues #2912–#2929 (Redundanz, Heap-Verbot,
> Aufrufgraph) und #2921 (Werkzeuganforderungen).

---

## 1. Introduction

### 1.1 Purpose

This manual provides complete documentation for the Lyx Compiler (lyxc), a native compiler for the Lyx programming language written in FreePascal. It produces directly executable binaries for multiple platforms without libc, without linker, using pure syscalls or WinAPI.

### 1.2 Scope

This manual covers:
- Language specification overview
- Compiler usage and options
- Target platforms and architectures
- Safety-critical features (DO-178C)
- Build and deployment procedures

### 1.3 Target Audience

- Application developers using the Lyx language
- Safety engineers performing DO-178C certification
- Compiler maintainers and contributors

---

## 2. Language Specification

### 2.1 Overview

Lyx is a **procedural**, **statically typed** programming language inspired by C and Rust, with its own compact syntax. It is designed for safety-critical embedded systems and aerospace applications.

### 2.2 Types

| Type | Description | Size |
|------|-------------|------|
| `int64` / `int` | Signed 64-bit Integer | 8 bytes |
| `f32` | 32-bit Floating-Point (IEEE 754) | 4 bytes |
| `f64` | 64-bit Floating-Point (IEEE 754) | 8 bytes |
| `bool` | `true` / `false` | 1 byte |
| `void` | Only as function return type | — |
| `pchar` | Pointer to null-terminated bytes | 8 bytes |
| `pchar?` | Nullable pointer | 8 bytes |
| `array` | Dynamic array (heap, fat pointer) | 24 bytes |
| `parallel Array<T>` | SIMD-optimized array | 24 bytes |
| `struct` | User-defined record type | Varies |
| `class` | Heap-allocated OOP type | Varies |
| `Map<K,V>` | Associative array | Varies |
| `Set<T>` | Unordered unique collection | Varies |
| `QBool` | Probabilistic boolean (0.0-1.0) | 8 bytes |

### 2.3 Storage Classes

| Keyword | Mutable | Compile-time | Storage |
|---------|:-------:|:------------:|---------|
| `var` | yes | — | Stack/Data (global) |
| `let` | no | — | Stack/Data (global) |
| `co` | no | optional | Stack |
| `con` | no | yes | Immediate / rodata |

### 2.4 Operators

| Priority | Operators | Description |
|:--------:|-----------|-------------|
| 1 (low) | `\|>` | Pipe (function chaining) |
| 2 | `\|\|` | Logical Or |
| 3 | `&&` | Logical And |
| 4 | `==` `!=` `<` `<=` `>` `>=` | Comparison (returns `bool`) |
| 5 | `+` `-` | Addition, Subtraction |
| 6 | `*` `/` `%` | Multiplication, Division, Modulo |
| 7 (high) | `!` `-` (unary) | Logical NOT, Negation |
| 8 | `as` | Type-Casting |

### 2.5 Control Flow

- `if (condition) { ... } else { ... }`
- `while (condition) { ... }`
- `switch (expr) { case N: ... default: ... }`
- `return expr;`

### 2.6 Functions

```lyx
fn add(a: int64, b: int64): int64 {
  return a + b;
}

fn greet() {
  PrintLn("Hello!");
}
```

### 2.7 OOP: Classes with VMT

```lyx
type Animal = class {
  name: pchar;
  virtual fn speak() { PrintLn("sound"); }
};

type Dog = class extends Animal {
  override fn speak() { PrintLn("woof"); }
};
```

### 2.8 Generics

```lyx
fn max[T](a: T, b: T): T {
  if (a > b) { return a; }
  return b;
}
```

### 2.9 Pattern Matching

```lyx
match (x) {
  case 0 => PrintLn("zero");
  case 1 | 2 => PrintLn("small");
  default => PrintLn("other");
}
```

### 2.10 Exception Handling

```lyx
try {
  risky_operation();
} catch {
  PrintLn("error occurred");
}
```

### 2.11 Annotations

Annotations modify the compiler's behavior for the decorated declaration. They are prefixed with `@` and appear immediately before the keyword they annotate.

#### Overview

| Annotation | Target | Status | Description |
|------------|--------|:------:|-------------|
| `@export` | `fn` | ✅ | Export function symbol (ELF/PE/Mach-O) |
| `@jni(class="...", method="...")` | `fn` | ✅ | Android JNI name mangling (`Java_<class>_<method>`) |
| `@packed` | `struct` type | ✅ | Compact field layout — natural type sizes instead of 8-byte alignment |
| `@big_endian` | struct field | ✅ | Byte-swap (BSWAP) on load and store |
| `@redundant` | `var` (local or module) | ✅ | Triple Modular Redundancy (TMR): 3 copies, majority-vote read |
| `@capabilities([...])` | `fn` | ✅ | LCBS: declare required runtime capabilities |
| `@uses_caller_cap([...])` | `fn` | ✅ | LCBS: inherit capabilities from caller |
| `@cap(path)` | `extern fn` | ✅ | LCBS: map FFI call to capability path |
| `@energy(N)` | `fn` | ✅ | Energy level override for this function (1–5); sets the loop unroll factor |

#### `@export`

Makes the function symbol publicly visible in the output binary (equivalent to `__attribute__((visibility("default")))` in C).

```lyx
@export fn add(a: int64, b: int64): int64 {
  return a + b;
}
```

#### `@jni(class="…", method="…")`

Mangles the function name to the Android JNI format `Java_<class>_<method>`. Required for functions callable from Java/Kotlin via JNI.

`class` and `method` are both required and both take **string literals**. Anything else is a compile error (`@jni erwartet Zeichenketten …`, `@jni braucht class UND method`, unknown key) — an unquoted `@jni(class=com.example.MyClass, …)` used to be accepted and silently exported the bare function name (#3116).

```lyx
@jni(class="com/example/Main", method="hello")
fn hello(): void {
  PrintLn("Hello from Lyx!");
}
```

#### `@packed` (struct)

Fields are laid out at their natural type widths instead of the default 8-byte stride. Useful for binary protocols, hardware register maps, and memory-mapped I/O.

| Type | Normal stride | `@packed` stride |
|------|:-------------:|:----------------:|
| `uint8` / `int8` / `char` | 8 bytes | 1 byte |
| `uint16` / `int16` | 8 bytes | 2 bytes |
| `uint32` / `int32` / `f32` | 8 bytes | 4 bytes |
| `int64` / `f64` / `pchar` | 8 bytes | 8 bytes |

```lyx
@packed type EthernetHeader = struct {
  dst:      uint8;   // offset 0
  src:      uint8;   // offset 1
  ethertype: uint16; // offset 2
};
```

Fields may also carry explicit byte offsets with `at(N)`:

```lyx
@packed type StatusReg = struct {
  ready: uint8 at(0);
  flags: uint8 at(1);
  value: uint32 at(4);
};
```

#### `@big_endian` (struct field)

Emits a `BSWAP` instruction after every load and before every store of the annotated field. Only valid on integer fields (`uint8`–`uint64`, `int8`–`int64`). Applying `@big_endian` to an `f64` field is a **compile error**.

```lyx
@packed type IPv4Header = struct {
  @big_endian total_len: uint16;
  @big_endian src_addr:  uint32;
};
```

#### `@redundant` (variable)

Triple Modular Redundancy (TMR) for a local or module-level scalar variable:

- **Storage**: a local variable uses 3 adjacent stack slots. A module variable uses 3 data cells 4096 bytes apart.
- **Write**: every assignment updates all 3 copies.
- **Read**: majority vote; the minority copy is repaired. Without a majority the program aborts.
- **Limits**: two equally corrupted copies win the vote. Adjacent local slots can be hit by one defect.
  Per-target support and evidence: `docs/fdc.md`.

```lyx
fn criticalCounter(): int64 {
  @redundant var count: int64 := 0;
  count := count + 1;
  return count;
}
```

#### LCBS Annotations (`@capabilities`, `@uses_caller_cap`, `@cap`)

These annotations are part of the Lyx Capability-Based Security (LCBS) system. See `docs/capabilities.md` for the full reference.

An `extern fn` whose symbol the compiler cannot classify needs a capability annotation (FFI sandbox, fail-closed). The standard library is exempt as the binding layer — but only units that were actually read from the authoritative library tree: `--std-path` / `LYX_STD_PATH` if set, otherwise the installation (`/usr/include/lyx/units`). The unit name alone (`std.*`, `src.*`) or a directory called `std/` next to the program does not grant this trust (since 1.2.20D, #2202). When compiling from a checkout of the library itself, name it: `--std-path=.`.

```lyx
@capabilities([fs.read, net.connect])
fn fetchConfig(path: pchar): void { ... }

@uses_caller_cap([fs.read])
fn readLine(fd: int64): pchar { ... }

@cap(fs.read)
extern fn open(path: pchar, flags: int64, mode: int64): int64 link "libc.so.6";
```

#### `@energy(N)` (fn)

Overrides the energy level (1 = minimal, 5 = extreme) for the annotated function, independently of the global `--target-energy` flag (default level: 3).

The level has exactly one effect: the loop unroll factor of the x86-64 code generator.

| Level | Unroll factor |
|-------|---------------|
| 1 | 1× (no unrolling) |
| 2 | 2× |
| 3 (default) | 4× |
| 4 | 4× |
| 5 | 8× |

It does **not** select instruction sets, SIMD/FPU/AVX-512 use or a battery profile, and the IR backends (arm64, riscv, esp32, arm-cm4, lyxos) ignore it. Instruction set selection goes through `--target-cpu` / `@cpu`.

```lyx
@energy(5)
fn hotLoop(data: pchar, len: int64): void { ... }
```

---

## 3. Compiler Usage

### 3.1 Basic Usage

```bash
# Compile and run (default target: host OS)
./lyxc program.lyx -o program
./program

# Cross-compile for different platforms
./lyxc program.lyx -o program.exe --target=win64
./lyxc program.lyx -o program --target=arm64
./lyxc program.lyx -o program --target=riscv

# Or keep it all in a project file (see 3.3)
./lyxc project.lpf
```

### 3.2 Command-Line Options

| Option | Description |
|--------|-------------|
| `-o <file>` | Output file (default: a.out / a.exe) |
| `-I <path>` | Add include path for modules (repeatable) |
| `--std-path=PATH` | Override standard library path; also the tree whose units count as the trusted FFI binding layer (#2202) |
| `--target=TARGET` | Target platform (linux, win64, arm64, macosx64, macos-arm64, esp32, riscv) |
| `--arch=ARCH` | Architecture (x86_64, arm64, xtensa, riscv) |
| `--target-energy=<1-5>` | Energy level (1=minimal, 5=extreme); sets only the x86-64 loop unroll factor 1/2/4/4/8, see `@energy(N)` |
| `--emit-asm` | Write x86-64 disassembly of the generated code to `<output>.asm` |
| `--dump-asm` | Same disassembly, to standard output |
| `--asm-listing` | Disassembly annotated with source line numbers at function entries |
| `--dump-relocs` | Show relocations and external symbols |
| `--profile` | Run-time profiling per function: with the flag, the program prints one `[PROFILE] <name>: N calls, ...` line per function at exit (x86-64 in cycles, arm64 and riscv64 in ns). Without the flag the profiling registry is empty, and `profile_report()` prints nothing (checked on x86-64 and arm64; `tests/profile_leer_3598_test.sh`) |
| `--trace-imports` | Debug import resolution |
| `--lint` | Enable linter warnings |
| `--lint-only` | Lint only, don't compile |
| `--no-lint` | Disable linter warnings |
| `--no-opt` | Disable IR optimizations |
| `--mcdc-struktur` | MC/DC structure analysis at compile time: counts decisions and conditions, reports the minimum test-case count `n+1`. No instrumentation, no run-time measurement — not the achieved coverage DO-178C DAL A asks for (#2917) |
| `--mcdc` | Alias for `--mcdc-struktur` |
| `--mcdc-report` | Per-decision listing of that structure analysis |
| `--static-analysis` | Run static analysis (7 passes) |
| `--version` | Show version (TOR-001) |
| `--build-info` | Show build identification (TOR-002) |
| `--config` | Show configuration (TOR-003) |

### 3.3 Project Files (`*.lpf`)

A project file replaces a long command line. `lyxc project.lpf` reads the source
to compile, the switches, the include paths and the required LPM packages from
one place — reproducible and reviewable in Git.

```toml
[projekt]                            # or [project]
quelle  = "apps/vcldemo.lyx"         # required — the .lyx to compile
ziel    = "lyxos"                    # like --target=
ausgabe = "build/vcldemo.lbf"        # like -o

[include]
pfade = [".", "platform/lyxos"]      # like -I, in order

[schalter]                           # or [flags]
liste = ["--emit=lbf", "-O2"]        # exactly as they would appear on the command line

[pakete]                             # or [packages]
vega = "0.3.1"                       # resolved through `lpm resolve`
```

German and English key names are both accepted (`quelle`/`source`,
`ziel`/`target`, `ausgabe`/`output`, `pfade`/`paths`, `liste`/`flags`).
Comments start with `#` or `//`.

**Rules that matter in practice:**

| Rule | Why |
|---|---|
| A switch on the command line **overrides** the project file | `lyxc demo.lpf --target=linux` gives a quick counter-check without editing the file |
| Relative paths count from the **directory of the `.lpf`**, not the working directory | otherwise the same file would compile differently depending on where it is invoked |
| Include paths and switches from the file are **added**, not replaced | `-I` on the command line stays in effect |
| Unknown sections and keys are **reported**, not skipped | a typo in `[incldue]` would otherwise swallow every path in it and surface later as "Modul nicht gefunden" |
| A package that cannot be resolved **fails the build** | with the package name and version, instead of a missing-module error further downstream |

**Packages.** Each entry under `[pakete]` is resolved by running
`lpm resolve <name> <version>`; the cache path it prints becomes a *package
root*. A package is stored flat in the cache
(`~/.lpm/cache/vega/0.3.1/types.lyx`) while its unit is called `vega.types`, so
the mapping is by package name — a plain include path would not find it. If
`lpm` is not installed, list the directory under `[include]` instead.

### 3.4 Target Platforms

| Target | Architecture | Format | ABI | Status |
|--------|-------------|--------|-----|--------|
| `linux` | x86_64 | ELF64 | SysV ABI | ✅ Stable |
| `arm64` | ARM64 | ELF64 | AAPCS64 | ✅ Stable |
| `win64` | x86_64 | PE32+ | Windows x64 | ✅ Stable |
| `macosx64` | x86_64 | Mach-O | SysV ABI | ✅ Stable |
| `macos-arm64` | ARM64 | Mach-O | AAPCS64 | ✅ Stable |
| `esp32` | Xtensa | ELF32 | Simplified SysV | ⚠️ Experimental |
| `riscv` | RV64GC | ELF64 | LP64D | ✅ Stable |

#### 3.4.1 win64: Bibliotheksnamen und Sockets (#2480)

`extern fn ... link "libc.so.6"` ist ein LINUX-Name. Beim Ziel `win64` schreibt
das Backend ihn auf den DLL-Namen um, den der Windows-Lader kennt — sonst
scheitert der Start der .exe, bevor eine Zeile eigener Code laeuft
("Die Ausfuehrung des Codes kann nicht fortgesetzt werden, da libc.so.6 nicht
gefunden wurde").

| `link` | DLL unter win64 |
|---|---|
| `libc.so.*` | `msvcrt.dll` — bei Winsock-Funktionen (`socket`, `connect`, `send`, `recv`, `select`, …) `ws2_32.dll` |
| `libm.so.*` | `msvcrt.dll` |
| `libdl.so.*`, `libpthread.so.*` | `kernel32.dll` |
| `libcrypto.so.*` | `libcrypto-3-x64.dll` |
| `libssl.so.*` | `libssl-3-x64.dll` |
| sonstiges `libX.so.N` | `libX.dll` |
| Name ohne `.so` (`"user32.dll"`) | unveraendert |

Die OpenSSL-DLLs muessen neben der .exe liegen; sie gehoeren nicht zu Windows.

Fuer TCP gibt es `std.net.tcp`, zweimal mit gleichen Signaturen — Linux ueber
`std.net.socket`, win64 ueber `std.net.socket_win` (Winsock, WSAStartup,
`closesocket`, Zeitgrenzen in Millisekunden). Ausgewaehlt wird ueber den
Include-Pfad, der Plattformpfad kommt als LETZTES `-I`:

```bash
# Linux
lyxc prog.lyx --std-path=<aurum> -I <aurum>/platform/linux -o prog
# Windows
lyxc prog.lyx --std-path=<aurum> -I <aurum>/platform/win64 \
  --target=win64 --format=pe -o prog.exe
```

`std.net.tcp` loest auch Namen auf: `TcpResolve(host)` und
`TcpConnectHost(host, port)`. Unter Linux spricht `std.net.dns` selbst DNS,
unter Windows fragt `getaddrinfo` den Loeser des Systems — dort gibt es weder
die UDP-Syscalls noch `/etc/resolv.conf`.

`std.net.socket`, `std.net.dns` und `std.net.https` bleiben Linux-only: sie
arbeiten ueber rohe Syscalls. UDP, Raw-Sockets und ICMP sind nicht nach
Windows portiert.

---

## 4. Built-in Functions

### 4.1 I/O Builtins

| Function | Signature | Description |
|----------|-----------|-------------|
| `Print(a, ...)` | `any… → void` | Output 1–6 args of any type (compile-time type dispatch) |
| `PrintLn(a, ...)` | `any… → void` | Like `Print`, appends `\n` |
| `EPrint(a, ...)` | `any… → void` | Like `Print`, writes to stderr |
| `EPrintLn(a, ...)` | `any… → void` | Like `PrintLn`, writes to stderr |
| `PrintStr(s)` | `pchar → void` | Output string until null terminator |
| `PrintInt(x)` | `int64 → void` | Output integer as decimal |
| `PrintFloat(x)` | `f64 → void` | Output float (sign + integer + 6 decimals) |
| `exit(code)` | `int64 → void` | Terminate with exit code |

### 4.2 Debugging

| Function | Signature | Description |
|----------|-----------|-------------|
| `Inspect(x)` | `any → void` | Runtime debug output to stderr: `[Inspect:name] value`. Formatted by type like `EPrintLn` — integers decimal, `bool` as `true`/`false`, `pchar` as text, `f64`/`f32` as decimal. Structs and classes print their fields (`{a=1, b=0}`); arrays print `[1, 2]` and maps `{k: v}` (table order) when elements, keys and values are scalar. Fixed arrays are listed up to 16 elements. Everything else prints `<Adresse N>` (the head address, marked as such). Same output on x86-64, arm64, riscv64, win64; `name` is `?` for anything but a plain variable (#3127, #3128) |

### 4.3 Random

| Function | Signature | Description |
|----------|-----------|-------------|
| `Random()` | `void → int64` | Pseudo-random number (LCG) |
| `RandomSeed(s)` | `int64 → void` | Set LCG seed |

### 4.4 Array Builtins

| Function | Signature | Description |
|----------|-----------|-------------|
| `push(arr, val)` | `array, int64 → void` | Append element |
| `pop(arr)` | `array → int64` | Remove and return last |
| `len(arr)` | `array → int64` | Element count |
| `free(arr)` | `array → void` | Free heap memory |

### 4.5 String Builtins

| Function | Signature | Description |
|----------|-----------|-------------|
| `StrLen(s)` | `pchar → int64` | String length |
| `StrCharAt(s, i)` | `pchar, int64 → int64` | Character at position |
| `StrSetChar(s, i, c)` | `pchar, int64, int64 → void` | Set character |
| `StrNew(cap)` | `int64 → pchar` | Allocate buffer |
| `StrFree(s)` | `pchar → void` | Free buffer |
| `StrAppend(dest, src)` | `pchar, pchar → pchar` | Append (reallocating) |
| `StrConcat(a, b)` | `pchar, pchar → pchar` | Concatenate |
| `StrCopy(s)` | `pchar → pchar` | Duplicate string |
| `StrFindChar(s, ch, start)` | `pchar, int64, int64 → int64` | Find character |
| `StrSub(s, start, len)` | `pchar, int64, int64 → pchar` | Extract substring |
| `StrFromInt(n)` | `int64 → pchar` | Integer to string |
| `StrStartsWith(s, prefix)` | `pchar, pchar → bool` | Prefix check |
| `StrEndsWith(s, suffix)` | `pchar, pchar → bool` | Suffix check |
| `StrEquals(a, b)` | `pchar, pchar → bool` | Equality check |

### 4.6 System Builtins

| Function | Signature | Description |
|----------|-----------|-------------|
| `getpid()` | `void → int64` | Process ID |
| `sleep_ms(ms)` | `int64 → void` | Sleep milliseconds |
| `now_unix()` | `void → int64` | Unix timestamp |
| `now_unix_ms()` | `void → int64` | Unix timestamp (ms) |
| `open(path, flags, mode)` | `pchar, int64, int64 → int64` | Open file |
| `read(fd, buf, count)` | `int64, pchar, int64 → int64` | Read from file |
| `write(fd, buf, count)` | `int64, pchar, int64 → int64` | Write to file |
| `close(fd)` | `int64 → int64` | Close file |
| `mmap(size, prot, flags)` | `int64, int64, int64 → pchar` | Memory map |
| `munmap(addr, size)` | `pchar, int64 → void` | Unmap memory |

### 4.7 Safety Builtins (ESP32)

| Function | Description |
|----------|-------------|
| `watchdog_feed()` | Feed task watchdog |
| `watchdog_init(timeout_ms)` | Initialize watchdog |
| `brownout_check()` | Check voltage (mV) |
| `brownout_config(threshold_mV)` | Set brownout threshold |
| `flash_verify(offset, size)` | Flash integrity check (CRC32) |
| `secure_boot()` | Verify secure boot |
| `mpu_config(region, addr, size, cfg)` | Configure PMP region |
| `cache_flush()` | Flush cache for DMA |
| `stack_canary_check()` | Check stack canary |
| `wdt_reset()` | Force watchdog reset |
| `coredump_save()` | Save coredump to flash |

### 4.8 Safety Builtins (RISC-V)

| Function | Description |
|----------|-------------|
| `pmp_config(region, addr, size, cfg)` | Configure PMP region |
| `pmp_lock(region)` | Lock PMP region |
| `ebreak()` | Breakpoint instruction |
| `fence()` | Memory barrier |
| `fence_i()` | Instruction fence |
| `csr_read(csr_num)` | Read CSR |
| `csr_write(csr_num, value)` | Write CSR |
| `csr_set(csr_num, mask)` | Set CSR bits |
| `csr_clear(csr_num, mask)` | Clear CSR bits |
| `get_mhartid()` | Get hart ID |
| `get_mcycle()` | Get cycle counter |
| `get_time()` | Get time CSR |
| `wfi()` | Wait for interrupt |
| `mret()` | Return from machine mode |
| `sret()` | Return from supervisor mode |

### 4.9 Safety Builtins (ARM Cortex-M)

| Function | Description |
|----------|-------------|
| `mpu_enable()` | Enable MPU |
| `mpu_config(region, addr, size, ap)` | Configure MPU region |
| `stack_canary_check()` | Check stack canary |
| `set_unprivileged()` | Switch to unprivileged mode |
| `set_privileged()` | Switch to privileged mode |
| `get_fault_status()` | Read CFSR/HFSR |
| `get_fault_address()` | Read MMFAR/BFAR |
| `clear_fault_status()` | Clear fault status |
| `bkpt()` | Breakpoint instruction |

---

## 5. Standard Library

### 5.1 Available Modules

| Module | Description |
|--------|-------------|
| `std.math` | Mathematical functions (Abs64, Min64, Max64, Sqrt64, Sin64, Cos64, etc.) |
| `std.io` | I/O functions (print, PrintLn, Printf) |
| `std.string` | String manipulation (StrLength, StrFind, StrToLower, StrToUpper, etc.) |
| `std.env` | Environment API (ArgCount, Arg, init) |
| `std.time` | Date and time functions |
| `std.geo` | Geolocation (Decimal Degrees, Distance, BoundingBox) |
| `std.fs` | Filesystem operations (open, read, write, close) |
| `std.crt` | ANSI Terminal utilities (colors, cursor control) |
| `std.pack` | Binary serialization (VarInt, packing) |
| `std.regex` | Regex matching |
| `std.qbool` | Probabilistic Boolean Type |
| `std.vector` | 2D Vector library |
| `std.list` | Collections (StaticList, Stack, Queue, RingBuffer) |
| `std.rect` | Rectangle utilities |
| `std.color` | RGBA Color utilities |
| `std.log` | Logging module (debug, info, warn, error, fatal) |
| `std.os` | OS module (pid, env, time, sleep, system info) |
| `std.net` | Network library (17 protocols: TCP, UDP, DNS, HTTP, HTTPS, TLS, SMTP, IMAP, etc.) |

---

## 6. DO-178C Safety Features

### 6.1 Tool Qualification (TQL-5)

The Lyx compiler is qualified as a **TQL-5 Development Tool** per DO-178C Section 12.2.

```bash
./lyxc --version        # TOR-001: Version
./lyxc --build-info     # TOR-002: Build identification
./lyxc --config         # TOR-003: Configuration
```

### 6.2 MC/DC structure analysis

```bash
./lyxc program.lyx -o program --mcdc-struktur
./lyxc program.lyx -o program --mcdc-struktur --mcdc-report
```

Counts decisions and conditions and reports the minimum test-case number. It is
**not** the achieved MC/DC coverage DAL A requires, and nothing is instrumented
(#2917).

### 6.2a What these features do NOT provide

Read `ebnf.md` section 20.2 before building a certification argument on this
tool chain. In short (#2920):

- **No partitioning.** No partition concept, no MPU/MMU support, no time
  partitioning — "Freedom from Interference" (DO-178C §2.4) cannot be shown
  with the means of this tool chain.
- **`@wcet` counts iterations, not cycles.** It is not a run-time bound; a WCET
  analysis has to come from outside. The TMR voter alone costs about 64 bytes of
  code and three memory accesses *per read*, inline at every read site, and
  `@wcet` does not see that cost.
- **`.meta_safe` answers SEU detection, not authenticity.** Its page hashes are
  CRC32 (IEEE 802.3): appropriate for random bit flips (2^-32 miss probability
  per corrupted page), worthless against tampering. SHA-256 is available in the
  tree and is what an authenticity argument needs, plus a signature.
- **No independence of verification** between development and verification
  activities, as DO-178C requires from DAL C upwards.

### 6.3 Static Analysis

```bash
./lyxc program.lyx -o program --static-analysis
```

7 analysis passes:
1. Data-Flow Analysis (Def-Use chains)
2. Live Variable Analysis (unused variable detection)
3. Constant Propagation (known constant tracking)
4. Null Pointer Analysis (null dereference detection)
5. Array Bounds Analysis (index safety)
6. Termination Analysis (unbounded loop detection)
7. Stack Usage Analysis (worst-case calculation)

### 6.4 Deterministic Code Generation

Lyx guarantees **bit-for-bit reproducible builds**:
- Same source + same config → identical binary (verified by hash)
- No non-deterministic optimizations
- No time-dependent decisions
- Fixed register allocation
- Fixed stack layout calculation

---

## 7. Build System

### 7.1 Building the Compiler

```bash
# From repo root (recommended):
make build          # produces ./lyxc

# From compiler directory:
cd compiler && make build

# Debug build:
make debug          # produces ./lyxc_debug

# End-to-end tests:
make e2e
```

### 7.2 Compiler Structure

```
compiler/
├── lyxc.lpr                 # Main program (entry point)
├── Makefile                 # Build rules
├── frontend/                # Lexer, Parser, AST, Sema
├── backend/                 # Code generation per platform
│   ├── x86_64/              #   x86-64 Linux/Windows
│   ├── arm64/               #   ARM64 Linux
│   ├── macosx64/            #   macOS x86-64
│   ├── win_arm64/           #   Windows ARM64
│   ├── xtensa/              #   ESP32/Xtensa
│   ├── riscv/               #   RISC-V RV64GC
│   ├── arm_cm/              #   ARM Cortex-M
│   ├── elf/                 #   ELF64 Writers
│   ├── pe/                  #   PE64 Writer
│   └── macho/               #   Mach-O Writer
├── ir/                      # IR definitions, lowering, optimization
│   ├── ir.pas               #   IR instruction definitions
│   ├── lower_ast_to_ir.pas  #   AST → IR lowering
│   ├── ir_optimize.pas      #   Constant folding, CSE, DCE
│   ├── ir_mcdc.pas          #   MC/DC structure analysis (counts, no instrumentation)
│   └── ir_static_analysis.pas # Static analysis (7 passes)
├── util/                    # Utilities (bytes, diag)
└── tests/                   # Test suite
```

---

## 8. Version History

### v0.7.0-aerospace (2026-04-03)

**New Features:**
- DO-178C TQL-5 Tool Qualification (TOR-001, TOR-002, TOR-003)
- MC/DC structure analysis: decision/condition counts and the minimum test-case
  number. DAL A requires the ACHIEVED coverage; this is not it (#2917)
- Static Analysis: 7 passes (Data-Flow, Live-Vars, Const-Prop, Null-Ptr, Array-Bounds, Termination, Stack)
- Test Generation: Fuzzing, Boundary-Value, Mutation Testing, Symbolic Execution
- RISC-V RV64GC Backend with PMP, CSR access, ecall/ebreak
- ARM Cortex-M Safety Backend with MPU, Fault-Handlers, Stack-Canary
- ESP32 Safety Features: Watchdog, Brownout, Flash-Verify, MPU, Stack-Canary
- 100% IR Coverage in all 7 backends (TOR-011 validated)
- Reference Interpreter for compiler verification (22/22 tests; removed since, see [referenzinterpreter.md](referenzinterpreter.md), #3466)
- Deterministic code generation validated (18/18 tests)

### v0.6.0-aerospace (2026-03-30)

**New Features:**
- Self-hosting compiler (Singularity achieved)
- Windows ARM64 full builtins
- Xtensa/ESP32 builtins
- macOS x86_64 builtins
- ARM64 Linux full builtins

### v0.5.7 (2026-03-25)

**New Features:**
- Exception Handling: try/catch/throw
- Multi-Return / Tuples
- Generics with monomorphization
- Pattern Matching: match/case/default
- Dynamic String Builtins
- HashMap Builtins (FNV-1a)
- Argv Builtins

---

## 9. Known Issues and Workarounds

### 9.1 ESP32 Backend

| Issue | Severity | Workaround |
|-------|----------|------------|
| Segfault during compilation | Medium | Use simpler programs, avoid deep recursion |
| Dynamic linking not implemented | Low | Use static linking only |
| Limited standard library support | Low | Use built-in functions only |

### 9.2 ARM Cortex-M Backend

| Issue | Severity | Workaround |
|-------|----------|------------|
| TrustZone support is stub only | Low | Use M-mode only for critical code |
| No hardware FPU support | Medium | Use software float emulation |

### 9.3 RISC-V Backend

| Issue | Severity | Workaround |
|-------|----------|------------|
| Dynamic linking not implemented | Low | Use static linking only |
| Limited atomic operation support | Low | Use LR/SC for simple cases |

### 9.4 General

| Issue | Severity | Workaround |
|-------|----------|------------|
| Large programs may exceed stack limits | Medium | Increase stack size or reduce recursion |
| Some IR operations are stubs in non-primary backends | Low | Use x86_64 Linux as primary target |

---

## 10. References

- **DO-178C**: Software Considerations in Airborne Systems and Equipment Certification
- **DO-331**: Model-Based Development and Verification
- **DO-332**: Object-Oriented Technology and Related Techniques
- **DO-333**: Formal Methods Supplement to DO-178C and DO-278A
- **SPEC.md**: Complete Lyx Language Specification
- **ebnf.md**: Lyx Grammar (v0.2.0+)
- **CLAUDE.md**: Compiler development guide (Arbeitsregeln, Nachweis vor dem PR)
- **README.md**: Selbstbau und Fixpunkt (`make bootstrap`, `make singularity`)
- **BOOTSTRAP.md**: Herkunft des Seeds und die Bootstrap-Kette

<!-- #2957: Hier standen `AGENTS.md` und `selfhosted.md`. Beide Dateien gibt es
     nicht und gab es in diesem Baum nie; von zwei geprueften Verweisen waren
     zwei tot (der zweite Fall nach #2937). `tests/doku_verweise_test.sh`
     prueft seither alle in `*.md` genannten Dateinamen -- vor dieser Korrektur
     war er rot, sonst waere er blind. -->
