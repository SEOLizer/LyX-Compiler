# Paarabdeckungsdatei `.mcdc` (#2943, Teil 2)

Gilt fuer `--mcdc-laufzeit` auf x86-64 (`--target=linux`), `arm64`, `riscv64`, `lyxos` und `arm-cm`. Erzeugt beim Programmende
(Ruecksprung aus `main`, `exit`, `sys_exit`, `sys_exit_group`, `panic`, `assert` und `throw` ohne
Handler) als `<programm>.mcdc` neben dem Erzeugnis
(ohne `-o`: `lyx.mcdc`). Auswertung: `lyxc --mcdc-bericht=<datei> a.mcdc b.mcdc ...`.

## Besonderheiten je Ziel

- **lyxos:** Die Datei entsteht nur mit `@capabilities([fs.write])`. Ohne das Recht warnt der
  Übersetzer; das Programm endet dann beim Dump mit 3. `McdcAuswertungen` und `McdcWahr`
  arbeiten auch ohne das Recht.
- **arm-cm:** Eine Arena bis 1520 Byte liegt fest im SRAM ab `0x20001800`. Eine größere liegt
  ab `0x20002000` (höchstens 32 KiB, #4125). Der Übersetzer nennt dann den SRAM-Bedarf (bis zu
  40 KiB). Der Baustein braucht diesen SRAM; auf einem mit 8 KiB läuft das
  Programm nicht. Die Zähler liegen ab
  `0x20001E00` (32 Entscheidungen). Ab 9 Bedingungen hält die Zeilenliste dort 32 Zeilen, ab 32
  Bedingungen n+1 (statt 256). Entscheidungen, deren Block nicht in die Arena passt, erhalten nur
  den Zähler; der Übersetzer warnt. Eine Entscheidung mit 255 Bedingungen braucht etwa 19 KiB
  und passt einmal in die große Arena. Den Platz vergibt der Übersetzer in
  Quelltextreihenfolge; mehr als 32 Entscheidungen bleiben ein Fehler. Die Datei entsteht per
  Semihosting auf dem Debug-Rechner; ohne Debugger oder qemu mit `-semihosting` läuft das nicht.
  Der Stapel beginnt unter der Arena. Läuft er in die Modulvariablen, endet das Programm mit
  `error: arm-cm: Stapelueberlauf` (#4117).
  Jede Ausnahme (Busfehler, ungültiger Befehl, `panic`, Zusicherung, `throw`) endet mit
  `error: arm-cm: HardFault` (#4125). Die Meldung geht über Semihosting: Ohne Debugger oder qemu
  mit `-semihosting` bleibt der Kern stehen. Abgedeckt sind die Systemausnahmen, keine
  Geräte-Interrupts.

## Aufbau

Die Datei hat **Belegung + 4 Byte** (hoechstens 1048580 Byte):

| Bytes | Inhalt |
|---|---|
| 0 .. B-1 | Arena: Kopf `LMCDC001` (8 Byte), danach Blöcke; B = belegte Bytes |
| B .. B+3 | CRC-32 der Arena (B Bytes), little endian |

B steht nicht im Dateikopf: der Bericht liest B aus der Dateigröße (Größe - 4). Der Dump
schreibt nur die belegten Bytes; die Länge kommt zur Laufzeit aus einer Zelle, die der
Übersetzer bei jedem Block fortschreibt.

CRC-32: IEEE 802.3 (Polynom 0xEDB88320 gespiegelt), Startwert 0xFFFFFFFF, Endxor 0xFFFFFFFF,
über alle B Arena-Bytes. Dieselbe Funktion wie `cg_crc32` im Codegen.

Jeder Block (ab Arena-Offset 8, lückenlos, Ende bei `blen == 0`):

| Offset im Block | Größe | Inhalt |
|---|---|---|
| 0 | u32 | Entscheidungs-Nummer (0..8191), in Erzeugungsreihenfolge |
| 4 | u32 | Quellzeile der Entscheidung |
| 8 | u32 | Bits 0..15: `n` = Zahl der Bedingungen (1..255). Bits 16..31: Zeilenzahl der Liste, 0 = 256 (arm-cm: 32) |
| 12 | u32 | `blen` = 64 + Bitmapgröße + Namensbereich, auf ein Vielfaches von 8 aufgerundet |
| 16 | 48 Byte | Funktionsname, NUL-terminiert |
| 64 | Bitmapgröße | Bitmap |
| 64 + Bitmapgröße | Rest bis `blen` | Namensbereich: `n` NUL-terminierte Bedingungsnamen in Auswertungsreihenfolge, dann Füllnullen |

Bitmapgröße: `max(8, 2^(2n+1) / 8)` Byte für `n` bis 8. Ab 9 Bedingungen steht an ihrer Stelle eine
Zeilenliste von 16 + 2048·W Byte: u64 Anzahl, u64 Überlaufmarke, 256 Zeilen (arm-cm: Z = 32 Zeilen, ab 32 Bedingungen Z = n+1, also 16 + 8·W·Z Byte) zu je W u64. W ist die Zahl der Wörter je Zeile, aufgerundet (2n+1)/64: bis 31 Bedingungen 1 (Liste 2064 Byte), bei 255 Bedingungen 8. Der Namensbereich ist neu (#3289). Ein Block ohne ihn
(`blen == 64 + Bitmapgröße`, Dateien älterer Übersetzer) bleibt lesbar; der Bericht nennt dann keine Namen.
Ein Name ist der aus dem Syntaxbaum zurückgerechnete Quelltext der Bedingung, höchstens 39 Zeichen
(länger: gekürzt auf `..` am Ende). Nicht darstellbare Teile erscheinen als `..`; verschachtelte
Rechnungen stehen in Klammern, weil der Baum Quellklammern nicht kennt. Der Reservierungsbereich der Arena ist 1 MiB;
läuft er voll, bricht der Übersetzer des Programms mit Fehler ab (kein stiller Verlust).
Ist die Liste voll, setzt das Programm die Überlaufmarke. Der Bericht meldet dann
`Zeilenliste voll`. Entscheidungen mit mehr als 255 Bedingungen erhalten keinen Block;
der Übersetzer warnt.

`arm64` und `riscv64` schreiben seit #3529 denselben Namensbereich wie x86-64. Die vom Übersetzer
eingefügten Map-Helfer (`_lyx_map_*`) sind keine Entscheidungen des Programms und werden nicht
vermessen (#3895).

## Zeilen

Bit `b` der Bitmap gesetzt (oder `b` als Eintrag der Zeilenliste) bedeutet: es gab eine Auswertung, deren Zustand die Zeile `b` ist:

- Bit `i` (0 <= i < n): Bedingung `i` wurde **ausgewertet**;
- Bit `n + i`: Bedingung `i` hatte den Wert **wahr** (nur sinnvoll, wenn Bit `i` gesetzt ist);
- Bit `2n`: das **Ergebnis** der Entscheidung war wahr.

Ab 32 Bedingungen belegt eine Zeile W Wörter: Bit `b` steht im Wort `b / 64` an der Stelle `b % 64`. Leser, die nur `n <= 31` kennen, weisen einen solchen Block ab.

Die Bedingungen zählen in Auswertungsreihenfolge (links nach rechts über `&&` und `||`).
`&&`/`||` werden mit Kurzschluss ausgewertet; eine nicht ausgewertete Bedingung hat kein E-Bit.

## Paarabdeckung (Masking-MC/DC)

Für eine Bedingung `i` gilt das Paar aus zwei Zeilen `x` und `y`, wenn:

1. `i` in beiden ausgewertet ist (E-Bit gesetzt);
2. der Wert von `i` verschieden ist;
3. das Ergebnis verschieden ist;
4. jede andere Bedingung `j`, die in **beiden** Zeilen ausgewertet ist, denselben Wert hat.

Eine Bedingung ist **abgedeckt**, wenn ein solches Paar existiert. Sonst meldet der Bericht
`NICHT abgedeckt` und nennt das fehlende Paar. Ein einzelner Lauf deckt meist nichts ab.

## Vereinigung und Prüfung

- Mehrere Dateien werden je Entscheidungs-Nummer per Bit-ODER der Bitmaps vereinigt.
- Dieselbe Nummer muss in allen Dateien dieselbe Zeile, `n` und denselben Namen haben,
  sonst stammen die Läufe nicht aus derselben Übersetzung: Abbruch mit Exit 1.
- Dateien mit falscher Größe, fehlendem Kopf, falscher Blocklänge oder falscher
  CRC-32-Prüfsumme brechen laut mit Exit 1 ab; es entsteht kein Bericht.

## Bekannte Grenzen

- Die Zeilennummer ist die des ersten Bedingungsknotens mit Quellversatz; bei mehrzeiligen
  Bedingungen zählt die Zeile des ersten Blattes.
- Ab 9 Bedingungen hält die Liste höchstens 256 verschiedene Zeilen je Lauf, der Bericht
  höchstens 4096 je Entscheidung.
- Entscheidungen mit mehr als 255 Bedingungen: keine Paarabdeckung, nur der Zähler
  (Warnung beim Übersetzen).
- Ein Lauf, der über einen Stack-Canary-Abbruch, einen TMR-Abbruch oder ein Signal (SIGSEGV,
  SIGSYS) endet, schreibt keinen Dump: der Programmzustand ist dort nicht vertrauenswürdig.
  Alle anderen Ausstiege schreiben ihn. Ein `sys_exit` eines einzelnen Threads schreibt einen
  Zwischenstand, den der Endstand beim Prozessende überschreibt.
- Scheitert `openat`, endet das Programm mit Status 3 ohne Meldung; ein Programm, das selbst 3
  zurückgibt, ist davon nicht zu unterscheiden.
- Der Pfad `<programm>.mcdc` gilt relativ zum Arbeitsverzeichnis des Laufs (bei `-o` ist er
  der Ausgabename mit Endung `.mcdc`).
- Die Auswertung misst, was gelaufen ist; sie beweist keine Abdeckung über Eingaben, die
  nie gelaufen sind. Die Lücken stehen im Bericht.
