# Speicherregionen und `move` (#2908)

Status: **Entwurf mit Teilumsetzung, Fachprüfung offen.** Regelquelle der
Dokumentation ist KTD 0.2 (Arbeitsentwurf, keine Norm). Stand der Umsetzung:
Compiler 1.3.10C, nur `--target=linux` (x86-64).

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
region NAME size=BYTES [rw|ro]
fault flag|hard
```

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
| Region `ro` | `region: die Region ist schreibgeschuetzt (ro)` |
| Typ kein Ganzzahltyp/`bool`, auch Array | `region: nur ganzzahlige Typen und bool` |
| Region voll | `region: kein Platz mehr in der Region` |
| `region` an lokaler Variable | `region: nur an Modulvariablen zulaessig` |
| `move` nicht auf oberster Ebene des Rumpfs | `move: nur als Anweisung auf oberster Ebene` |
| Ziel ohne `region` oder nicht Modulvariable | `move: Ziel muss eine Modulvariable ... sein` |
| Ziel von lokaler Variable verdeckt | `move: das Ziel wird in dieser Funktion ... verdeckt` |
| Quelle nicht Parameter/lokale Oberebene | `move: Quelle muss ein Parameter oder eine lokale Variable ...` |
| Typen verschieden oder nicht angegeben | `move: Quelle und Ziel brauchen denselben ausdruecklich angegebenen ganzzahligen Typ` |
| `@q` auf die Quelle | `move: die Quelle wird mit @ angesprochen` |
| Quelle nach dem move genannt | `move: die Quelle ist nach dem move ungueltig (moved-out)` |
| Ziel ungleich x86-64 | `region und move sind auf diesem Ziel nicht umgesetzt` |

Platzbedarf je Variable: 8 Byte; mit `@redundant` 8200 Byte (Zelle A plus zwei
Zellen im Abstand `CG_TMR_STRIDE` = 4096). Die Zahl steht zweimal
(`SP_TMR_BYTES` in `src/speicherprofil.lyx`, `cg_regionPlatz` im Codegen); die
beiden müssen übereinstimmen.

## 5. Erzeugnis

Beim ersten Bedarf legt der Codegen eine Region als zusammenhängenden,
nullgefüllten Block der Profilgröße im Datenbereich an, auf eine Seite
ausgerichtet. Variablen belegen Platz in Deklarationsreihenfolge. Daher gilt
`Adresse & 0xFFF == Offset in der Region`; der Test misst das (`g`: 0, `t`: 8).
Eine Variable ohne `region` liegt außerhalb. Die Region wird **nicht** in einen
eigenen Abschnitt gelegt und nicht mit `mprotect` geschützt: `ro` ist eine
Prüfung des Compilers, kein MMU-Schutz.

Code für `move q to g;`:

1. Quelle lesen (bei `@redundant`-Quelle über den Voter).
2. Schreiben wie bei jeder Zuweisung (bei TMR alle drei Zellen).
3. Jede Zelle des Ziels zurücklesen und mit dem Wert vergleichen.
4. Bei Abweichung: Politik des Profils (Abschnitt 6, Punkt 3).

## 6. Entscheidungen zu den offenen Punkten

Das Issue lässt fünf Punkte offen. Gewählt ist jeweils die kleinste sichere
Variante. Jede Wahl ist rückholbar, weil sie nur Dinge abweist und nichts still
zulässt.

1. **Quelle nach `move`: ungültig (moved-out).** Begründung: LF-04 verlangt,
   dass die Quelle „nicht unkontrolliert weiterverwendet“ wird. Ein Weiterleben
   unter neuer Typisierung bräuchte Typzustand je Programmstelle, den sema nicht
   führt. Umgesetzt als Fehler bei **jeder** späteren Nennung im Rumpf, auch bei
   einer Zuweisung (zu streng, aber nie falsch zugelassen), und bei `@q`. Eine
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
   `fault hard` ins Profil; dann folgt `ud2` (SIGILL, Exit 132). Ein Handler ist
   Rest (Abschnitt 9).
4. **Kopierintegrität: Rücklesen und Verifizieren.** Begründung: keine
   Prüfsummenlogik nötig, jede Zelle wird einzeln gelesen. Grenze: Die Prüfung
   entdeckt Fehler **zwischen Schreiben und Rücklesen**; ein späterer Fehler ist
   Sache des Voters (TMR) bzw. nicht erkannt (ohne TMR). Messbar nur über den
   Testhook `--move-fault`, der nach dem Schreiben eine Zelle verfälscht.
5. **Profilgeltung: nur mit deklarierten Regionen, sonst laute Ablehnung.**
   Begründung: ein stilles Ignorieren von `region` wäre der „stille Default“,
   den die Arbeitsregeln verbieten. Ohne `--speicherprofil` ist jede `region`
   ein Fehler; auf Nicht-x86-Zielen ebenso.

## 7. Abgrenzung zu den Anforderungen

| Punkt | Stand |
|---|---|
| LF-01 Verschieben in Region | erledigt für Modulvariablen, x86-64 |
| LF-02 `@redundant` nachträglich | bestand: `tmr_upgrade` (#2909) |
| LF-03 kombiniert | erledigt: Ziel mit `region` und `@redundant`, `move` schreibt alle Kopien |
| LF-04 Quelle ungültig | erledigt für Parameter und lokale Oberebene |
| LF-05 Mismatch-Verhalten | teilweise: Zähler, optional Trap; kein Handler |
| LF-06 Typ-/Attributanpassung | teilweise: gleicher Ganzzahltyp wird verlangt; kein neues Typattribut |
| LNF-01 Determinismus | erfüllt: Platz zur Übersetzungszeit, feste Befehlsfolge |
| LNF-03 Trennung bei TMR | erfüllt: drei Seiten (4096 Byte Abstand) |
| LNF-04 Interrupt-Sicherheit | **nicht umgesetzt** (kein Schutz gegen Unterbrechung zwischen den Schreibzugriffen) |

## 8. Prüfung

`tests/speicherregionen_2908_test.sh` (30 Fälle) misst am Erzeugnis: Offsets,
Abstand, drei Zellen, Überstimmen einer verfälschten Kopie, Zähler mit und ohne
Hook, Exit 132 mit und ohne Hook, 14 Abweisungen im Quelltext (mit zulässiger Gegenform),
Profilfehler, IR-Ziel. Mit dem Compiler vor dieser Änderung schlagen 29 von 30
Fällen fehl (nur der Altcode-Fall besteht).

## 9. Benannter Rest

- **Handler** statt Zähler (LF-05): Profilzeile `handler=NAME`, der Codegen ruft
  die Funktion im Abweichungszweig. Offen, weil die Aufrufkonvention im
  Fehlerzweig (Register, Stack) eigens zu messen ist.
- **Feste Hardware-Adressen** (`base=0x...`) und Linker-Abschnitte für
  Bare-Metal-Ziele (arm-cm, esp32): nicht messbar ohne Hardware/Emulator-Profil.
  Auf Linux wäre `base=` nur mit `MAP_FIXED` ehrlich umzusetzen.
- **IR-Weg** (arm64, riscv64, lyxos, wasm32): `region` und `move` werden laut
  abgewiesen. Lösungsweg: Regionsblock als Datenblock im IR-Datenbereich, `move`
  als Kopie plus Rücklesen in `ir_lower`.
- **Quelle global oder in verschachtelter Deklaration**, `move` in Zweigen und
  Schleifen: abgewiesen; Lockerung braucht Flussanalyse in sema.
- **Lokale Variablen in einer Region** (Region als Arena im Rahmen): abgewiesen.
- **Aggregate und Gleitkomma** in Regionen: abgewiesen.
- **MMU-Schutz für `ro`** und eigener ELF-Abschnitt je Region.
- **LNF-04** Unterbrechungssicherheit des Kopiervorgangs.
- **Doku-Prüfer:** `check_documentation.py --profile KTD-SOFT` lief: 0 Fehler, 11 Warnungen
  und 5 Hinweise (überwiegend Satzlänge, heuristisch, nicht bereinigt). Freigabestatus:
  Fachprüfung offen.
