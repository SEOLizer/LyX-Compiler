# Lyx Compiler User Guide

## Document Information

| Field | Value |
|-------|-------|
| **Document** | USER-GUIDE-001 |
| **Version** | 0.7.0-aerospace |
| **Date** | 2026-04-03 |
| **Status** | historisch -- Momentaufnahme, siehe Hinweis unter dieser Tabelle |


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

## 1. Getting Started

### 1.1 Installation

```bash
# Clone the repository
git clone <repository-url>
cd lyx-lang

# Build the compiler
cd compiler && make build
cd ..

# Verify installation
./lyxc --version
```

### 1.2 Your First Program

Create a file `hello.lyx`:

```lyx
fn main(): int64 {
  PrintLn("Hello, Lyx!");
  return 0;
}
```

Compile and run:

```bash
./lyxc hello.lyx -o hello
./hello
```

Output:
```
Hello, Lyx!
```

### 1.3 Cross-Compilation

```bash
# Linux x86_64 (default on Linux)
./lyxc hello.lyx -o hello --target=linux

# Windows x64
./lyxc hello.lyx -o hello.exe --target=win64

# ARM64 Linux (Raspberry Pi, cloud servers)
./lyxc hello.lyx -o hello --target=arm64

# macOS Intel
./lyxc hello.lyx -o hello --target=macosx64

# macOS Apple Silicon
./lyxc hello.lyx -o hello --target=macos-arm64

# ESP32 microcontroller
./lyxc hello.lyx -o hello.elf --target=esp32

# RISC-V RV64GC
./lyxc hello.lyx -o hello.elf --target=riscv
```

### 1.4 Project Files (`*.lpf`)

Once a program needs more than a switch or two, put the build into a project
file and compile it with `lyxc project.lpf`:

```toml
[projekt]
quelle  = "apps/vcldemo.lyx"      # the .lyx to compile (required)
ziel    = "lyxos"                 # like --target=
ausgabe = "build/vcldemo.lbf"     # like -o

[include]
pfade = [".", "platform/lyxos"]   # like -I, in order

[schalter]
liste = ["--emit=lbf", "-O2"]     # written exactly as on the command line

[pakete]
vega = "0.3.1"                    # fetched from the LPM cache via `lpm resolve`
```

```bash
# Instead of:
./lyxc apps/vcldemo.lyx --target=lyxos -I . -I platform/lyxos \
       --emit=lbf -O2 -o build/vcldemo.lbf

# Just:
./lyxc vcldemo.lpf
```

Two things worth knowing before you rely on it:

- **The command line wins.** `./lyxc vcldemo.lpf --target=linux` compiles the
  same project for another target without touching the file — handy for a quick
  counter-check.
- **Relative paths are relative to the `.lpf`**, not to your shell. The same
  project file therefore builds the same thing no matter where you invoke it
  from.

German and English keys are interchangeable (`quelle`/`source`, `ziel`/`target`,
`ausgabe`/`output`, `pfade`/`paths`, `liste`/`flags`, `[pakete]`/`[packages]`).
A misspelled section or key is reported rather than ignored — a silent
`[incldue]` would swallow every path in it and turn up much later as a missing
module.

---

## 2. Language Basics

### 2.1 Variables

```lyx
fn main(): int64 {
  var mutable: int64 := 10;    // Can be changed
  let immutable: int64 := 20;   // Cannot be changed
  co runtime_const: int64 := 30; // Runtime constant
  con compile_const: int64 := 40; // Compile-time constant

  mutable := mutable + 1;       // OK
  // immutable := 0;            // Error: immutable

  return mutable + immutable;
}
```

### 2.2 Functions

```lyx
fn add(a: int64, b: int64): int64 {
  return a + b;
}

fn greet(name: pchar) {
  PrintLn("Hello, ", name, "!");
}

fn main(): int64 {
  var result: int64 := add(3, 4);
  PrintLn(result);  // 7
  greet("World");
  return 0;
}
```

### 2.3 Control Flow

