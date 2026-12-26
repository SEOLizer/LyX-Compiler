# Speicherregionen und `move` (#2908)

Status: **Entwurf mit Teilumsetzung, Fachprüfung offen.** Regelquelle der
Dokumentation ist KTD 0.2 (Arbeitsentwurf, keine Norm). Stand der Umsetzung:
#2908, #3879 und #4021; Ziele x86-64, arm64, riscv64, lyxos, wasm32, arm-cm und xtensa.

Dieses Dokument beschreibt, was der Compiler heute tut, und begründet die
Entscheidungen aus Abschnitt 6 des Issues. Was nicht gebaut ist, steht in
Abschnitt 9 als benannter Rest.

## 1. Überblick

Der Nutzer hat am 2026-12-22 entschieden: Speicherregionen sind ein
Sprachfeature **und** Teil des Zielprofils. Daraus folgt die Arbeitsteilung:

| Was | Wo festgelegt |
|---|---|
| Name, Größe, Schreibschutz einer Region; Fault-Politik | Zielprofil (Textdatei) |
| In welcher Region eine Variable liegt | Quelltext: `var g: int64 region SRAM;` |
| Wertübergabe in die Region | Quelltext: `move q to g;` |
| TMR (drei Kopien) | Quelltext: `@redundant`, wie bisher (#1141, #2916) |

LF-02 (nachträgliches TMR einer lokalen Variable) besteht seit #2909 als
`tmr_upgrade(x)` und wird hier nicht verändert.

## 2. Syntax

Grammatik: `docs/ebnf.md`, Regeln `RegionKlausel` und `MoveStmt`.

```
RegionKlausel = "region" Ident ;
MoveStmt      = "move" Ident "to" Ident [ ";" ] ;
```

Beispiel:

```lyx
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;

fn main(): int64 {
  var x: int64 := 42;
  move x to g;        // g liegt in SRAM, x ist danach ungültig
  var y: int64 := 77;
  move y to t;        // t: drei Kopien, alle in SRAM
  return 0;
}
```

`region` und `move` sind weiche Wörter. `move(x)`, `fn move(...)` und
`var move` bleiben gültig (Test `altcode.move-als-name`). `to` ist schon
Schlüsselwort (`for ... to`).

Der Parser erzeugt aus `move q to g;` den Aufruf `__lyx_move(q, g)`. Der Name
mit zwei Unterstrichen ist dem Parser vorbehalten. Die Region hängt als
Typnamen-Knoten in `c2` der Variablendeklaration.

## 3. Zielprofil

Aufruf: `lyxc --speicherprofil=DATEI ...`. Eine Textdatei, eine Anweisung je
Zeile, `#` beginnt einen Kommentar:

```
region NAME size=BYTES [base=ADRESSE] [rw|ro]
fault flag|hard
handler=NAME
```

- `handler`: Name einer Funktion ohne Parameter. Nicht zusammen mit `fault hard`.
- `NAME`: Buchstabe oder `_`, danach Buchstaben, Ziffern, `_`; höchstens 63 Zeichen.
- `size`: 1 bis 1073741824. Bis zu 64 Regionen.
- `fault`: Vorgabe `flag`.

Jede andere Zeile, ein doppelter Name, ein fehlendes oder falsches `size`
und eine nicht lesbare Datei brechen mit Meldung und Exit 1 ab
(`src/speicherprofil.lyx`; Tests `profil.*`).

## 4. Typregeln und Abweisungen

Alle Prüfungen laufen in sema (`_srPruefen`) und damit vor dem Codegen.

| Fall | Meldung (Anfang) |
|---|---|
| `region` ohne Zielprofil | `region: ohne Zielprofil mit Speicherregionen` |
| Region nicht im Profil | `region: unbekannte Region im Zielprofil` |
| Zuweisung an eine Variable in einer `ro`-Region | `region: die Region ist schreibgeschuetzt (ro), Zuweisung abgewiesen` |
| `ro`-Variable ohne konstanten Anfangswert | `region: eine Variable in einer ro-Region braucht einen konstanten Anfangswert` |
| `@redundant` in einer `ro`-Region | `region: @redundant in einer ro-Region geht nicht` |
| `ro`-Variable bei `--shared`, `--emit=obj`, macOS, Windows, Kernel | `region: Variablen in ro-Regionen brauchen ein Linux-Programm` |
| `move` in eine `ro`-Region | `move: die Region des Ziels ist schreibgeschuetzt (ro)` |
| Typ weder Ganzzahltyp, `bool`, `f64`, `f32` noch festes Array oder Struct (Klasse, dynamisches Array, Map) | `region: nur ganzzahlige Typen, bool, f64, f32, feste Arrays und Structs` |
| Aggregat in einer `ro`-Region | `region: eine ro-Region nimmt nur Skalare auf` |
| Zuweisung an ein Aggregat als Ganzes | `region: ein Aggregat in einer Region wird nur feld- oder elementweise beschrieben` |
| Aggregat mit `@redundant` | `region: @redundant ist fuer Aggregate nicht umgesetzt` |
| `[N][M]T` oder Array aus Structs mit Startwert | `... keinen Anfangswert` |
| Struct mit Laufzeit-Startwert | `... Anfangswert` |
| `move` in ein Aggregat | `move: das Ziel muss ein einzelner Wert sein, kein Aggregat` |
| Region voll | `region: kein Platz mehr in der Region` |
| `region` an lokaler Variable einer Funktion, die ein zweites Mal betreten werden kann | `... die Funktion kann ein zweites Mal betreten werden` |
| lokale Variable mit `region`: Name anderswo in der Datei benutzt oder vergeben | `... der Name muss in der Datei frei sein` |
| lokale Variable mit `region` ohne Anfangswert oder als Aggregat | `... braucht einen Anfangswert`, `... nur einzelne Werte` |
| `region` an lokaler Variable einer Methode oder verschachtelten Funktion | `region: nur an Modulvariablen zulaessig` |
| `move` in Ausdruck, match, try, repeat oder Abschluss | `move: nur als Anweisung in einem Block` |
| Schleife zwischen Deklaration der Quelle und `move` | `move: in einer Schleife` |
| Quelle in einer Schleife ohne Anfangswert deklariert | `... braucht dort einen Anfangswert` |
| Ziel ohne `region` oder nicht Modulvariable | `move: Ziel muss eine Modulvariable ... sein` |
| Ziel von lokaler Variable verdeckt | `move: das Ziel wird in dieser Funktion ... verdeckt` |
| Quelle weder Parameter noch Lokale noch zulässige Modulvariable | `move: Quelle muss ein Parameter oder eine lokale Variable ...` |
| Typen verschieden oder nicht angegeben | `move: Quelle und Ziel brauchen denselben ausdruecklich angegebenen skalaren Typ` |
| `@q` auf die Quelle | `move: die Quelle wird mit @ angesprochen` |
| Quelle nach dem move oder in `defer`/Abschluss genannt | `move: die Quelle ist nach dem move ungueltig (moved-out)` |
| anderes Ziel (macOS, Windows-ARM64 und weitere) | `region und move sind auf diesem Ziel nicht umgesetzt` |
| mehr als 64 `@redundant`-Variablen in Regionen und auf Modulebene zusammen, arm64 und riscv64 | `zu viele @redundant-Variablen in Regionen und auf Modulebene` |

Platzbedarf je Skalar: 8 Byte; mit `@redundant` 8200 Byte (Zelle A plus zwei
Zellen im Abstand `CG_TMR_STRIDE` = 4096). Die Zahl steht zweimal
(`SP_TMR_BYTES` in `src/speicherprofil.lyx`, `cg_regionPlatz` im Codegen); die
beiden müssen übereinstimmen.

**Aggregate (#4021).** Feste Arrays `[N]T`, `[N][M]T` und Structs liegen mit ihren
Bytes in der Region (Kopf und Elemente, bei `[N]Struct` auch die Objekte). Der
8-Byte-Zeiger der Variablen liegt außerhalb. Was eine Referenz im Aggregat bezeichnet
(Zeichenkette, Objekt, dynamisches Array), liegt nicht in der Region. Ein Überlauf
fällt erst im Codegen auf.

## 5. Erzeugnis

Beim ersten Bedarf legt der Codegen eine Region als zusammenhängenden,
nullgefüllten Block der Profilgröße im Datenbereich an, auf eine Seite
ausgerichtet. Variablen belegen Platz in Deklarationsreihenfolge. Daher gilt
`Adresse & 0xFFF == Offset in der Region`; der Test misst das (`g`: 0, `t`: 8).
Eine Variable ohne `region` liegt außerhalb. Die Region wird **nicht** in einen
eigenen Abschnitt gelegt.

**`ro` (#4021).** Eine `ro`-Region nimmt globale Skalare mit konstantem
Anfangswert auf (Literal, `con`, Rechnung daraus). Der Wert steht im Abbild.
Jede Zuweisung ist ein Compilerfehler, auch aus einer anderen Unit. Ein
Linux-Programm für x86-64, arm64 oder riscv64 schützt die Region beim Start zusätzlich mit
`mprotect` (auf x86-64 vor dem seccomp-Filter; arm64 und riscv64 erzeugen keinen): Ein `poke64` über die Adresse bricht mit
SIGSEGV ab. Die Region belegt dafür ganze Seiten. Auf lyxos, wasm32, arm-cm und xtensa ist
`ro` nur die Prüfung des Compilers, kein MMU-Schutz. `ro` mit `--emit=obj` oder `--shared`
weist der Übersetzer ab. arm64 rechnet mit 4096-Byte-Seiten: Ein Kernel mit 16- oder
64-KiB-Seiten lehnt `mprotect` ab, und das Programm endet beim Start.
Auf arm64 liegt ein `ro`-Block auf einer 64-KiB-Grenze (Kerne mit 16K- oder 64K-Seiten, #4115). Eine
Region mit `base=` muss auf solchen Kernen selbst auf die Seitengröße des Kerns ausgerichtet sein:
der Übersetzer verlangt nur 4096.

**Lokale Variablen (#4021).** Eine lokale Variable mit `region` wird zu einer privaten
Modulvariablen in der Region; an der Stelle der Deklaration steht eine Zuweisung. Das
entspricht einer lokalen Variablen nur, wenn die Funktion nie zweimal zugleich läuft.
Zulässig sind deshalb `main` und private freie Funktionen, deren Aufrufer alle direkt
und ohne Rekursion bis `main` führen. Der Parser prüft das je Datei
(`tests/speicherregionen_lokal_4021_test.sh`).

**Ohne Region auf arm-cm und xtensa (#4115).** Modul-Arrays und -Structs liegen als feste,
genullte Blöcke in den Modulvariablen. `@align` über 8 Byte wird abgewiesen.
(`tests/modul_aggregate_4115_test.sh`, qemu.)

**Feste Adresse, `base=` (#4021).** Auf arm-cm und xtensa/esp32 legt
`region NAME size=N base=0x...` die Region an diese Adresse (durch 8 teilbar). Jede Zelle
hat 8 Byte Abstand und wird als `int64` in zwei 32-Bit-Zugriffen gelesen und geschrieben
(#4026), auch das obere Wort. `main` setzt
beim Start die Anfangswerte, auch die Nullen. Auf arm-cm ist das SRAM des Compilers
(0x20000000 bis 0x20001FFF) als Basis verboten.

Ein Linux-Programm (x86-64, arm64, riscv64) nimmt `base=` als **virtuelle Adresse**, nicht als
Zugriff auf Hardware: `main` legt die Region mit `mmap(MAP_FIXED_NOREPLACE)` an und kopiert die
Anfangswerte hinein. Ist die Adresse belegt, endet das Programm. Die Adresse ist
seitenausgerichtet und liegt zwischen 0x10000 und 0x70000000; `ro` gilt auch dort per
`mprotect`. Nicht umgesetzt und abgewiesen: `--shared`, `--emit=obj`, Kernel, `@redundant`
in der Region, auf x86-64 außerdem Programme mit `extern`. Ein zweiter Aufruf von `main`
bricht ab, weil die Adresse dann belegt ist.

Alle anderen Ziele weisen `base=` ab.
(`tests/speicherregionen_base_4021_test.sh`, qemu.)

**Linker-Abschnitte (#4021).** `--emit=obj` (x86-64 und arm64) legt je Region mit Variablen den
Abschnitt `.lyx.region.NAME` an. Ein Linkerskript oder `ld --section-start` setzt ihn an eine
Adresse. Auf x86-64 heißt das Symbol der Region `_lyxr_NAME`. Es ist lokal,
damit zwei Objekte mit derselben Region sich binden lassen. Auf x86-64 gilt wie auf den
IR-Zielen: höchstens 1048576 Byte je Region mit Variablen.
(`tests/speicherregionen_abschnitt_4021_test.sh`, ld und qemu.)

**IR-Ziele (#3879).** `ir_lower` legt je Region einen Block der Profilgröße in den
Modulvariablen an, ab einer Seitengrenze; es gibt je Region genau einen Block, auch
über Units hinweg. Die Reihenfolge der Variablen verschiedener Units in der Region
ist nicht zugesichert. Auf arm64 und riscv64 gibt es dort auch `@redundant`
(drei Zellen im Abstand 4096, derselbe Voter wie bei lokalen Variablen), ebenso auf lyxos und wasm32 (#4021). Die Grenze
je Region ist dort 1048576 Byte. Auf lyxos beginnt der Datenblock nicht auf einer
Seite: Dort gelten nur die Abstände, nicht `Adresse & 0xFFF`. Eine Region in einer
`.lyu` wird auf diesen Zielen abgewiesen.

Code für `move q to g;`:

1. Quelle lesen (bei `@redundant`-Quelle über den Voter).
2. Schreiben wie bei jeder Zuweisung (bei TMR alle drei Zellen).
3. Jede Zelle des Ziels zurücklesen und mit dem Wert vergleichen.
   Die Regeln aus Abschnitt 4 gelten auch in importierten Units; ein `handler=` muss
   dort sichtbar sein, wo der `move` steht.
4. Bei Abweichung: Politik des Profils (Abschnitt 6, Punkt 3).
5. Ergebnis von `__lyx_move` ist die Zahl der abweichenden Zellen. Mit `handler=NAME`
   erzeugt der Parser `if (__lyx_move(q, g) != 0) { NAME(); }`. Der Aufruf läuft so
   über den gewöhnlichen Weg des jeweiligen Ziels.

## 6. Entscheidungen zu den offenen Punkten

Das Issue lässt fünf Punkte offen. Gewählt ist jeweils die kleinste sichere
Variante. Jede Wahl ist rückholbar, weil sie nur Dinge abweist und nichts still
zulässt.

1. **Quelle nach `move`: ungültig (moved-out).** Begründung: LF-04 verlangt,
   dass die Quelle „nicht unkontrolliert weiterverwendet“ wird. Ein Weiterleben
   unter neuer Typisierung bräuchte Typzustand je Programmstelle, den sema nicht
   führt. Umgesetzt als Fehler bei jeder Nennung in einer späteren Anweisung bis
   zum Ende des Blocks, der die Quelle deklariert, und bei jeder Nennung in
   `defer` oder Abschluss. Das gilt auch bei einer Zuweisung (zu streng, aber nie falsch zugelassen), und bei `@q`. Eine
   Neuzuweisung später könnte man erlauben; das ist eine Lockerung und lässt
   sich nachziehen.
2. **TMR-Speicher: explizite Region.** Begründung: Heap ist im Safety-Profil
   ausgeschlossen (Issue 2.2), der Rahmen ändert bei Locals die Rahmengröße
   (`@stack_limit`, #2916). Eine deklarierte Region ist die einzige Quelle, deren
   Größe statisch geprüft werden kann (LNF-01). Alle drei Kopien liegen in der
   Region, auf getrennten Seiten (LNF-03).
3. **Fault-Politik: Flag, Hard-Fault nur im Zielprofil.** Begründung: ein Trap
   ist auf Hardware ohne definierten Handler gefährlich; der Zähler
   (`MoveFehler()`) ist ohne Seiteneffekt. Wer einen Trap will, schreibt
   `fault hard` ins Profil; dann folgt `ud2` (SIGILL, Exit 132; auf den IR-Zielen
   Meldung und Exit 1). `handler=NAME` ruft zusätzlich zum Zähler eine Funktion
   (#3879).
4. **Kopierintegrität: Rücklesen und Verifizieren.** Begründung: keine
   Prüfsummenlogik nötig, jede Zelle wird einzeln gelesen. Grenze: Die Prüfung
   entdeckt Fehler **zwischen Schreiben und Rücklesen**; ein späterer Fehler ist
   Sache des Voters (TMR) bzw. nicht erkannt (ohne TMR). Messbar nur über den
   Testhook `--move-fault`, der nach dem Schreiben eine Zelle verfälscht.
5. **Profilgeltung: nur mit deklarierten Regionen, sonst laute Ablehnung.**
   Begründung: ein stilles Ignorieren von `region` wäre der „stille Default“,
   den die Arbeitsregeln verbieten. Ohne `--speicherprofil` ist jede `region`
   ein Fehler; auf nicht umgesetzten Zielen ebenso.

## 7. Abgrenzung zu den Anforderungen

| Punkt | Stand |
|---|---|
| LF-01 Verschieben in Region | erledigt für Modulvariablen; x86-64, arm64, riscv64, lyxos, wasm32 |
| `ro` | erledigt für globale Skalare mit konstantem Anfangswert (#4021) |
| LF-02 `@redundant` nachträglich | bestand: `tmr_upgrade` (#2909) |
| LF-03 kombiniert | erledigt auf x86-64, arm64, riscv64, lyxos, wasm32: Ziel mit `region` und `@redundant`, `move` schreibt alle Kopien |
| LF-04 Quelle ungültig | erledigt für Parameter, Lokale und zulässige Modulvariablen |
| LF-05 Mismatch-Verhalten | erledigt für `move`: Zähler, Handler oder Trap |
| LF-06 Typ-/Attributanpassung | teilweise: gleicher skalarer Typ wird verlangt; kein neues Typattribut |
| LNF-01 Determinismus | erfüllt: Platz zur Übersetzungszeit, feste Befehlsfolge |
| LNF-03 Trennung bei TMR | erfüllt: drei Seiten (4096 Byte Abstand) |
| LNF-04 Interrupt-Sicherheit | x86-64: kein verlorener Schreibzugriff bei einem Signalbehandler (#4022); Rest siehe Abschnitt 9 |

## 8. Prüfung

`tests/speicherregionen_2908_test.sh` (91 Fälle); `tests/speicherregionen_agg_4021_test.sh` misst die Lage der Aggregate; `tests/speicherregionen_ro_4021_test.sh` misst `ro`. Die erste Suite misst am Erzeugnis: Offsets,
Abstand, drei Zellen, Überstimmen einer verfälschten Kopie, Zähler und Handler mit
und ohne Hook, Trap, die Ablage auf arm64, riscv64 (qemu), wasm32 (node) und lyxos
(lokaler LBF-Lader, nur Ganzzahl), jede Abweisung mit zulässiger Gegenform.

## 9. Benannter Rest

- **Linker-Abschnitte außerhalb von arm64 und x86-64:** Die übrigen Ziele erzeugen kein
  Objekt. Im Objekt bleibt an der alten Stelle des Blocks eine ungenutzte Lücke (in `.data`
  auf arm64, in `.ltext` auf x86-64). Die Unit-Abbilder in `.lyu` haben keine Regionsabschnitte.
- **`move` und ein schreibender Signalbehandler:** `move` liest das Ziel nach dem Schreiben
  zurück. Schreibt ein Behandler dazwischen dasselbe Ziel, zählt das als Abweichung; mit
  `fault hard` endet das Programm (x86-64, mit und ohne `@redundant`, unter gdb gemessen).
  Das ist die Festlegung (#4044): Ein schreibender Behandler während `move` zählt wie jede
  Abweichung. Nachweis: `tests/move_behandler_4044_test.sh`.
- **Lokale Variablen in rekursiven Funktionen und Methoden, lokale Aggregate:** Sie
  brauchen je Region einen Stapel zur Laufzeit (je Thread einen) und eine zweite
  Adressform für jeden Zugriff. Das ist eine Sprachentscheidung: Was gilt bei
  Rekursion, Threads und `throw`?
- **MMU-Schutz für `ro` auf lyxos, wasm32, arm-cm und xtensa:** wasm32 hat keine
  Schreibrechte je Seite, auf lyxos beginnt der Datenblock nicht auf einer Seite, und die
  MPU von arm-cm und xtensa richtet der Übersetzer nicht ein.
- **LNF-04, Unterbrechung (#4022):** Auf x86-64 überlebt der Schreibzugriff eines
  Signalbehandlers die Unterbrechung eines Schreibens, Lesens oder Sweeps derselben
  `@redundant`-Modulvariable. Ein Lesen schreibt nur die abweichende Zelle. Ein Sweep fasst
  nur abweichende Variablen an. `tests/tmr_unterbrechung_4022_test.sh` stellt das Signal mit
  gdb an jeder Befehlsgrenze zu, die den Stand der Zellen ändert.
  Seit #4044 gilt das auch bei verfälschten Kopien. Ein Schreibzugriff ersetzt eine
  verfälschte Kopie vorab aus der Mehrheit, damit mitten im Schreiben nie drei Werte
  stehen (alle Ziele). Heilt der Voter mit `--tmr-pruefbits` zwei Kopien, nutzt er
  `cmpxchg` und lässt den Wert eines Behandlers stehen (x86-64). Der Test misst beide
  Fälle.

  Während eines Schreibzugriffs steht hinter Kopie A eine Marke. Ein Behandler, der dann
  liest oder `VerifyIntegrity()` ruft, heilt und zählt nicht
  (`tests/tmr_zaehlung_unterbrechung_4044_test.sh`, x86-64).

  Offen: `MoveFehler()` ist ein gemeinsamer Zähler; der Rückgabewert
  eines `move` zählt nur seine eigenen Abweichungen. Mehrere Threads, die dieselbe
  Variable gleichzeitig schreiben, sind nicht zugesichert. Auf arm64 und riscv64 ist
  keine Unterbrechung gemessen. Behandler aus `std.signals` kehren auf beiden Zielen
  zurück. Der Voter liest dort vor einem Abbruch neu, wie auf x86-64.
- **LF-06 Typattribut:** Die Region hängt nur an der Deklaration (`c2`). Eine Prüfung
  über Funktionsaufrufe braucht Regionen als Teil des Typs. `src/sema.lyx` prüft
  Parametertypen über Typknoten; Parameter, Rückgabe und `^T` müssten die Region tragen.
- **Nicht geprüft:** Regionen in Shared Libraries.
- **Doku-Prüfer:** `check_documentation.py --profile KTD-SOFT`: 0 Fehler; die Warnungen
  und Hinweise betreffen vor allem die Satzlänge und sind nicht bereinigt.
  Freigabestatus: Fachprüfung offen.
