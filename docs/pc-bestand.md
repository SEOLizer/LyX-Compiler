# Performance Contracts: was heute im Erzeugnis gilt (#3728)

Diese Referenz hält fest, was Stackprüfung, Allokationen, Abbild und Variantenschalter heute leisten.
Gemessen mit lyxc 1.3.9A, Quellstand c3e8c0f74, Linux x86-64.
Status: Entwurf, Fachprüfung offen.

Alle Tabellen erzeugt `tools/pc_inventur.py` (`pruefungen`, `stack`, `heap`, `layout`, `schalter`).
Die Probequellen stehen im Werkzeug.

## Befunde

Jeder Befund ist ein Kandidat für ein eigenes Issue.

- `@stack_limit` vergleicht die Summe der Rahmen entlang der längsten Aufrufkette.
  Je Aufruf zählt `sub rsp` plus Rücksprungadresse (8 Byte) plus gesichertes `rbp` (8 Byte) (#3820).
  Nicht mitgezählt sind `push`-Befehle im Rumpf, darunter die Argumente ab dem siebten.
  Die Zahl ist deshalb weiter eine Untergrenze; die Meldungen sagen das.
- An einer Methode wird `@stack_limit` seit #3706 abgewiesen. Vorher wurde es angenommen und nicht geprüft. `@wcet` wird dort geprüft.
- `--static-analysis` schätzte den Rahmen vor dem Codegen aus der Zahl der Locals (`var a: int64[32]`: „ca. 8 Byte“; Rahmen: 320 Byte).
  Seit #3820 steht die Schätzung als „mindestens … Byte Slots“, und nach dem Codegen folgt je Funktion der übersetzte Stapelbedarf (x86-64).
- `docs/ebnf.md` sagte, der Verbrauch der gerufenen Funktionen sei nicht erfasst. Das stimmte seit #2919 nicht mehr und ist berichtigt.
- Die Meldung zur Kette sagte „Arrays liegen NICHT im Rahmen“. Gemessen liegen `int64[32]` und `int64[256]` im Rahmen, erst ab 2056 Byte nicht. Die Meldung ist berichtigt.
- Ein Builtin wie `PrintInt` im Rumpf zählt nicht mit und verhindert den Nachweis nicht.
  `@wcet` weist denselben Fall ab.
- Ein Modul-`con`-Array mit anderem Elementtyp als `int64` (`pchar`, `f64`, `bool`, schmale Ganzzahl) brach beim Index im Codegen ab (`Indexzugriff auf einen Ausdruck ohne Elementtyp`). Behoben mit #3821.
- Das Abbild hat kein `.rodata` und kein BSS. Literale liegen im beschreibbaren Segment.
  Die Dateigröße des RW-Segments ist gleich seiner Speichergröße.
- `--map-file` nennt nur `.text` und `.data`. Startcode und Helferblock haben keine Symbole.
- `--target-cpu` und `@cpu` ändern die Befehle der Demo nicht. Die XOR-Schleife wird nicht vektorisiert.
- `-O3` und `-Osafe` liefern auf x86-64 dieselben Befehle wie die Vorgabe.

## Vorhandene Prüfungen, positiv und negativ

| Sonde | Ergebnis | Meldung |
|---|---:|---|---:|---|---:|
| @stack_limit positiv | uebersetzt |  |
| @stack_limit negativ: Rahmen | abgewiesen | error: f: @stack_limit(64) verletzt -- der Rahmen belegt 336 Byte |
| @stack_limit negativ: Rekursion | abgewiesen | error: f: @stack_limit ist mit Rekursion nicht nachweisbar -- die Aufruftiefe ist unbeschraenkt |
| @stack_limit negativ: Kette | abgewiesen | error: f: @stack_limit(1024) verletzt -- die Aufrufkette belegt 1760 Byte |
| @stack_limit negativ: Builtin im Rumpf | uebersetzt |  |
| @stack_limit an Methode, Rahmen zu gross | abgewiesen | Parse error at line 1: @stack_limit gilt nur fuer Funktionen geschachtelte-Funktionen, nicht fuer eine Methode (#3706) |
| @wcet positiv | uebersetzt |  |
| @wcet negativ: Schranke ueberschritten | abgewiesen | error: f: @wcet(9) verletzt -- der Rumpf laeuft bis zu 10 Iterationen |
| @wcet negativ: unbekannte Grenze | abgewiesen | error: f: @wcet ist nicht nachweisbar -- die Grenzen der for-Schleife sind nicht konstant |
| @wcet negativ: PrintLn | abgewiesen | error: f: @wcet ist nicht nachweisbar -- `PrintLn` liegt nicht in dieser Einheit (Import oder Builtin) und traegt keine Schranke |
| @energy positiv | uebersetzt |  |
| @energy negativ: Stufe 6 | abgewiesen | Parse error at line 1: @energy: level must be 1-5 |

## Stackrahmen

Die Spalte „`sub rsp`" ist die Rahmengröße der Funktion `f`. Red Zone: kein Zugriff unterhalb von `rsp` in diesen Fällen.
Der Canary liegt im Rahmen (`rbp-8`). Spills des Registerzuteilers sind nicht getrennt ausgewiesen.
Interrupt- und Signalrahmen sind nicht gemessen.

| Fall | `sub rsp` | `push` im Prolog | `push` im Rumpf | Zugriff unter `rsp` | kleinstes uebersetzbares `@stack_limit` |
|---|---:|---|---:|---|---:|
| ohne Locals | 32 | rbp | 0 | nein | 48 |
| ein int64-Local | 32 | rbp | 0 | nein | 48 |
| fuenf int64-Locals | 96 | rbp | 0 | nein | 112 |
| Array int64[32] (256 B) | 320 | rbp | 1 | nein | 336 |
| Array int64[256] (2048 B) | 2112 | rbp | 1 | nein | 2128 |
| Array int64[257] (2056 B) | 64 | rbp | 6 | nein | 80 |
| Helfer mit int64[200] | 32 | rbp | 0 | nein | 1728 |
| Kette f -> g -> h, je int64[100] | 864 | rbp | 1 | nein | 2640 |
| Aufruf mit 9 Argumenten | 32 | rbp | 9 | nein | 160 |

## Laufzeitanforderungen von Speicher

Gezählt sind `mmap` und `brk` im Lauf unter `strace`, ein Aufruf je Konstrukt.
Der Allokator fordert Blöcke an. Weitere Anforderungen aus demselben Block bleiben unsichtbar.
Für `max_heap: 0` zählt deshalb jede Zeile mit mindestens 1 als Anforderung; eine 0 ist kein Beweis für null Anforderungen.
Alle statischen `mmap`-Stellen je Builtin stehen in `docs/cdc-effektquellen.md`.
Einfangende Lambdas als Variable oder Argument weist der Codegen ab (#1249).

Grundlinie (leeres `f`): 0 Aufrufe von `mmap`/`brk`.

| Konstrukt | zusaetzliche `mmap`/`brk` | Exit |
|---|---:|---:|
| String-Literal | 0 | 0 |
| StrConcat | 1 | 0 |
| StrCopy | 1 | 0 |
| StrSub | 1 | 0 |
| IntToStr | 1 | 0 |
| PrintInt | 0 | 0 |
| PrintFloat | 0 | 0 |
| Array int64[32] lokal | 0 | 0 |
| Array int64[512] lokal | 1 | 0 |
| array<int64> mit push | 1 | 0 |
| new Klasse | 1 | 0 |
| Klasse als Interface | 1 | 0 |
| Lambda ohne Erfassung | 0 | 0 |
| panic-Pfad | 0 | 1 |
| assert-Fehlschlag | 0 | 1 |
| StrNew | 1 | 0 |
| std.alloc alloc | 2 | 0 |

Lokale Arrays: bis 2048 Byte im Rahmen und damit je Aufruf eigen.
Größere und `array<T>` bekommen einen Heap-Block je Aufruf. Beides ist wiedereintrittsfest, aber zählt nicht als `max_static`.
Statisch sind nur Modulvariablen; sie sind nicht wiedereintrittsfest.

## Abbildlayout

```
Type           Offset   VirtAddr           PhysAddr           FileSiz  MemSiz   Flg Align
  LOAD           0x000000 0x0000000000400000 0x0000000000400000 0x001000 0x001000 R E 0x1000
  LOAD           0x001000 0x0000000000401000 0x0000000000401000 0x00828b 0x00828b RW  0x1000
  LOOS+0xfffaa00 0x00927b 0x000000000040927b 0x000000000040927b 0x000010 0x000010 R   0x8
```

`--map-file`:

```
Lyx-Abbildkarte fuer p

Sektionen
  NAME    ADRESSE           LAENGE
  .text   0x00000000004000b0  3920
  .data   0x0000000000401000  33403
```

| Gegenstand | Dateiversatz | Segment |
|---|---:|---|
| Zeichenketten-Literal | 0x9270 | LOAD RW |
| Konstante `con int64` | 0xf11 | LOAD RE |
| globale Variable mit Anfangswert | 0x1258 | LOAD RW |

## Variantenschalter und Demo

Die Demo ist `fn calculate(data: int64[32]): int64` mit XOR über 32 Wörter.
`@energy` wirkt: Stufe 1 und 5 ergeben andere Befehle. Ob das Entrollen ist, belegt nur die Zahl der `xor`-Befehle (2 gegen 9).

| Variante | Abdruck der Befehle von `calculate` | Bytes | Befehle mit ymm / xmm | `xor`-Befehle | Ausgabe |
|---|---|---:|---|---:|---|
| Vorgabe | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
| --no-opt | ea202ba4c62d | 343 | 0 / 0 | 5 | 27904 |
| -O3 | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
| -Osafe | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
| @energy(1) | a730fdefe45c | 143 | 0 / 0 | 2 | 27904 |
| @energy(5) | d257f8273b07 | 409 | 0 / 0 | 9 | 27904 |
| --target-energy=5 | d257f8273b07 | 409 | 0 / 0 | 9 | 27904 |
| --target-cpu=avx2 | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
| --target-cpu=avx512 | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
| @cpu(avx2) | 0495d7c7b9c0 | 254 | 0 / 0 | 5 | 27904 |