```lyx
fn main(): int64 {
  var x: int64 := 42;

  // If/else
  if (x > 10) {
    PrintLn("greater");
  } else {
    PrintLn("smaller");
  }

  // While loop
  var i: int64 := 0;
  while (i < 5) {
    PrintLn(i);
    i := i + 1;
  }

  // Switch
  switch (x % 3) {
    case 0: PrintLn("divisible by 3");
    case 1: PrintLn("remainder 1");
    default: PrintLn("other");
  }

  return 0;
}
```

### 2.4 Arrays

```lyx
fn main(): int64 {
  // Dynamic array
  var arr: array := [10, 20, 30];

  PrintLn(len(arr));   // 3
  PrintLn(arr[0]);     // 10

  push(arr, 40);
  PrintLn(len(arr));   // 4

  var last: int64 := pop(arr);
  PrintLn(last);       // 40

  free(arr);
  return 0;
}
```

### 2.5 Structs

```lyx
type Point = struct {
  x: int64;
  y: int64;

  fn distance(): f64 {
    return sqrt64(self.x * self.x + self.y * self.y);
  }
};

fn main(): int64 {
  var p: Point := Point { x: 3, y: 4 };
  PrintLn(p.x);      // 3
  PrintLn(p.y);      // 4
  return 0;
}
```

### 2.6 Classes (OOP)

```lyx
type Shape = class {
  virtual fn area(): f64 { return 0.0; }
};

type Circle = class extends Shape {
  radius: f64;

  override fn area(): f64 {
    return 3.14159 * self.radius * self.radius;
  }

  fn Create(r: f64) {
    self.radius := r;
  }
};

fn main(): int64 {
  var c: Circle := new Circle(5.0);
  // c.area() → 78.53975
  dispose c;
  return 0;
}
```

---

## 3. Standard Library

### 3.1 Using Modules

```lyx
// Einzelne Imports (klassisch)
import std.math;
import std.string;

// Oder mehrere Module in einer Zeile
import std.math, std.string, std.os;

fn main(): int64 {
  var abs_val: int64 := Abs64(-42);
  PrintLn(abs_val);  // 42

  var pid: int64 := get_pid();
  PrintLn(pid);

  return 0;
}
```

### 3.2 Logging

```lyx
import std.log;

fn main(): int64 {
  log_app_start("MyApp");
  log_info("Application started");
  log_debug("Debug information");
  log_warn("Warning message");
  log_error("Error occurred");
  log_app_end(0);
  return 0;
}
```

### 3.3 Network

```lyx
import std.net.http;

fn main(): int64 {
  var resp: HTTPResponse := HTTPGet("example.com", "/");
  Print(resp.bodyPtr);
  HTTPResponseFree(resp);
  return 0;
}
```

### 3.4 Tabellen lesen und schreiben (std.csv)

```lyx
import std.csv;

fn main(): int64 {
  // Leerraum getrennt, "?" steht fuer einen fehlenden Wert
  var t: int64 := CsvOpenWhitespace("auto-mpg.data"c, false);
  if (t == 0) { PrintInt(CsvError()); return 1; }
  var ok: bool := CsvSetMissing(t, "?"c);

  // Spalten 0..6 als f64-Matrix; Zeilen mit Luecken werden GEZAEHLT,
  // nicht stillschweigend mit 0 gefuellt
  var cols: int64 := alloc(7 * 8);
  var i: int64 := 0;
  while (i < 7) { poke64(cols + i * 8, i); i := i + 1; }
  var brauchbar: int64 := CsvUsableRowCount(t, cols, 7);
  var M: int64 := alloc(brauchbar * 7 * 8);
  var weg: int64 := alloc(8);
  var n: int64 := CsvToMatrixSkip(t, cols, 7, M, brauchbar, weg);
  PrintInt(n);              // gelesene Zeilen
  PrintInt(peek64(weg));    // uebersprungene Zeilen
  CsvFree(t);
  return 0;
}
```

