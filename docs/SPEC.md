# Projekt Lyx

Perfekt: **x86_64 Linux als v1-Ziel** ist genau die richtige Wahl, *wenn* du es später erweiterbar halten willst. Der Trick ist, von Anfang an eine **saubere Trennung** zu machen: Frontend (Lexer/Parser/Semantik) unabhängig vom Backend, und im Backend nochmal trennen zwischen **ISA (x86_64)** und **Objektformat (ELF64)**.

So bekommst du „heute ELF/x86_64“, „morgen ARM64/Mach-O“ ohne alles neu zu schreiben.

---

## Architektur, die wirklich erweiterbar ist

### Schichten (bewährt)

1. **Frontend**
- Lexer
- Parser → AST
- Semantik (Scopes, Typen)
1. **Middle-End**
- AST → **IR** (eigene kleine Zwischenrepräsentation, nicht „Pascal als Zwischenlösung“)
- Simple Optimierungen (optional)
1. **Backend**
- IR → **Machine IR / Assembler-ähnlich** (Instruktionen + Labels)
- **Target**: x86_64 (Instruktions-Encoding, Register, Calling Convention)
- **Object/Exe writer**: ELF64 (Header/Segments)

Wichtig: Das IR ist *dein* Stabilitätsanker. Wenn du zu früh “AST direkt nach x86 bytes” machst, wird jede Sprachänderung zur OP am offenen Herzen.

---

## Minimaler Step 1, der “echt” ist: ELF64 + Syscalls

### Ziel für v0.0.1

Lyx kann genau das:

```
PrintLn(1 + 2*3);
exit(0);
```

Und du erzeugst ein **statisch laufendes ELF64** ohne libc:

- `sys_write(1, buf, len)`
- `sys_exit(code)`

Damit umgehst du am Anfang:

- C-ABI
- Linker-Kopfschmerz
- externe Dependencies

Später kannst du immer noch auf SysV ABI + libc umsteigen oder optional dynamisch linken.

---

## Erweiterbarkeit: Welche “Contracts” du definierst

### 1) IR-Contract (targetunabhängig)

Ein IR, das du später in jedes Target übersetzen kannst, z.B.:

- `ConstInt`
- `Add/Sub/Mul/Div`
- `Call BuiltinPrintInt`
- `Exit`
- später: `Load/Store`, `Br`, `Cmp`, `Phi` (wenn du SSA willst)

Du musst nicht gleich SSA machen. Ein *3-Address-Code* reicht erstmal.

