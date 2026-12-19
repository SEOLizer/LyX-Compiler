# Atomics, Fences und Speicherordnung

Referenz fuer `atomic_load`, `atomic_store`, `atomic_cas`, `atomic_fetch_add`,
`fence_sfence`, `fence_lfence`, `fence_mfence`, `cpu_pause`, `mem_barrier` und
`inst_barrier` (Issues #3090, #3178, #3179, #3191, #3341). Builtin-IDs:
`src/backend/_builtin_ids.md`.

## Zusage: sequenziell konsistent

Jedes `atomic_*` ist **seq_cst**: alle atomaren Zugriffe aller Threads auf alle
Adressen stehen in einer einzigen Gesamtordnung, die mit der Programmordnung
jedes Threads vertraeglich ist. Es gibt keine schwaecheren Ordnungen und keinen
Ordnungsparameter; wer weniger braucht, bekommt trotzdem seq_cst. Gewoehnliche
Zugriffe (`peek64`/`poke64` und Variablen) sind **nicht** atomar und nicht
geordnet -- sie werden nur durch einen atomaren Zugriff darum herum geordnet:
ein `atomic_store`/RMW wirkt als Release, ein `atomic_load`/RMW als Acquire.

Die Zusage gilt fuer **64-Bit-Woerter an 8-Byte-ausgerichteter Adresse**. Andere
Breiten und unausgerichtete Zeiger sind nicht definiert (arm64 und riscv64
fehlen sie als Befehl, x86 loest sie als Cache-Zeilen-Teilung auf).

## Semantik der vier Builtins

| Aufruf | Wirkung | Rueckgabe |
|---|---|---|
| `atomic_load(p)` | liest `*p` | der Wert |
| `atomic_store(p, v)` | schreibt `*p := v` (ein **Tausch**, kein blosses Schreiben) | der **alte** Wert |
| `atomic_cas(p, erwartet, neu)` | schreibt `neu`, wenn `*p == erwartet` | der **alte** Wert; Erfolg heisst Rueckgabe `== erwartet` |
| `atomic_fetch_add(p, d)` | `*p := *p + d` | der **alte** Wert |

Die Semantik ist auf jedem Ziel dieselbe (Differenztest gegen x86-64:
`tests/atomics_3090_test.sh`). `atomic_store` liefert den alten Wert, weil es als
atomarer Tausch (`XCHG`, `SWPAL`, `AMOSWAP`) umgesetzt ist; ein Aufrufer, der ihn
nicht braucht, schreibt `var alt: int64 := atomic_store(...)`.

## Fences

Die Namen sind die x86-Befehle, die Zusage ist die der **Wirkung**:

| Builtin | Zusage | x86-64 / lyxos | arm64 | riscv64 |
|---|---|---|---|---|
| `fence_sfence` | Stores davor vor Stores danach | `SFENCE` | `DMB ST` | `FENCE w,w` |
| `fence_lfence` | Loads davor vor Loads und Stores danach | `LFENCE` | `DMB LD` | `FENCE r,rw` |
| `fence_mfence` | volle Barriere | `MFENCE` | `DMB SY` | `FENCE iorw,iorw` |
| `mem_barrier` | wie `fence_mfence` | `MFENCE` | `DMB SY` | `FENCE iorw,iorw` |
| `inst_barrier` | Befehlsstrom neu laden | `LFENCE` | `ISB SY` | `FENCE.I` |
| `cpu_pause` | Hinweis in Spinschleifen | `PAUSE` | `YIELD` | `PAUSE` (Zihintpause, ein HINT) |

`mem_barrier` und `fence_mfence` sind dieselbe Sache unter zwei Namen (der eine
aus WP-WSP, der andere aus WP-GPIO-1). `inst_barrier` beschreibt keinen
Speicherzugriff, sondern den Befehlsstrom (selbstmodifizierender Code, Geraete).
`PAUSE` auf riscv ist als `FENCE w,0` kodiert und laeuft auf Kernen ohne die
Erweiterung als No-op, nie als illegaler Befehl.

Die `atomic_*`-Builtins brauchen **keine** zusaetzlichen Fences; die Fences sind
fuer Geraete- und Treibercode und fuer eigene Protokolle auf gewoehnlichen
Zugriffen.

## Abbildung der Atomics je Ziel

| Builtin | x86-64 / lyxos | arm64 (LL/SC, Grundbestand) | arm64 mit `+lse` | riscv64 (A-Erweiterung) |
|---|---|---|---|---|
| `atomic_load` | `MOV rax,[rcx]` | `LDAR` | `LDAR` | `FENCE rw,rw; LD; FENCE r,rw` |
| `atomic_store` | `XCHG [rcx],rax` | `LDAXR` / `STLXR`-Schleife | `SWPAL` | `AMOSWAP.D.AQRL` |
| `atomic_cas` | `LOCK CMPXCHG` | `LDAXR` / `CMP` / `STLXR`-Schleife, `CLREX` | `CASAL` | `LR.D.AQRL` / `BNE` / `SC.D.AQRL`-Schleife |
| `atomic_fetch_add` | `LOCK XADD` | `LDAXR` / `ADD` / `STLXR`-Schleife | `LDADDAL` | `AMOADD.D.AQRL` |

arm64 nimmt die LSE-Formen (ARMv8.1) nur, wenn die CPU-Zusage sie deckt
(`--target-cpu=+lse` oder `@cpu(...)`, Merkmalsbit `CPUM_ARM_LSE`). Ohne Zusage
entsteht die LL/SC-Schleife, die auf jedem AArch64 laeuft; ein LSE-Befehl auf
einem Kern ohne LSE endete in SIGILL. Beide Fassungen sind unter qemu
(`-cpu max` fuer LSE) gegen x86 gemessen.

Auf arm64 gilt das auch fuer macOS-, Android- und Windows-arm64, weil die Befehle
kein Betriebssystem brauchen und der Zweig gemeinsam ist (`_builtinOhneOS`).

## Zielmatrix

| Ziel | `atomic_*` | `fence_*` | `cpu_pause` | `mem_barrier` / `inst_barrier` |
|---|---|---|---|---|
| x86-64 (Linux, Windows, macOS), lyxos | ja | ja | ja | ja (lyxos seit #3191) |
| arm64 (Linux, Android, macOS, Windows) | ja | ja | ja | ja (Windows seit #3341) |
| riscv64 (Linux) | ja | ja | ja | ja |
| wasm32 | **nein** | nein | nein | nein |
| arm_cm (Cortex-M) | **nein** | nein | nein | nein |
| xtensa (ESP32) | **nein** | nein | nein | nein |
| i386 | ja (`lock cmpxchg8b`, #3284 F4; nativ gemessen: `atomic_cas` liefert 0, dann 1) | nicht geprueft | nicht geprueft | nicht geprueft |
| arm32 | ja (`ldrexd`/`strexd`, #3284; Code gelesen, nicht ausgefuehrt: qemu-user lehnt das 32-Bit-Abbild ab) | nicht geprueft | nicht geprueft | nicht geprueft |

Auf den Zielen mit **nein** meldet der Compiler das beim Uebersetzen laut
(gemessen: wasm32 `gibt es auf diesem Ziel nicht`, xtensa `ist fuer dieses Backend nicht umgesetzt`, arm_cm meldet ueber den fehlenden Opcode 66 -- laut, aber mit einem irrefuehrenden Text); der Stand steht in
`tests/builtin-backend-allow.txt` und wird von `tests/backend_abdeckung_test.sh`
gehalten. Die Luecken sind offen, nicht beabsichtigt: wasm32 braucht die
Threads-Erweiterung, Cortex-M0/M3 haben kein `LDREX` fuer 64 Bit, und Xtensa kennt
`S32C1I` nur fuer 32 Bit.

## Folgen fuer die stdlib

* `std.thread` (Mutex, Cond, Atomic, Thread) uebersetzt und laeuft auf x86-64,
  arm64 und riscv64. Gemessen unter qemu: vier Threads je 100000
  `atomic_fetch_add` und Mutex-geschuetzter Zaehler ergeben 400000.
* `std/alloc.lyx` nimmt das Schloss auf allen Zielen mit Atomics; nur auf den
  Zielen ohne Atomics laeuft es schlossfrei, weil es dort keine Threads gibt.
* `sys_clone(flags, stack, ptid, ctid, tls)` hat die Argumentfolge der x86-64-Form;
  die generische ABI (arm64, riscv64) legt `tls` und `ctid` vertauscht. Der
  Compiler gleicht das beim Senken aus (`_lscClone` in `src/ir_lower.lyx`).