`CsvToMatrix` (ohne `Skip`) scheitert an einer Luecke, statt sie mit 0 zu
fuellen. Zum Schreiben: `CsvWriterNew`, `CsvWriteField`/`CsvWriteFloat`,
`CsvEndRow`, `CsvWriterSave` — Anfuehrungszeichen setzt der Schreiber selbst,
sobald das Feld sie braucht.

### 3.5 Neuronale Netze (std.nn)

```lyx
import std.nn;
import std.nn_io;

fn main(): int64 {
  var net: int64 := NnNew(6, 3);          // 6 Eingaenge, Platz fuer 3 Schichten
  NnSeed(net, 4711);                      // reproduzierbare Anfangsgewichte
  var ok: bool := NnAddDense(net, 16, NN_ACT_TANH);
  ok := NnAddDense(net, 8, NN_ACT_TANH);
  ok := NnAddDense(net, 1, NN_ACT_LINEAR);
  ok := NnInitXavier(net);
  ok := NnSetLoss(net, NN_LOSS_MSE);      // prueft die Ausgabeaktivierung mit
  ok := NnSetOptimizer(net, NN_OPT_ADAM);
  NnSetLearningRate(net, 0.01);
  ok := NnSetWeightDecay(net, 0.0005);
  ok := NnSetGradClip(net, 5.0);
  ok := NnSetDropout(net, 0, 0.1);        // nur verdeckte Schichten
  ok := NnSetLrSchedule(net, NN_LR_COSINE, 0.001, 300.0);

  // X ist n x 6, Y ist n x 1, beide zeilenweise
  var bestVal: f64 := NnTrainEarlyStop(net, X, Y, nTrain,
                                       Xval, Yval, nVal, 16, 300, 25);

  NnSetTraining(net, false);               // ohne Dropout vorhersagen
  var o: int64 := NnForward(net, Xtest);
  PrintFloat(NnOutputAt(net, 0));

  var bytes: int64 := NnIoSaveFile(net, "netz.lyxnn"c, true);
  NnFree(net);
  return 0;
}
```

Drei Punkte, die man sonst teuer lernt:

* **Trainings- und Inferenzmodus trennen.** Dropout wirkt nur im Training;
  ohne `NnSetTraining(net, false)` antwortet das Netz auf dieselbe Eingabe
  zweimal verschieden, ohne dass ein Fehler gemeldet wird.
* **Skalieren mit den Kennwerten des Trainingsteils.** `NnDataFitStandard`
  auf den Trainingszeilen, `NnDataApplyStandard` dann auf alle — wer den
  Testteil mit seinen eigenen Kennwerten skaliert, misst sich zu gut.
* **Den Optimiererzustand mitsichern** (`withOpt = true`), wenn das Training
  fortgesetzt werden soll; sonst laeuft es nach dem Laden anders weiter.

Vollstaendiges Probetraining mit Kennzahlen, Abbruchkriterium und
Modellsicherung: `examples/ml/nn_auto_mpg.lyx`. Ablage in einer Datenbank
statt in einer Datei: `std.nn_store` (SQLite) und `std.nn_store_pg`
(PostgreSQL).

---

## 4. Safety Features

### 4.1 MC/DC structure analysis

```bash
# Count decisions and conditions, report the minimum number of test cases
./lyxc program.lyx -o program --mcdc-struktur

# Same, with the per-decision listing (--mcdc is an alias of --mcdc-struktur)
./lyxc program.lyx -o program --mcdc-struktur --mcdc-report
```