**IR-Optimierungen** (v0.5.0) -- laufen auf den IR-Zielen (arm64, riscv64, lyxos, ...), NICHT auf x86-64: dort erzeugt der Codegen direkt aus dem AST und erreicht Stage 6 nie (#3144); `--dump-ir=nach` zeigt den optimierten Stand, `--dump-cfg` dessen Grundbloecke, Kanten, Dominatoren und natuerliche Schleifen (#3152):

- Constant Folding: Compile-time Auswertung von Konstantenausdrücken
- Sparse Conditional Constant Propagation (SCCP, #3153): einmal je Funktion vor den uebrigen Passen, auf dem CFG aus #3152. Konstanten laufen ueber einfache Variablen (`STORE_LOCAL`/`LOAD_LOCAL`) und ueber Bloecke; eine feststehende Bedingung macht einen Nachfolger unerreichbar. Danach raeumt die Kontrollflussbereinigung auf (toter Zweig samt Marken, Sprung auf den naechsten Befehl, Sprung ueber einen leeren Block, Marke ohne Sprung) -- nur in Funktionen, in denen SCCP einen Zweig entschieden hat. Auf den 32-Bit-Zielen arm-cm und xtensa bleibt SCCP aus (das Erzeugnis rechnet dort in 32 Bit, der Optimierer in 64). Parameter, `@volatile`, Adressen und Aufrufergebnisse sind unbekannt; Division durch 0 und `MIN / -1` werden nicht gefaltet. Quelle: `src/ir_sccp.lyx`
- Dead Code Elimination: Entfernung von unbenutztem Code, auch nie gelesener Variablen (nur deklarierte Variablen, nicht Argumentbloecke; #3145)
- Common Subexpression Elimination (CSE): lokale Wertnummerierung je erweitertem Grundblock; die spaetere Berechnung wird zur Kopie der frueheren (#3144). Ueber Bloecke hinweg arbeitet der GVN-Pass (#3426, `src/ir_gvn.lyx`)
- Wertnummerierung ueber Grundbloecke (GVN, #3426): wandert den Dominatorbaum ab. Ein Ausdruck, den ein dominierender Block schon berechnet hat, wird zur Kopie; ebenso ein Lesezugriff `LOAD_FIELD`, `LOAD_IDX` oder `LOAD_GLOBAL`, solange kein Schreibzugriff, Aufruf oder Zusammenfluss dazwischen liegt. Jeder Wert kennt mehrere Variablen, die ihn halten. Ein volatile-Lesezugriff und `peek*` (ein Aufruf) werden nie zusammengelegt. Der Pass laeuft einmal je Funktion und nicht in Funktionen mit asm-Bloecken
- Gleitkomma-Faltung (#3426): `+ - * /`, Negation, Vergleiche, `ITOF` und `FTOI` auf Konstanten. Nicht gefaltet werden NaN im Eingang oder Ergebnis (das Bitmuster haengt am Ziel) und `FTOI` ausserhalb von +-4e18
- Copy Propagation: ein Lesezugriff auf `a` wird auf die Variable `x` umgelenkt, die denselben Wert haelt (`a := x; b := a`); die alte Fassung suchte IRO_MOVE, das ir_lower nie emittiert (#3145)
- Strength Reduction: Multiplikation mit einer Zweierpotenz wird zum Linksschieben
  (`x * 2` → `x << 1`). Die Division wird **nicht** reduziert — Rechtsschieben rundet
  ab, Division trunkiert Richtung Null (#2893)

**Translation Validation** (#3508, `src/ir_tv.lyx`): `--validate-ir` wertet je Pass und Funktion den Befehlsstrom vor und nach dem Pass mit einer ausfuehrbaren IR-Semantik auf denselben Eingaben aus (48 Laeufe: Eckwerte, kleine und zufaellige 64-Bit-Werte) und vergleicht die beobachtbare Wirkung -- Rueckgabewert, Aufrufe, Schreibzugriffe, Abbrueche (Division durch 0, `MIN / -1`, Zugriff auf eine Adresse unter 4096, `panic`, verletzte Zusicherung; Festlegung aus 20.3). Ein Gegenbeispiel nennt Pass, Funktion, Eingaben und das erste abweichende Ereignis und beendet `lyxc` mit Exit 66. Das ist eine **Stichprobe**. Fuer reine, schleifenfreie Funktionen entscheidet danach `src/ir_tv_entscheid.lyx` ueber alle Eingaben (#4031); der Bericht zaehlt sie als "davon bewiesen" oder "nicht entschieden". Bei Builtin-Aufrufen vergleicht der Pruefer Id, Reihenfolge und Argumente (#3875). Kennt er die Argumentzahl eines Aufrufs nicht, ist die Funktion "nicht geprueft". Nicht modellierte Opcodes (`irAsm`, SIMD-Vergleiche) machen den Vergleich ebenfalls zu "nicht geprueft" und werden je Opcode gezaehlt. Auf x86-64 prueft der Schalter die IR, die die IR-Ziele bekaemen, nicht das x86-Erzeugnis.

**Selbstvalidierung auf arm64** (#4031): `lyxc --std-path=. --validate-ir -O2 --target=arm64 src/lyxc.lyx -o v` lief mit dem Stand `89c8af673` (1.3.14B) zu Ende: rc 0, 0 Gegenbeispiele, 0 nicht modellierte Opcodes; rund 10 min CPU-Zeit, Speicherspitze 4,0 GB (RSS). Je Pass bleiben Funktionen an der Schrittgrenze ungeprueft (Stage 6 gesamt: 38 von 4068 wirksamen). Die meiste Zeit braucht der Entscheider (`TvBeweis._loese`, rund die Haelfte der Stichproben in `perf`).

### 2) Target-Contract (ISA)

Ein Interface wie:

- `emitMovRegImm(reg, imm)`
- `emitSyscall(num, rdi, rsi, rdx)`
- `emitLabel(name)`
- `emitJmp(label)`

Intern kann x86_64 diese Dinger dann zu Bytes encoden.

### 3) Output-Contract (ELF64 Writer)

Der ELF-Writer bekommt:

- finalen Code-Blob
- Data-Blob
- Entry-Offset
- Segment-Flags

und schreibt daraus eine Datei.

---

## Konkrete Projektstruktur (FPC)

```
lyxc/
  lyxc.lpr

  frontend/
    lexer.pas
    parser.pas
    ast.pas
    sema.pas
  ir/
    ir.pas
    lower_ast_to_ir.pas
    ir_optimize.pas          IR optimizations (Constant Folding, CSE, DCE, etc.)
  backend/
    backend_intf.pas        (Interfaces)
    x86_64/
      x86_64_emit.pas       (Instr -> Bytes)
      x86_64_sysv.pas       (später: Calling Convention)
    elf/
      elf64_writer.pas
  util/
    diag.pas                (Fehler, Spans)
    bytes.pas               (ByteBuffer)
```

Das ist klein genug zum Bauen, aber nicht so klein, dass du dich später hasst.

---

## Was du **genau** in Step 1 implementierst

### A) ByteBuffer (Grundlage)

- `WriteU8/U16/U32/U64LE`
- `WriteBytes`
- `PatchU32LE(offset, value)` (für Backpatching)

### B) x86_64-Minimum-Encoder

Du brauchst für Syscall-only “Hello/PrintInt” am Anfang überraschend wenig:

- `mov rax, imm64`
- `mov rdi, imm64`
- `mov rsi, imm64`
- `mov rdx, imm64`
- `syscall`
- `ret` (optional, wenn du Funktionen später hast)

Für `PrintInt` brauchst du zusätzlich eine Routine `itoa` oder erstmal **nur Stringliteral printen** (noch einfacher). Der *realistische* Minimalstart ist:

```
PrintStr("hi\n");
exit(0);
```

Dann musst du noch keine Integer-Formatierung bauen. **Das ist kein Ausweichen**, das ist ein sinnvoller Bootstrap.

### C) ELF64 Writer als “Single PT_LOAD”

Für v0:

- 1 Load-Segment (RX) und Data direkt dahinter (oder zweites Segment R)
- Entry = Start des Codes
- Alignments sauber (0x1000 Pagesize)

Später kannst du das in zwei Segmente splitten (RX / RW).

---

## Roadmap, die nicht eskaliert

### v0.0.1

- `PrintStr("...")`, `exit(n)`
- ELF64 läuft

### v0.0.2

- Integer-Ausdrücke + `PrintInt(expr)`
- Minimal-itoa in mitgeliefertem Code (Runtime-Snippet, aber in dein Binary eingebettet)

### v0.1.2

- `let`, `if`, `while`
- Stackframe (RBP/RSP), einfache Registerstrategie

### v0.1.3

- ✅ Float-Literale (`f32`, `f64`)
- ✅ Array-Literale: `[1, 2, 3]`
- ✅ Array-Indexing: `arr[i]`
- ✅ Array-Zuweisung: `arr[i] := value`

### v0.1.4 ✅ ABGESCHLOSSEN

- ✅ **Module System**: Vollständige Import/Export Funktionalität
- ✅ **Cross-Unit Symbol Resolution**: TSema.AnalyzeWithUnits() Integration
- ✅ **Standard Library**: std/math.lyx mit pub fn Abs64, Min64, Max64, TimesTwo
- ✅ **Parser Robustheit**: While/If-Statements, Unary-Expressions, Function-Context
- ✅ **Dynamic ELF**: SO-Library Integration, PLT/GOT Mechanik für externe Symbole
- ✅ **Extern Declarations**: `extern fn` mit Varargs (`...`) Support
- ✅ **Dynamic Linker**: `/lib64/ld-linux-x86-64.so.2` Integration
- ✅ **Relocation Support**: .rela.plt, R_X86_64_JUMP_SLOT Tables
- ✅ **Smart ELF Selection**: Automatische Static/Dynamic ELF Auswahl

**Status**: Compiler ist vollständig produktiv für Multi-Module Projekte
**Bekanntes Issue**: Cross-Unit Function Call Backend-Bug (Linking OK, Execution NOK)

### v0.1.5 ✅ ABGESCHLOSSEN — "Control Flow & Integer Widths"

- ✅ **Cross-Unit Function Call Bug**: Backend IsExternalSymbol() Überprüfung und PLT/GOT‑Erfassung für fehlende Symbole implementiert (Emitter sammelt externe Symbole via AddExternalSymbol).
- ✅ **For-Loop IR Lowering**: IR‑Lowering für `for i := A to B do` / `downto` implementiert (Labels, Vergleich, Inkrement/Decrement, Break/Continue‑Support).
- ✅ **Integer Width Backend**: Unterstützung für Narrow/Wide Integer (int8/int16/uint32 etc.) in IR und Emit‑Pfad; Trunc/SExt/ZExt‑Emissionen vorhanden.
- ✅ **Verschachtelte Unary‑Ops**: Parser und konstante Faltung für verschachtelte Präfix‑Operatoren (`--x`, `!!y`, `!-x`) implementiert.
- ✅ **Emitter: Handler‑Patching (RIP‑rel LEA)**: Exception‑Handler‑Patching über `lea reg, [rip+disp32]` statt movabs implementiert. Patch‑Passage berechnet disp32 = dataVA - instrVA und benutzt PatchU32LE — behebt Relocation/ASLR/Relok‑Probleme.

**Status**: Vollständig implementiert und getestet. Verbleibende Kleinigkeiten in den Diagnosen sind nicht funktionskritisch.


### v0.1.6 ✅ ABGESCHLOSSEN — "OOP-light"

- ✅ **Struct Literals**: `TypeName { field: value, ... }` Syntax für direkte Struct-Initialisierung
- ✅ **Instance Methods mit `self`**: Methoden in Structs erhalten impliziten `self`-Parameter (Pointer auf Instanz)
- ✅ **Static Methods**: `static fn` Keyword für Methoden ohne `self`-Parameter
- ✅ **`Self` Return Type**: `Self` als Rückgabetyp in Methoden resolves zum umschließenden Struct-Typ
- ✅ **Index Assignment**: `arr[idx] := value` Syntax mit `TAstIndexAssign` AST-Knoten
- ✅ **Bugfix**: Uninitialisierte Variable `s` in `CheckExpr` (sema.pas) behoben — verursachte zufälliges Verhalten bei Method Calls

**Neue Syntax-Elemente**:

```lyx
// Struct Literal
var p: Point := Point { x: 10, y: 20 };

// Instance Method (implizites self)
type Counter = struct {
  count: int64;
  fn get(): int64 { return self.count; }
  fn inc() { self.count := self.count + 1; }
};

// Static Method (kein self)
type Math = struct {
  static fn add(a: int64, b: int64): int64 { return a + b; }
};

// Aufruf
var result: int64 := Math.add(10, 32);  // Static: TypeName.method()
var c: Counter := 0;
c.count := 5;
var v: int64 := c.get();                // Instance: instance.method()
```

**Method Mangling**: `_L_<Struct>_<Method>` (z.B. `_L_Counter_get`)

**Bekannte Einschränkung**: Struct Return-by-Value nicht vollständig unterstützt (Stack Lifetime Issue).

### v0.1.7 ✅ ABGESCHLOSSEN — "OOP Full & Globals"

- ✅ **Classes mit Vererbung**: `class extends BaseClass` Syntax für OOP mit Single Inheritance
- ✅ **Heap-Allokation**: `new ClassName()` allokiert Klasseninstanzen auf dem Heap
- ✅ **Konstruktoren mit Argumenten**: `new ClassName(args)` ruft `Create`-Methode auf
- ✅ **Destruktoren**: `dispose expr` ruft `Destroy()` auf und gibt Speicher frei; ist `Destroy` `virtual`, bestimmt die Laufzeitklasse die Fassung (#4069), sonst der statische Typ
  (nach 1.3.5G #3203, erweitert #3387): ein Objekt einer Klasse (Bezeichner, Cast, Feld `dispose self.next`,
  Index `dispose liste[i]`, Aufruf `dispose Hole()`) geht in eine Freiliste seiner Groessenklasse; `new` holt es
  dort wieder heraus, GENULLT. Auf x86-64 sind das 16..512 Byte genau, darueber die Zweierpotenzen bis 1 MiB
  (`new` rundet dort auf); auf den IR-Zielen (arm64, riscv64, lyxos, wasm32) gibt es jede Groesse bis zur
  Arena-Grenze. Kein Objekt ueber den Binop-Ausdruck (Ergebnistyp eines ueberladenen Operators ist nicht
  sicher bestimmbar), und kein Wert-Struct.
  **Voraussetzung**: die STATISCHE Klasse des Operanden ist die echte Klasse des Objekts oder eine ihrer
  Basisklassen. Ein Downcast auf eine GROESSERE Klasse als das echte Objekt (`x as Gross`, obwohl `x` ein
  `Klein` ist) wuerde den Block in die falsche Groessenklasse legen -- ein spaeteres `new Gross` bekaeme zu
  wenig Speicher. Objekte ohne virtuelle Methode tragen keine Typkennung; seit #3419 kommt deshalb ein
  Operand in KEINE Freiliste, wenn er selbst ein solcher Cast ist oder sein Name im Rumpf je den Wert eines
  solchen Casts bekommt (`var g: Gross := b as Gross;`, `g := b as Gross;`). Nicht erfasst: der Cast ueber
  Feld, Aufruf oder Parameter hinweg (dort fehlt eine Groessenkennung im Block).
  `dispose` auf einem lokalen Array (`[N]T`, `array<T>`) gibt den Block per munmap frei (nicht auf win64)
  und setzt die Variable auf 0; `dispose self.items` gibt auch den Block eines Array-FELDES frei (das Feld
  selbst wird nicht genullt). Auf den IR-Zielen gilt dasselbe (seit #3419; i386/arm32 kennen den Opcode nicht: dort gibt das Wachsen eines `push`-Arrays den alten Block nicht frei, #3430 -- Grenze, bis IRO_FREE dort umgesetzt ist).
  `sizeof(T)` folgt dem Layout des Ziels: fuer einen Struct MIT Methode meldet x86-64 16 (VMT-Zeiger auf Offset 0, #3219), die IR-Ziele 8. `[N][M]S` (Struct-Elemente) uebersetzen seit #3530 auch die IR-Ziele (arm64, riscv64) fuer lokale und globale Variablen; bis dahin wiesen sie es ab (#3383, #3433).
  Ein Heap-Array (`[N]T` ab 2 KiB, `array<T>` ohne Startwert, `new T[n]` und -- auf den IR-Zielen -- ein
  Array-Literal als Startwert), das den Rahmen nicht verlaesst (nur `v[i]`, `len(v)`, `push(v, x)`,
  `pop(v)`, `dispose v`), wird auch ohne `dispose` am Ende seines Blocks zurueckgegeben (x86-64 und IR-Ziele:
  Blockende, return, break/continue und ein Wurf aus einer tieferen Funktion). Ein Array-Literal ohne
  Flucht liegt auf x86-64 an fester Stelle im Rahmen statt auf dem wachsenden Stapel (#3419).
  Die Elementobjekte eines `[N]Klasse` sind seit #3419 auf allen Zielen frische, genullte Objekte ohne
  Create (die IR-Ziele liessen die Slots bis dahin null). Sie gehen mit dem Array zurueck, wenn der Rumpf
  jedes Element nur als Basis eines Feldzugriffs benutzt (`a[i].f`); sonst (`a[i] := o`, `a[i]` als Wert
  oder Methodenempfaenger) bleiben sie stehen und lassen sich einzeln mit `dispose a[i]` abgeben.
  Nicht freigegeben: Aufrufergebnisse ohne ausdrueckliches `dispose` (wem der Block gehoert, ist nicht zu
  sehen), `dispose` auf einen Binop-Ausdruck, Array-Felder fester Groesse.
- ✅ **super-Keyword**: `super.method()` für Aufruf von Basisklassenmethoden
- ✅ **Globale Variablen**: `var`/`let` auf Top-Level mit Data-Segment-Speicherung
- ✅ **Random Builtins**: `Random()` und `RandomSeed()` für Pseudo-Zufallszahlen (LCG)
- ✅ **Null-Safety Phase 1**: `?` Nullable Types, `??` Null-Coalesce Operator, `?.` Safe Call
- ✅ **Pipe-Operator**: `|>` für Funktionsverkettung mit Datenfluss von links nach rechts

**Neue Syntax-Elemente**:

```lyx
// Globale Variable
var globalCounter: int64 := 0;

// Klasse mit Vererbung
type Animal = class {
  name: pchar;
  fn speak() { PrintLn("Some sound"); }
};

type Dog = class extends Animal {
  breed: pchar;
  
  fn speak() {
    PrintLn("Woof!");
  }
  
  fn Create(n: pchar, b: pchar) {
    self.name := n;
    self.breed := b;
  }
  
  fn Destroy() {
    PrintLn("Dog destroyed");
  }
};

fn main(): int64 {
  var d: Dog := new Dog("Buddy", "Labrador");
  d.speak();              // "Woof!"
  dispose d;
  
  RandomSeed(42);
  PrintLn(Random());     // Pseudo-Zufallszahl
  return 0;
}
```

**IR-Erweiterungen**:
- `irLoadGlobal`/`irStoreGlobal` für globale Variablen
- `irAlloc`/`irFree` für Heap-Speicher

**Backend-Erweiterungen**:
- RIP-relative Adressierung für globale Variablen
- `mmap`/`munmap` syscalls für Heap
- LCG-Implementierung für Random

**Pipe-Operator Beispiel**:
```lyx
fn double(x: int64): int64 { return x * 2; }
fn addOne(x: int64): int64 { return x + 1; }

fn main(): int64 {
  var result: int64 := 5 |> double() |> addOne();
  // Äquivalent zu: addOne(double(5)) = 11
  PrintLn(result);
  return 0;
}
```

### v0.2.2 ✅ ABGESCHLOSSEN — "SIMD / ParallelArray"

- ✅ **ParallelArray-Typ**: `parallel Array<T>(size)` – SIMD-optimiertes, heap-allokiertes Array
- ✅ **SIMD-AST-Knoten**: `TAstSIMDNew`, `TAstSIMDBinOp`, `TAstSIMDUnaryOp`, `TAstSIMDIndexAccess`
- ✅ **SIMD-IR-Opcodes**: `irSIMDAdd/Sub/Mul/Div/And/Or/Xor/Neg/Shl/Shr`, Vergleiche, Reduce-Ops
- ✅ **Lexer/Parser**: `parallel Array<T>(size)` Parsing
- ✅ **Sema**: Typprüfung, SIMDKind-Propagierung, Operator-Validierung
- ✅ **IR-Lowering**: Vollständig für alle 4 SIMD-Knotentypen + VarDecl + IndexAssign
- ✅ **Backend**: SSE2/AVX-Emission, Bounds-Checks, Reduce-Ops implementiert

**Status**: Vollständig implementiert und getestet.

---

0.2.0 — "Stabilisierung: Calls, Imports, Relocs"

Ziel: euer aktuelles Known Issue wird endgültig erschlagen, und ihr könnt extern+cross-unit vertrauen.

Deliverables

✅ Fix: Cross-Unit Function Call Bug (IsExternalSymbol / Call-Mode / Reloc)

✅ Einheitlicher “Call Lowering”-Pfad:

call internal

call imported

call extern (libc)

✅ ABI-Testkatalog (klein, aber hart):

6+ Argumente (Register + Stack)

callee-saved Register-Test

Stack alignment Test (z.B. printf/SSE-sensitive call)

✅ Tooling: optional --emit-asm / --dump-relocs (Debuggability)

Nicht reinpacken

for-loops, neue Typen, OOP. Erst Fundament.

0.2.1 — “Integer Widths & Sign/Zero-Extend”

Ziel: int8/uint32/... ohne Backend-Zufall.

Deliverables

✅ IR-Typen für Integerbreiten

✅ Codegen-Regeln:

sign/zero extend an klaren Stellen (load, arithmetic, call args, returns)

✅ Minimale Standard-Builtins/Intrinsics:

as/casts explizit (keine implizite Magie am Anfang)

0.2.2 — “Control Flow Vollständigkeit: for + Lowering”

Ziel: for als reines Sugar über while im IR (kein Extra-Backend).

Deliverables

✅ for i := a to b do → IR: init; cond; body; inc; jmp

✅ Break/continue (optional, wenn ihr eh CFG macht)

✅ Parser-Fixes (Unary nesting --x, !!y) hier ok, weil kaum Backend-Risiko

I/O und Filesystem systematisch (ohne Runtime-Explosion)
0.3.0 — “std.io (Syscalls): fd-basierte I/O”

Ziel: echte Dateiarbeit, aber ohne libc-Abhängigkeit, solange ihr euch das noch nicht 100% traut.

API-Minimum

type fd: int32 (oder int64, aber fd ist logisch int32)

fn open(path: pchar, flags: int32, mode: int32): fd

fn read(fd, buf: *u8, len: int64): int64

fn write(fd, buf: *u8, len: int64): int64

fn close(fd): int32

Fehler: erstmal “negativer Rückgabewert = -errno” oder Result-ähnlich, aber konsistent.

Deliverables

✅ syscall-wrapper layer im Backend/stdlib

✅ PrintStr implementiert über write(1,...) (kein Spezialfall mehr)

0.3.1 — “std.fs Basis: stat, mkdir, unlink, rename”

Ziel: nützliche FS-Operationen, noch ohne Directory Iteration.

stat(path) → Größe/Mode/Type

mkdir, unlink, rename

cwd / chdir optional

0.3.2 — “Directories: dir listing (Linux-first)”

Zwei Wege — ihr wählt einen, aber ich setze Linux-first als robusten Schritt:

Option A (Linux-spezifisch, syscall-only):

getdents64 wrapper

DirIter als low-level iterator (Record + Buffer)

Option B (libc):

opendir/readdir/closedir

nur wenn Gate B wirklich bombenfest ist

Ich würde A zuerst bauen, B später als “portabler layer”.

“OOP” sinnvoll schneiden (erst Wert, dann Kosten)
0.4.0 — “Structs + Methoden (OOP-light, kein virtual)”

Ziel: 80% Strukturgewinn ohne Runtime/Dispatch-Komplexität.

Features

struct / record types (layout-stabil, klarer ABI)

Methoden als Sugar:

fn Vec2.len(self: Vec2): f64

oder self: *Vec2 für mutierende Methoden

Namespacing/impl blocks (Syntaxfrage), aber keine Vererbung

Deliverables

✅ Layout/Alignment Regeln dokumentiert

✅ Field access + address-of + passing by value/ref

✅ Keine Heap-Pflicht

0.4.1 — “Strings & Slices als Standarddatenmodell”

Damit std.io/std.fs nicht ewig “pchar-only” bleibt:

type slice_u8 = {*u8, len:int64}

type string = {pchar, len} (oder alias auf slice_u8)

Basisfunktionen: concat/splice später; erstmal: length, compare, to_cstr (wenn nötig)

### v0.5.0 — "IR Optimizer Pipeline"

- ✅ **Constant Folding**: Compile-time Auswertung von Konstantenausdrücken
- ✅ **Dead Code Elimination**: Entfernung von unbenutztem Code
- ✅ **Common Subexpression Elimination (CSE)**: Erkennung von wiederholten Berechnungen
- ✅ **Copy Propagation**: Ersetzen von Kopien durch ihre Quelle
- ✅ **Strength Reduction**: `x * 2^k` → `x << k`; die Division wird nicht reduziert (#2893)
- ✅ **CLI-Option --no-opt**: Deaktiviert IR-Optimierungen

### v0.5.1 — "VMT (Virtual Method Table)"

- ✅ **Virtual Methods**: `virtual fn` Keyword für virtuelle Methoden mit VMT-Eintrag
- ✅ **Override**: `override fn` Keyword zum Überschreiben virtueller Methoden
- ✅ **VMT Memory Layout**: VMT wird als Daten-Array im .data-Segment gespeichert
- ✅ **VMT Dispatch**: Aufruf virtueller Methoden via LEA + CALL [VMT+offset]
- ✅ **VMT Patching**: Absolute Adressen werden zur Compilezeit in VMT-Einträge geschrieben

**VMT-Syntax:**
```lyx
type TBase = class {
  val: int64;
  
  virtual fn GetValue(): int64 {
    return self.val;
  }
};

type TDerived = class extends TBase {
  extra: int64;
  
  override fn GetValue(): int64 {
    return self.val + self.extra;
  }
};
```

**VMT-Semantik:**
- `virtual` deklariert eine Methode als virtuell. Die Methode erhält einen festen Slot in der VMT der Klasse.
- `override` überschreibt eine virtuelle Methode der Basisklasse. Der Override muss denselben Signatur haben.
- Virtuelle Methodenaufrufe werden zur Laufzeit über die VMT dispatcht: `call [obj + VMT_Offset + methodIndex * 8]`
- Jede Klasse mit virtuellen Methoden hat eine eigene VMT. Abgeleitete Klassen erben die VMT der Basisklasse und fügen neue Einträge hinzu.

**VMT-Speicherlayout:**
```
[TBase]:
  .data:
    _vmt_TBase:
      dq TBase_GetValue_Address

[TDerived]:
  .data:
    _vmt_TDerived:
      dq TDerived_GetValue_Address   ; überschreibt TBase.GetValue
```

**VMT-Aufruf (Pseudocode):**
```asm
; obj ist ein Pointer auf die Klasseninstanz
; VMT-Offset ist固定 (z.B. 0)
lea rax, [obj]           ; obj Pointer holen
mov rax, [rax + 0]       ; VMT-Pointer aus erstem Feld laden
call [rax + methodIndex * 8]  ; virtuelle Methode aufrufen
```

### v0.5.2 — "Abstract Methods"

- **Abstract Methods**: `abstract fn` Keyword für Methoden ohne Implementierung
- **Abstract Class Detection**: Klassen mit abstrakten Methoden können nicht instanziiert werden  
- **Concrete Override**: Konkrete Subklassen müssen alle abstrakten Methoden implementieren

**Abstract-Syntax:**
```lyx
type Animal = class {
  abstract fn Speak(): int64;
};

type Dog = class extends Animal {
  override fn Speak(): int64 { return 1; }
};
```

**Abstract-Semantik:**
- `abstract fn` deklariert eine Methode ohne Body. Die Methode muss von einer konkreten Subklasse überschrieben werden.
- Eine Klasse mit mindestens einer abstrakten Methode ist automatisch **abstrakt**.
- **Fehler**: Versucht man, eine abstrakte Klasse zu instanziieren: `cannot instantiate abstract class: <ClassName>`
- `abstract` impliziert automatisch `virtual`

v1.0: “Stabile Systemsprache”
1.0.0 — “Stabil, testbar, nutzbar”

Definition von v1

Module/Imports stabil (habt ihr)

SysV ABI stabil (ab 0.2.x)

std.io + std.fs Minimum (ab 0.3.x)

Structs + Methoden (ab 0.4.0)

Diagnostics ordentlich (Spans, gute Errors)

Build-Tooling: reproduzierbare Builds, Test-Suite

Wichtig: v1 ist ohne klassische OOP (kein inheritance/virtual), aber “OOP-light” reicht für sehr viel.

v1.x / v2: “Klassische OOP” nur wenn wirklich gewollt

Hier wird’s teuer. Deshalb bewusst als eigener Block:

1.1.0 — “Interfaces / dynamic dispatch (optional)”

interface/trait-artiges Konzept

vtable/itable oder fat pointers

klare ABI-Regeln für dispatch

2.0.0 — “Klassen, Vererbung, Konstruktoren (wenn ihr es wollt)”

Nur falls ihr wirklich “Java/Delphi-like” wollt. Sonst lasst es. Vererbung ist selten die Rendite, die sie verspricht.
---


---

## Module Resolution (v0.1.8+)

Der Compiler löst Imports hierarchisch auf. Die Suchstrategie ermöglicht flexible Projektstrukturen und verhindert Namenskonflikte mit der Standardbibliothek.

### Suchreihenfolge

| Priorität | Suchort | Beschreibung |
|-----------|---------|--------------|
| 1 | Relativ zur importierenden Datei | Lokale Module im selben Verzeichnis |
| 2 | Projekt-Root | Arbeitsverzeichnis, in dem der Compiler aufgerufen wurde |
| 3 | `-I` Include-Pfade | Benutzerdefinierte Pfade via `-I` Flag (in Reihenfolge) |
| 4 | Standardbibliothek | System-Pfad (`./std/`, `../std/` oder `/usr/lib/lyx/std/`) |

### Reservierter `std` Namespace

Imports, die mit `std.` beginnen, sind speziell: Sie überspringen die lokale Auflösung und gehen direkt zur Standardbibliothek. Dies verhindert versehentliches Shadowing von Standard-Modulen:

```lyx
// Lädt immer aus der Standardbibliothek, niemals lokale Dateien
import std.math;
import std.io;
import std.string;

// Mehrere Module in einer Zeile (kommagetrennt, gleichwertig)
import std.math, std.io, std.string;
```

### Include-Pfade (`-I`)

Verwende `-I` um benutzerdefinierte Suchpfade für Module hinzuzufügen:

```bash
# Externen Library-Pfad hinzufügen
./lyxc main.lyx -o main -I /path/to/mylib -I /path/to/otherlib

# Mehrere -I Flags werden in Reihenfolge durchsucht
./lyxc main.lyx -I ./vendor -I ./lib
```

### Import-Auflösung debuggen (`--trace-imports`)

Verwende `--trace-imports` um Probleme bei der Modul-Auflösung zu debuggen:

```bash
./lyxc main.lyx --trace-imports
```

Ausgabe:
```
[TRACE] Resolving 'myhelper'...
[TRACE]   -> Trying: ./myhelper.lyx ... NOT FOUND
[TRACE]   -> Trying: /project/myhelper.lyx ... NOT FOUND
[TRACE]   -> Trying: /usr/lib/lyx/std/myhelper.lyx ... NOT FOUND
[TRACE]   -> Module NOT FOUND in any search path!

[TRACE] Resolving 'std.io'...
[TRACE]   Reserved prefix 'std' detected. Jumping to STD_PATH.
[TRACE]   -> Trying: /usr/lib/lyx/std/io.lyx ... FOUND!
```

### Standardbibliothek-Pfad

Der Compiler sucht die Standardbibliothek in dieser Reihenfolge:

1. `LYX_STD_PATH` Umgebungsvariable
2. Relativ zum Compiler-Binary: `../std/`
3. System-Pfad: `/usr/lib/lyx/std/`
4. Fallback: `./std/`

Überschreiben mit `--std-path`:

```bash
./lyxc main.lyx --std-path=/custom/path/to/std
```

### CLI-Optionen (Module)

| Option | Beschreibung |
|--------|--------------|
| `-I <pfad>` | Include-Pfad für Module hinzufügen (mehrfach verwendbar) |
| `--std-path=PATH` | Pfad zur Standardbibliothek überschreiben |
| `--trace-imports` | Import-Auflösung debuggen |

## Beispiel: Arrays und Float-Literale (v0.1.3)

```lyx
// Float-Konstanten
con PI: f64 := 3.14159;

fn main(): int64 {
  // Array-Literal
  var arr: array := [10, 20, 30];

  // Element lesen
  var first: int64 := arr[0];   // 10

  // Element zuweisen
  arr[0] := 100;                // arr ist jetzt [100, 20, 30]

  // Dynamischer Index
  var i: int64 := 1;
  var second: int64 := arr[i];  // 20

  return 0;
}
```

## Struct-Methoden & `self` (Phase A)

**Motivation:** Daten und Verhalten gehören zusammen, ohne dass zusätzliche Laufzeitkosten entstehen. Lyx ergänzt `struct`-Typen daher um integrierte Methodenblöcke.

### Syntax

```lyx
type Player := struct {
  id: int64;
  health: int64;

  fn take_damage(amount: int64) {
    self.health := self.health - amount;
    if self.health < 0 {
      self.health := 0;
    }
  }

  fn is_alive(): bool {
    return self.health > 0;
  }
};
```

* Felder und Methoden teilen sich den Block. Reihenfolge spielt keine Rolle.
* Methoden verwenden dieselbe Blocksyntax wie freie Funktionen.
* `self` ist als reserviertes Schlüsselwort automatisch verfügbar.

### `self`

* Typ: `*Player` (Pointer auf den umschließenden Struct-Typ).
* Übergabe: als versteckter erster Parameter, ABI-konform in `RDI` (x86_64 SysV).
* Mutierbar: Methoden können Felder direkt verändern (`self.health := …`).

### Dot-Notation & Aufrufauflösung

```
let mut p := Player{ id: 1, health: 42 };
p.take_damage(20);
```

* Der Semantik-Pass prüft zuerst den Typ auf der linken Seite (`Player`).
* Lookup entscheidet zwischen Feldzugriff (`p.health`) und Methodenausdruck (`p.take_damage`).
* Methodenaufrufe werden in freie Funktionsaufrufe desugart:
  * `p.take_damage(20)` → `_L_Player_take_damage(&p, 20)`
  * `p.is_alive()`      → `_L_Player_is_alive(&p)`
* Das `_L_`-Präfix verhindert Namenskollisionen im ELF-Binary.

### Speicherlayout

* Es gibt **keine** impliziten VMT- oder Header-Pointer.
* Ein `struct` bleibt byte-identisch zu seiner Feldliste; Methoden existieren nur zur Compilezeit.
* Damit bleibt „Zero Overhead“ erhalten.

### Export / Import

* `pub type Player := struct { … }` exportiert den Typ sowie alle Methoden in die LUI-Datei.
* Beim Import stehen Methoden weiterhin über die Dot-Notation zur Verfügung (`game.Player`).

---

## Anforderungen

# 1) Sprachkern (Syntax & Paradigma)

Das sind die Entscheidungen, die *alles* downstream beeinflussen.

## Paradigma

- prozedural
- funktional
- objektorientiert
- hybrid

👉 Für einen nativen Compiler v1: **prozedural + Funktionen** ist am stabilsten.

## Blocksyntax

- `{ }`
- `begin/end`
- indentation

Warum wichtig:

- beeinflusst Lexer stark (indentation = deutlich mehr Aufwand).

## Statements vs Expressions

- Ist `if` ein Statement oder ein Ausdruck?
- Hat jede Funktion einen Rückgabewert?

Wenn du später SSA/IR willst: Expression-orientiert ist eleganter, aber komplexer.

---

# 2) Typensystem (kritischer Kernpunkt)

Hier entscheidet sich der Aufwand für Semantik + Codegen.

## Typstrategie

- statisch typisiert
- dynamisch
- optional statisch

Für nativen Code:

👉 **statisch typisiert** spart dir Runtime-Chaos.

## Primitive Typen (Startumfang)

Minimal sinnvoll:

- `int` (z.B. 64bit)
- `bool`
- `void`

Implementiert in v0.1.3-v0.1.4:

- `f32`, `f64` (Floating-Point)
- `array` (Stack-allokierte Arrays)

Implementiert in v0.2.2:

- `parallel Array<T>` (SIMD-optimiertes, heap-allokiertes Array)

Optional später:

- `string` (als dynamischer Typ)
- structs

Frage, die du beantworten musst:

- implizite Casts erlaubt?
- Integergröße fix oder arch-abhängig?

---

# 3) Speicher- und Laufzeitmodell

Das wird oft vergessen — ist aber für x86 Backend entscheidend.

## Ganzzahldivision, Rest und Überlauf

`/` **trunkiert Richtung Null**, `%` trägt das Vorzeichen des **Dividenden**
(C-/Rust-Semantik, direkt aus `idiv`):

| `a` | `b` | `a / b` | `a % b` |
|----:|----:|--------:|--------:|
| -7 | 2 | -3 | -1 |
| 7 | -2 | -3 | 1 |
| -7 | -2 | 3 | -1 |

Es gilt immer `(a / b) * b + a % b == a`. Abrundend oder euklidisch (Rest nie
negativ) rechnen `FeqFloorDiv`/`FeqFloorMod` und `FeqEuclidDiv`/`FeqEuclidMod`
in `std/feq.lyx`.

`INT64_MIN / -1` (ebenso `%`) passt nicht in `int64`: auf x86 endet der Prozess
mit SIGFPE (rc 136); mit `--runtime-checks` meldet er vorher `division overflow`.

`+`, `-`, `*` brechen ohne Prüfung still um. `@overflow_check(true)` bricht mit
`integer overflow detected` ab — bei `int64` und `uint64` an der Operation, bei
schmaleren Typen beim Speichern des Ergebnisses; ein Konstantenausdruck, der
überläuft, wird nicht weggefaltet. Unäres Minus zählt als `0 - x`. Eine
implizite Verengung, vor der der Compiler warnt (#3405), bricht ab, wenn der
Wert nicht in das Ziel passt. Der ausdrückliche Cast `as` schneidet auch mit
Prüfung ab: er ist der Weg, eine Kürzung zu verlangen. Geprüft wird auf x86-64,
arm64, riscv64, wasm32 und lyxos.

## Variablen

- stackbasiert?
- global erlaubt?

## Lifetime

- manuell
- scopebasiert
- GC (würde ich anfangs NICHT machen)

Für Step 1:

👉 lokale Stackvariablen, keine Heapverwaltung.

---

# 4) Kontrollfluss

Was muss v1 unbedingt können?

Minimal:

- `if`
- `while`
- `return`

Optional später:

- `for`
- `match`
- exceptions (teuer!)

Warum wichtig:

- bestimmt IR-Struktur und Jump-Handling.

---

# 5) Funktionen & ABI

Wenn du native x86 willst, musst du das definieren.

## Funktionsmodell

- ~~nur globale Funktionen?~~ — Nested Functions implementiert (v0.5.3)
- ~~nested functions?~~ — Ja, via Lifting auf Top-Level
- ~~closures? (würde ich vermeiden am Anfang)~~ — Ja, via Static-Link implementiert (v0.5.3+)

## Calling Convention

Auf Linux x86_64:

- SysV ABI (rdi, rsi, rdx, rcx, r8, r9)

Wenn du das früh festlegst, bleibt dein Backend stabil.

---

# 6) Builtins / Standardfunktionen

Du brauchst eine minimale Basis — auch ohne „Runtime".

Typische Builtins:

- `exit(code)`
- `PrintStr(ptr, len)` oder `PrintStr("...")`
- später `PrintInt`

Wichtig:

👉 Builtins sind Compiler-Spezialfälle, keine normalen Funktionen.

---

# 7) Fehlerbehandlung & Diagnostik

Viele ignorieren das — später ist es die Hölle.

Sprache sollte definieren:

- Compile-time Errors
- keine Runtime Exceptions in v1
- klare Fehlermeldungen mit Position

Technische Anforderungen:

- jedes Token hat line/column
- AST Nodes behalten SourceSpan

---

# 8) Zielplattform-Abstraktion (für Erweiterbarkeit)

Du willst ja später mehr als x86 Linux.

Die Sprache sollte NICHT enthalten:

- arch-spezifische Keywords
- register names
- syscall numbers

Diese Dinge gehören ins Backend, nicht in die Sprache.

---

# 9) Minimaler v1-Featureumfang (ehrliche Empfehlung)

Wenn du wirklich schnell ein funktionierendes Lyx-Binary sehen willst, würde ich die Sprache für v1 exakt so beschneiden:

- `fn main() { ... }`
- `let x: int = expr;`
- `if (cond) { ... }`
- `while (cond) { ... }`
- `return expr;`
- Builtins:
    - `PrintStr("...")`
    - `exit(n)`

Keine:

- Klassen
- Generics
- ~~Closures~~ — implementiert via Static-Link (v0.5.3+)
- Heap
- Strings als dynamischer Typ

Das ist nicht „wenig“ — das ist ein realistischer Kern.

---

# 10) Die eigentlichen Kernanforderungen (Kurzliste)

Wenn ich es brutal zusammenkoche, musst du für Lyx zuerst festlegen:

1. An Pascal angelehnt aber ein eignes Stil
2. feste int64
3. Funktionsmodell (global & SysV ABI)
4. Speicher (Stack only v1)
5. Builtins (print/exit)
6. Kontrollfluss (if/while/return)
7. Ziel: Linux x86_64 ELF64

# Lyx v0.2.0 – Keywords (aktualisiert)

## Reservierte Keywords

```
fn var let co con if else while return true false extern
unit import pub as array struct class extends new dispose super static self Self private protected panic assert where value virtual override abstract
```

---

# Bedeutung von `co` und `con`

Du hast zwei Konstanten-Keywords erwähnt. Damit das nicht redundant oder verwirrend wird, empfehle ich eine klare Trennung auf Sprachebene:

## `con` — Compile-time Konstanten (echte Konstanten)

Das sind Werte, die der Compiler **zur Compilezeit vollständig kennt**.

Eigenschaften:

- müssen mit konstantem Ausdruck initialisiert werden
- kein Speicher im Stack
- werden direkt in Code eingebettet (immediate value oder rodata)

Syntax:

```
con MAX: int64 := 10;
con NL: pchar := "\n";
```

Semantik:

- immutable
- global sichtbar
- ideal für Optimierungen (constant folding)

Backend-Konsequenz:

- `int64` → Immediate
- `pchar` → Label in `.rodata`

---

## `co` — Readonly Werte (runtime constant / readonly)

Das sind konstante Variablen, aber nicht zwingend compile-time evaluierbar.

Warum sinnvoll?

Du kannst später Dinge wie Funktionsresultate oder Pointer speichern, die nicht literal sind.

Syntax:

```
co startVal: int64 := get_initial();
```

Regeln:

- nur einmal initialisiert
- danach nicht änderbar
- liegt im Stack (oder global data), nicht als immediate

Technisch ist das näher an:

```
constrefreadonly
```

---

# Unterschied kurz zusammengefasst

| Keyword | Compilezeit bekannt | Speicher | Änderbar |
| --- | --- | --- | --- |
| `con` | ja | nein / rodata | nein |
| `co` | optional | ja | nein |
| `let` | runtime | ja | nein |
| `var` | runtime | ja | ja |

Warum diese Aufteilung gut ist:

- Dein Typchecker bleibt simpel.
- Dein Backend weiß sofort:
    - `con` → kein Stackslot nötig.
    - `co`/`let`/`var` → Stacklayout.

---

# Grammatik-Ergänzung (relevant für Parser)

## Top-Level Deklarationen

```
Decl :=
    FunctionDecl
  | ConDecl
```

## Konstanten

```
ConDecl :="con" IDENT":" Type":=" ConstExpr";"
```

## Readonly Variable

```
ReadonlyDecl :="co" IDENT":" Type":=" Expr";"
```

(Intern kannst du `co` auch als `let` mit Flag `readonly_runtime` modellieren.)

---

## Typsichere Typen (Type Constraints)

Typsichere Typen ermöglichen es, mathematische Beweise an Typen zu hängen, die zur Laufzeit komplett verschwinden.

### Syntax

```
TypeDecl       := 'type' Ident '=' Type [ WhereClause ] ';' ;
WhereClause    := 'where' '{' ConstExpr '}' ;
```

### Semantik

- Die `where`-Klausel definiert eine Bedingung, die der Typ zur Compilezeit erfüllen muss.
- Das spezielle Schlüsselwort `value` repräsentiert den Basistyp in der Bedingung.
- Die Bedingung muss ein konstanter Boolescher Ausdruck sein.
- Wenn die Bedingung keine `value`-Beispiele enthält, wird sie zur Compilezeit ausgewertet.
- Enthält die Bedingung `value`, wird sie als Typ-Constraint akzeptiert (aber nicht zur Compilezeit ausgewertet).

### Beispiele

```lyx
// Einfacher Typ-Constraint (wird zur Compilezeit ausgewertet)
type Positive = int64 where { value > 0 };

// Typ-Constraint mit value (wird akzeptiert, aber nicht ausgewertet)
type Percentage = int64 where { value >= 0 && value <= 100 };

// Beispiel: Verwendung
fn main(): int64 {
  var p: Percentage := 50;  // Gültig
  // var p2: Percentage := 101;  // Würde einen Laufzeitfehler auslösen (in Zukunft: Compilezeitfehler)
  return p;
}
```

### Implementierungshinweise

- Das Schlüsselwort `value` wird in der semantischen Analyse durch den Basistyp ersetzt.
- Die Konstante-Auswertung erfolgt nur für reine konstante Ausdrücke (ohne `value`).
- Der Typ wird im Symbol-Table als `symType` registriert.

---

# Beispielprogramm mit neuen Keywords

```
con LIMIT: int64 := 5;
con MSG: pchar := "Loop";

fn main(): int64 {
  co start: int64 := 0;
  var i: int64 := start;

  while (i < LIMIT) {
    PrintLn(MSG);
    i := i + 1;
  }

  return 0;
}
```

---

## Neue Builtins (v0.1.3+)

```lyx
fn main(): int64 {
  var s: pchar := "Hello";
  var l: int64 := strlen(s);     // -> 5
  
  var pi: f64 := 3.14159;
  PrintFloat(pi);               // Ausgabe: ? (Placeholder)
  
  return 0;
}
```

---

# Wichtige Compiler-Implikationsliste (damit du später nicht refactorst)

## Lexer

- `co` und `con` als eigene Tokenarten, nicht Identifier.

## AST

Du brauchst jetzt 4 Storage-Klassen:

```
skVar
skLet
skCo
skCon
```

## IR Lowering

- `con` → `ConstNode`
- `co/let/var` → `LocalSlot`

## Codegen

- `con int64` → immediate
- `con pchar` → rodata label
- `co` → stack slot, aber keine Store-Operation nach Init zulassen

---

## String-Verkettung (v0.4.1)

Der `+` Operator kann für String-Verkettung verwendet werden:

```lyx
fn main(): int64 {
  var s1: pchar := "Hello";
  var s2: pchar := " World";
  var result: pchar := s1 + s2;  // "Hello World"
  return 0;
}
```

**Implementierung:**
- IR: Erkennung von `pchar + pchar` im Lowering
- Runtime: `str_concat` builtin mit inline mmap und memcpy
- Keine externen Dependencies (libc-frei)

---

## Energy-Aware-Compiling (v0.3.1+)

Das Energieziel steuert im selbstgehosteten Compiler genau eine Stellgröße:
den Abrollfaktor der Schleifen im x86-64-Codegenerator (`cg_unrollFactor`).
Die IR-Backends (arm64, riscv, esp32, arm-cm4, lyxos) werten es nicht aus.

### CLI-Option

```bash
lyxc input.lyx -o output --target-energy=<1-5>
```

| Level | Name | Abrollfaktor |
|-------|------|--------------|
| 1 | Minimal | 1× (kein Abrollen) |
| 2 | Low | 2× |
| 3 | Medium (Default) | 4× |
| 4 | High | 4× |
| 5 | Extreme | 8× |

Das Energieziel wählt **keine** Befehlssätze aus (SIMD, FPU, AVX-512) und
schaltet kein Batterieprofil. Die Befehlssatzwahl läuft über `--target-cpu`
bzw. `@cpu`.

### Sprach-Level-Pragma

```lyx
@energy(1)
fn low_energy_function(): int64 {
  // Schleifen dieser Funktion werden nicht abgerollt
  return 0;
}

@energy(5)
fn high_performance_function(): int64 {
  // Schleifen dieser Funktion werden 8-fach abgerollt
  return compute_heavy();
}
```

`@energy(N)` vor einer Funktion überschreibt das globale Ziel für diese
Funktion; ein `@energy(N)` auf oberster Ebene setzt das globale Ziel wie
`--target-energy`.

### Historisch: Pascal-Compiler (bis zur Selbstübersetzung)

Der Pascal-Compiler (eigenes Repository `lyx-pascal`) führte zusätzlich ein Energiemodell
(`energy_model.pas`, `EnergyCostHint` je IR-Instruktion, `TrackEnergy()` in
`x86_64_emit.pas`/`arm64_emit.pas`) und gab nach der Kompilation einen Block
„=== Energy Statistics ===" aus. Der selbstgehostete Compiler `lyxc` hat beides
nicht übernommen; es gibt weder die Statistik noch eine Kostenschätzung (#2188).

---

### ESP32/Xtensa Backend (v0.5.3)

- ✅ **ESP32 Target**: Unterstützung für ESP32-Mikrocontroller via Xtensa-Architektur
- ✅ **Xtensa Code-Emitter**: Basis-Instruktionen (ADD, SUB, MOVI, LOAD/STORE, etc.)
- ✅ **ESP32 Syscalls**: Syscall-Nummern für Exit, Write, GPIO, UART, Time, Random
- ✅ **ELF32 Writer**: Erzeugung von 32-Bit ELF-Dateien für Xtensa
- ✅ **Energy-Awareness**: Energy-Level-Unterstützung für IoT-Geräte

**ESP32-Syntax (Beispiel):**
```lyx
fn main(): int64 {
  // Hello World für ESP32
  PrintLn("Hello from ESP32!");
  return 0;
}
```

**ESP32-Kompilierung:**
```bash
lyxc examples/esp32_hello.lyx -o esp32_hello.elf --target=esp32
```

**ESP32-Syscalls (Xtensa ABI):**
- `a2`: Syscall-Nummer
- `a3-a6`: Argumente
- `a8`: Rückgabewert

**Syscall-Liste:**
- `SYS_EXIT = 1` - Programm beenden
- `SYS_WRITE = 4` - Schreiben auf STDOUT
- `SYS_READ = 3` - Lesen von STDIN
- `SYS_GPIO_SET_MODE = 100` - GPIO-Modus setzen
- `SYS_GPIO_WRITE = 101` - GPIO schreiben
- `SYS_GPIO_READ = 102` - GPIO lesen
- `SYS_UART_WRITE = 200` - UART schreiben
- `SYS_UART_READ = 201` - UART lesen
- `SYS_UART_CONFIG = 202` - UART konfigurieren
- `SYS_GET_TIME = 300` - Zeit abfragen
- `SYS_DELAY_MS = 301` - Verzögerung in Millisekunden
- `SYS_RANDOM = 302` - Zufallszahl generieren
- `SYS_RANDOM_SEED = 303` - Zufallszahl-Seed setzen

**Architektur-Details:**
- **ISA**: Xtensa (Tensilica L106 für ESP32)
- **Register**: A0-A15 (16 32-Bit Register)
- **ABI**: Vereinfachtes SysV-ähnliches Register-Layout
  - A2-A7: Parameter/Return-Werte
  - A8-A15: Temporäre Variablen
- **Objektformat**: ELF32 (Executable)
- **Memory Layout**: Code-Segment (.text), Data-Segment (.data)

**Limitierungen (aktuell):**
- Keine FPU-Unterstützung (FPU-Operationen erfordern Software-Emulation)
- Keine Multiplikation/Division in Basis-ISA (Software-Implementierung nötig)
- Dynamisches Linken noch nicht implementiert
- Einfache Stack-Verwaltung (keine echten Stack-Frames)

**Dateistruktur ESP32-Backend:**
- `backend/xtensa/xtensa_emit.pas` - Xtensa Code-Emitter
- `backend/esp32/syscalls_esp32.pas` - ESP32-Syscall-Definitionen
- `backend/esp32/elf32_writer.pas` - ELF32-Objekt-Writer

---

## @integrity – Integritäts-Management

Annotation für strahlungstolerante und sicherheitskritische Funktionen.

> **Stand 1.1.15B (nachgemessen 2026-09-01).** Dieser Abschnitt beschrieb bis dahin
> den PASCAL-SEED (`lyxc.lpr`, `sema.pas`, `elf64_writer.pas`) — nicht den
> produktiven, selbstgehosteten Compiler. Im Seed gab es Unit-Level-Annotationen,
> `hardware_ecc` und ein 8232-Byte-`.meta_safe`; im ausgelieferten Compiler gab es
> davon bis 1.1.14G **nichts** (#1878: das Erzeugnis war byte-gleich mit dem ohne
> Attribut). Seit 1.1.15A wird `@integrity` nachgewiesen — aber anders, als der
> Seed es beschrieb. Unten steht, was der ausgelieferte Compiler tut.

### Syntax

```lyx
// Nur FUNKTIONS-Level. Freie Funktion, Methode und geschachtelte Funktion.
@integrity(mode: software_lockstep)
fn ComputeHeading(imu: int64): f64 { return 0.0; }

@integrity(mode: scrubbed, interval: 100)
fn CriticalUpdate(): int64 { return 0; }
```

### Parameter

| Parameter | Werte | Bedeutung |
|-----------|-------|-----------|
| `mode` | `software_lockstep` | Der Rückgabeausdruck wird zweimal gerechnet und vor dem `ret` verglichen; bei Abweichung Abbruch mit **133** |
| `mode` | `scrubbed` | SIGALRM-Zeitgeber prüft periodisch die **geladenen** Codeseiten gegen dreifach abgelegte CRC32-Referenzhashes; Abbruch **135** (Codeseite) bzw. **136** (keine Mehrheit unter den drei Kopien) |
| `interval` | 1…3600000 ms | Pause zwischen zwei Sweeps, nur bei `scrubbed`; zählt als Wanduhrzeit ab dem Ende eines Durchgangs. Fehlt es, gilt **1000 ms** |

### Semantische Regeln

- `mode` ist **Pflicht**. `@integrity()` ohne Modus wird abgewiesen — ein Attribut,
  das nach Zusicherung aussieht und nichts tut, ist der Zustand aus #1878.
- `interval` an `software_lockstep` wird **abgewiesen**: der Vergleich sitzt vor
  dem `ret`, dort gibt es keine Frist. Eine gesetzte Zahl wirkungslos liegen zu
  lassen wäre derselbe Fehler in klein.
- `mode: hardware_ecc` wird **abgewiesen** — die Grammatik nennt den Modus, umgesetzt
  ist er nicht: er bräuchte ECC-Speicher und einen Weg an dessen Fehlerzähler.
- Unter `software_lockstep` wird ein Rückgabeausdruck **mit Wirkung** (Aufruf, `new`,
  Zuweisung) abgewiesen — er ließe sich nicht zweimal rechnen, ohne zweimal zu
  wirken. Ebenso Struct- und Tupel-Rückgaben: dort gibt es kein einzelnes Register
  zu vergleichen.
- Mehrere `scrubbed`-Angaben in einem Programm: das **kleinste** Intervall gewinnt.
  Ein Zeitgeber je Prozess kann nur eine Frist tragen.
- `scrubbed` gibt `setitimer` im seccomp-Filter frei — nur dann, nicht im Basissatz.
  Steht das Attribut in einer IMPORTIERTEN Einheit und führt das Programm
  `@capabilities`, wird das gemeldet: der Filter steht zu diesem Zeitpunkt schon.

**Vor einer `unit`-Deklaration** verhalten sich die beiden Modi verschieden, und
das ist beabsichtigt (#1952). Der Satz an dieser Stelle — *"der Parser nimmt es
an, der Codegen sieht es nie"* — stammte vom Stand 1.1.15B und traf auf keinen
der beiden Modi zu; nachgemessen mit 1.2.4G:

| Vor `unit` | Verhalten |
|---|---|
| `@integrity(mode: scrubbed, interval: N)` | **wirkt.** Erzeugnis 17016 statt 4246 Byte, `METASAF2` vorhanden — Hashtabelle und Sweep entstehen |
| `@integrity(mode: software_lockstep)` | **wird abgewiesen:** *"gilt nur an einer FUNKTION, nicht an der Unit"* |

Der Unterschied folgt aus dem, was die Modi tun, nicht aus einer Lücke:

- `scrubbed` ist ein **Sweep über das geladene Programm**, getaktet von einem
  Zeitgeber je Prozess. Eine Angabe an der Unit ist dafür die natürliche
  Stelle — es gibt nichts, worauf sie sich sonst beziehen könnte.
- `software_lockstep` rechnet den **Rückgabeausdruck derselben Funktion zweimal** und vergleicht die
  beiden Ergebnisse in einem Register. Eine Unit hat kein Ergebnis; die
  Annotation wäre dort ohne Gegenstand. Deshalb die Meldung statt eines
  stillen Durchfalls — und aus demselben Grund weist der Codegen sie auch an
  einer Funktion mit Struct- oder Tupel-Rückgabe ab.

Wer den Rückgabeausdruck einer Funktion doppelt rechnen lassen will, annotiert die Funktion.
Wer das ganze Programm überwachen will, annotiert die Unit.

### Träger der Referenzhashes

Zwei getrennte Wege, weil sie verschiedene Fragen beantworten:

| Träger | Entsteht durch | Prüft |
|--------|----------------|-------|
| Tabelle im **Datenbereich** | `@integrity(mode: scrubbed)` | den **geladenen** Code zur Laufzeit, ohne Dateizugriff |
| `.meta_safe`-Sektion | `--meta-safe` | die **Datei** (Post-Patching-Erkennung), gelesen von `std.meta_safe` |

Beide benutzen dasselbe Format v2 (#1877), damit es nur eine Beschreibung gibt.

**Kopf (64 Byte), danach DREI Kopien der Hashtabelle im Abstand `stride`:**

| Offset | Feld | Typ | Beschreibung |
|--------|------|-----|-------------|
| 0..7 | Kennung | 8 Byte | `METASAF2` |
| 8..11 | `pageCount` | uint32 LE | Anzahl der 4096-Byte-Codeseiten |
| 12..15 | `mode` | uint32 LE | 0 = nur Dateiprüfung, 1 = scrubbed |
| 16..23 | `codeLen` | uint64 LE | Länge des Codes in Bytes |
| 24..31 | `code_start_va` | uint64 LE | Start-VA des Code-Segments |
| 32..39 | `code_end_va` | uint64 LE | End-VA des Code-Segments |
| 40..43 | `interval_ms` | uint32 LE | 0 = kein Sweep |
| 44..47 | `stride` | uint32 LE | Abstand der Kopien, Vielfaches von 4096 |
| 48..55 | `recovery_ptr` | uint64 LE | belegt, wird NICHT angesprungen (siehe unten) |
| 56..63 | `sweepCount` | uint64 LE | zur Laufzeit hochgezählt (nur Datenbereich-Tabelle) |
| 64.. | Kopie 0 | `pageCount × {pageOffset:u32, crc32:u32}` | |
| 64+stride.. | Kopie 1 | dieselbe Tabelle | |
| 64+2·stride.. | Kopie 2 | dieselbe Tabelle | |

Die Kennung ist `METASAF2` und nicht `META` + Versionsfeld: ein v1-Erzeugnis mit
genau zwei Codeseiten hätte dieselben acht Bytes wie `META` + Version 2.

**Strahlungstoleranz:** drei Kopien mit seitenweisem Abstand. Ein Single-Event-Upset
verfälscht höchstens eine — die Mehrheit entscheidet. Stimmen alle drei nicht
überein, ist das ein **eigener** Fall (Abbruch 136, in `std.meta_safe` der Wert −3)
und kein stiller Rückfall auf die erste Kopie.

**CRC32:** IEEE 802.3, Polynom `0xEDB88320` (reflected). Dieselbe Rechnung an vier
Stellen: `cg_crc32` (Tabellenbau), `ms_crc32` (`.meta_safe`), `_ms_crc32`
(`std/meta_safe.lyx`) und der Handler im Erzeugnis. Die vier müssen übereinstimmen.

**`recovery_ptr`** steht im Format und wird nicht angesprungen: ein
Wiederherstellungspfad bräuchte eine zweite Codekopie, die es nicht gibt. Der Sweep
**erkennt**, er korrigiert nicht.

**`.meta_safe`** hat `sh_flags = SHF_ALLOC`, liegt aber nicht in einem PT_LOAD —
gelesen wird sie über `/proc/self/exe`, nicht über eine Adresse.

### Umsetzung im selbstgehosteten Compiler

- **Parser** (`src/parser.lyx`): `_parseIntegrityArgs`; der Modus steht in den Bits
  12–13 der `iVal` des Funktionsknotens, das Intervall programmweit in
  `Parser.integrityIntervalMs`. Vier Aufrufstellen — freie Funktion vor und nach
  `pub`, Methode, geschachtelte Funktion.
- **Codegen** (`src/codegen_x86.lyx`): `cg_lockstepPruefe` /
  `cg_lockstepEmitFail` für den Vergleich, `cg_scrubInstall` /
  `cg_scrubEmitHandler` für Zeitgeber und Sweep, `cg_scrubBuildTable` /
  `cg_scrubFillHashes` für die Tabelle. Die Hashes werden **nach** `cg_patchAll`
  gefüllt — vorher stehen die Sprungziele noch nicht im Code.
- **Tests**: `tests/integrity_test.sh` (37 Prüfungen), `tests/meta_safe_test.lyx`.

**Nur x86-64.** Auf den anderen Zielen (lyxos, arm64, riscv) bricht die Übersetzung
mit einer Meldung ab (`tests/fdc/matrix.tsv` IN08). Die Fähigkeiten je Ziel stehen in
`docs/fdc.md`.

`software_lockstep` rechnet nur den Rückgabeausdruck zweimal. Zwischenwerte,
Steuerfluss und Eingaben bleiben einfach. Ausnahme: adaptive `num`-Funktionen rechnen den
ganzen Rumpf zweimal (`docs/ebnf.md`).

## Entscheidungen zu #3431 und #3432 (Stand 1.3.6B)

- **pool { } und Austrittswege (#3432, Punkt 3).** `return`, `throw`, `break`,
  `continue` und `?` verlassen den Block nicht; sema weist sie ab (`src/sema.lyx`,
  #3342). Grund: der Block gibt seine Arena beim Ende frei, ein zurückgegebener
  Arena-Zeiger würde hängen. Diese Abweisung bleibt bestehen.
- **Pool und Threads (#3432, Punkt 2).** Der Pool-Stand ist prozessweit
  (`_poolCur` in `std/alloc.lyx`). `AllocPoolBeginn` bricht mit panic ab, sobald
  ein Thread gestartet wurde (gemessen: `pool { }` nach `ThreadCreate`/`ThreadJoin`
  endet mit rc=1 und der Meldung "nicht mit Threads benutzbar"). Ein threadlokaler
  Stand ist offen: `std.thread` importiert `std.alloc`, ein Rückimport
  erzeugt einen Zyklus, und `alloc()` müsste den Stand bei jedem Aufruf über die
  TLS-Tabelle (ein `gettid` je Aufruf) lesen. Das ist ein eigener Entwurf.
- **Pool erfasst `new`, StrNew und das leere Array (#3432, Punkt 1).** Im Block
  holen sie den Speicher über `alloc()` (x86 und IR-Weg, `poolDepth`). Nicht
  umgelenkt: das `mmap`-Builtin mit seinen sechs Argumenten (Dateiabbildungen,
  feste Adressen würden sonst verfälscht) und `new` für Klassen mit Konstruktor.
- **Private Typen in Vorlagen (#3431, Punkt 3).** Ein privater Typ, den eine
  Typvorlage beim Namen nennt, geht in die `.lyu` (`src/lyu_writer.lyx`). Ein Name,
  den keine Vorlage nennt, bleibt unsichtbar. Offen: ein gleichnamiger eigener Typ
  des Verbrauchers scheitert bei abweichenden Feldern laut (sema), eine
  Umbenennung privater Typen beim Export ist ein eigenes Issue.
- **Lokale `con` neben importierter `con` mit ungleichem Wert (#3431, Punkt 5).**
  Bewusst erlaubt: die lokale Konstante verdeckt die importierte.
- **`Set<T>` (#3431, Punkt 5).** Kein Defekt, sondern eine Erweiterung: die Sprache
  kennt `Set<T>` nicht, #2825 ("Echte Set<T>-Unterstützung") ist offen. Bis dahin
  bleibt es eine Ablehnung.
- **Unit-Bäume mit Objektcode (#3432, Punkt 4).** Eine `.lyu` mit Objektcode, die
  vor dem Fix gebaut wurde, kennt den Stand des `try`/`pool`-Codegens nicht. Für
  `pool { }` in solchen Units ist `make units-baeume` nach dem Fix nötig. Bis dahin
  gilt der Stand der alten `.lyu`.