**What this is, and what it is not (#2917).** The switch performs a *static*
analysis at compile time: it counts decisions and their conditions and derives
the lower bound `n + 1` for the number of test cases. Nothing is instrumented,
nothing is recorded at run time, and the report cannot name an uncovered
condition pair — there is no measurement to name it from.

MC/DC as required by DO-178C for DAL A is the coverage *achieved* by the
requirements-based tests on the target code, plus an analysis of the code left
uncovered. The number produced here is the bookkeeping for that activity, not
the evidence for it. Run-time coverage is tracked separately and does not exist
yet.

### 4.2 Static Analysis

```bash
# Run all 7 analysis passes
./lyxc program.lyx -o program --static-analysis
```

### 4.3 ESP32 Safety

```lyx
fn main(): int64 {
  // Initialize watchdog (5 second timeout)
  watchdog_init(5000);

  // Configure brownout detection (2.8V)
  brownout_config(2800);

  // Main loop
  var i: int64 := 0;
  while (i < 1000) {
    watchdog_feed();  // Feed watchdog
    i := i + 1;
  }

  // Check stack canary
  if (stack_canary_check() != 0) {
    PrintLn("Stack overflow detected!");
    return 1;
  }

  return 0;
}
```

### 4.4 RISC-V Safety

```lyx
fn main(): int64 {
  // Configure PMP region 0: flash memory (read-only, executable)
  pmp_config(0, 0x40000000, 0x1000000, PMP_CFG_R or PMP_CFG_X or PMP_CFG_A_NAPOT);

  // Configure PMP region 1: stack (read-write, no execute)
  pmp_config(1, 0x80000000, 0x10000, PMP_CFG_R or PMP_CFG_W or PMP_CFG_A_NAPOT);

  // Lock regions
  pmp_lock(0);
  pmp_lock(1);

  // Memory barrier
  fence();

  return 0;
}
```

---

## 5. Advanced Topics

### 5.1 Generics

```lyx
fn max[T](a: T, b: T): T {
  if (a > b) { return a; }
  return b;
}

fn main(): int64 {
  var x: int64 := max(10, 20);  // 20
  return x;
}
```

### 5.2 Pattern Matching

```lyx
fn describe(n: int64): int64 {
  match (n) {
    case 0 => { PrintLn("zero"); return 0; }
    case 1 | 2 => { PrintLn("small"); return 1; }
    case 3 | 4 | 5 => { PrintLn("medium"); return 2; }
    default => { PrintLn("large"); return 3; }
  }
}
```

### 5.3 Exception Handling

```lyx
fn risky() {
  throw;  // Throw exception
}

fn main(): int64 {
  try {
    risky();
  } catch {
    PrintLn("Caught exception");
  }
  return 0;
}
```

### 5.4 Pipe Operator

```lyx
fn double(x: int64): int64 { return x * 2; }
fn addOne(x: int64): int64 { return x + 1; }

fn main(): int64 {
  var result: int64 := 5 |> double() |> addOne();
  PrintLn(result);  // 11
  return 0;
}
```

---

## 6. Troubleshooting

### 6.1 Common Errors

| Error | Cause | Solution |
|-------|-------|----------|
| `undefined identifier` | Missing import or typo | Check import statements and spelling |
| `type mismatch` | Incompatible types | Use `as` for explicit casting |
| `stack overflow` | Deep recursion | Increase stack size or use iteration |
| `segmentation fault` | Null pointer or bounds error | Use `--static-analysis` to detect |

### 6.2 Debugging

```bash
# Enable linter warnings
./lyxc program.lyx --lint

# Disassemble the generated x86-64 code (to <output>.asm)
./lyxc program.lyx --emit-asm

# Same, to standard output; with --asm-listing also the source lines
./lyxc program.lyx --dump-asm

# Show relocations and symbols
./lyxc program.lyx --dump-relocs

# Trace import resolution
./lyxc program.lyx --trace-imports

# Run static analysis
./lyxc program.lyx --static-analysis
```

---

## 7. References

- **COMPILER_MANUAL.md**: Complete compiler documentation
- **SPEC.md**: Full language specification
- **ebnf.md**: Grammar definition
- **README.md**: Project overview
- **DO-178C-Einordnung und offener Stand**: der Hinweis im Kopf dieses Dokuments; die Arbeitspakete dazu sind die Issues #2912-#2929 und #2921. (Hier stand ein Verweis auf eine Datei, die es nie gegeben hat -- #2937.)
