# Vertrauensbasis der Vertragsprüfer (#3757)

Dieses Dokument nennt, wem Sie vertrauen, wenn ein Belegbericht `PASS` zeigt.
Lyx-Compiler und Prüfer sind nicht formal verifiziert.

Status: Entwurf, Fachprüfung offen.

## Vertraute Teile

| Teil | Wofür Sie ihm vertrauen | Gegenprüfung |
|---|---|---|
| Sprachsemantik (`docs/ebnf.md`) | Bedeutung der Quelle | keine |
| Lexer, Parser, `sema` | Vertrag und Code werden richtig gelesen | Tests je Konstrukt |
| `src/cg_erreichbar.lyx`, `src/cg_effekte.lyx`, `src/security/effekte.lyx` | Aufrufgraph und Effekte | Aufzählung, Abschnitt unten |
| Codegenerator und Optimierungen | das Erzeugnis tut, was die Quelle sagt | Differenz- und Zielsprachentests |
| `src/frontend/pc_maschine.lyx`, `pc_pruefen.lyx`, `src/tools/disasm` | Maschinencode wird richtig gelesen | Aufzählung, `lyxc-capcheck` für Capabilities |
| `wcet.lyx`, `num_pruefung.lyx`, `ifc_fluss.lyx` | Nachweise auf der Quelle | Aufzählung nur für `@wcet` |
| `tools/evidence_check.py`, Python | Freigaberegeln | Mutationen |
| Linux-Kern, Prozessor | Laufzeitregeln (seccomp, Landlock) und Befehlssemantik | keine |
| `std/`, `src/` mit `@cap` | zugesagte Effekte externer Aufrufe | als Annahme im Bericht |
| Verfasser der Richtlinie | Annahmen und Ausnahmen sind gerechtfertigt | keine |

`lyxc-capcheck` (#3681) teilt mit dem Compiler nur den Befehlsdekodierer.
Für `@no_heap`, `@no_network`, `@performance` und `@wcet` gibt es keinen zweiten, unabhängigen Prüfer.
Der Neubau der Freigabeprüfung verwendet denselben Compiler. Er erkennt geänderte Berichte, keine Compilerfehler.

## Belege auf Quelle und auf Erzeugnis

| Beleg | Geprüft auf |
|---|---|
| `@performance`, `@no_heap`, `@no_network` | fertiger Code, nach allen Optimierungen |
| Capabilities | Quelle und fertiger Code |
| `@wcet`, `@accuracy`, Informationsfluss | Quelle, vor der Codeerzeugung |

`lyxc` führt keine Liste darüber, welche Optimierung welchen Beleg erhält.
Für Verträge am fertigen Code ist keine nötig: Die Prüfung läuft nach dem letzten Schritt.
`--check-binary` und der Abbildvergleich (#3736) prüfen danach das geschriebene Erzeugnis.

Die Belege auf der Quelle prüft `lyxc` nach der Optimierung **nicht** erneut.
Es gibt auch keinen Prüfer, der diese drei Zusagen am fertigen Code nachweist (#4136).
Ob eine Optimierung sie erhält, gehört zur Vertrauensbasis. Der Stand der Prüfung:

| Durchlauf | Stelle | Geprüft |
|---|---|---|
| Konstantenfaltung von `f64` in GVN | `src/ir_gvn.lyx` | gelesen: `+ - * /` mit derselben IEEE-Rundung, `NaN` bleibt stehen |
| LICM | `src/ir_licm.lyx`, `_stelligkeit` | gelesen: hebt nur eine Positivliste, keine Aufrufe |
| SCCP | `src/ir_sccp.lyx` | gelesen für `f64`: faltet nur Ganzzahlbefehle, das Ergebnis jedes anderen Befehls gilt als unbekannt |
| Konstantenfaltung, Kopienfortpflanzung, Stärkereduktion, CSE, tote und unerreichbare Befehle | `src/ir_optimize.lyx` | nur nach Befehlsnamen durchsucht: `f64`-Befehle stehen allein in der Liste der wiederverwendbaren Befehle |
| Autovektorisierung (x86-64) | `src/codegen_x86.lyx` | nur FMA geprüft: verschmilzt ausschließlich mit `@fp_contract(true)` |
| Suchschleifen, Schleifenabwicklung, Division durch Konstanten (x86-64) | `src/codegen_x86.lyx` | nicht geprüft |
| Verschmelzung zu FMA | Backends arm64 und riscv64 | nur nach Befehlsnamen durchsucht: FMA entsteht beim Builtin `fma()` |

Gemessen: Ruft eine Funktion mit `@fp_contract(true)` eine `@accuracy`-Funktion in einer Schleife auf,
entsteht mit `--target-cpu=fma,avx2` kein FMA-Befehl, weder mit `--no-opt` noch mit `-O3`.

`tests/num_optimierung_4136_test.sh` ist ein Wächter. Er prüft an einem Beispiel auf x86-64, arm64 und riscv64,
dass Multiplikation und Subtraktion eines `num`-Rumpfs getrennt gerundet werden.
Er war nie rot, weil kein Fehler vorlag. LyxOS deckt er nicht ab.
Für `@wcet` und den Informationsfluss gibt es keinen solchen Lauftest.
Keine Zusage betrifft Laufzeit in Takten oder das Löschen von Speicher.

## Externe Bibliotheken

Ein `extern fn` macht die Aufrufhülle offen. Die Verpflichtung bleibt `UNPROVEN`.

Mit `--external-summary=<Datei>` nennen Sie ungeprüfte Zusagen. Jede Zeile hat sechs Felder:

```text
fremd lib/libfremd.so <sha256> x86_64-linux-sysv Team-A no_heap,no_network
```

Die Felder sind Symbol, Bibliotheksdatei, SHA-256, Zielprofil, Eigentümer und Verpflichtungsarten.
`#` beginnt einen Kommentar. Den Pfad löst `lyxc` vom Arbeitsverzeichnis aus auf.

Passen Kennung und Geltungsbereich, erhält die Verpflichtung die Nachweisart `ASSUMED`.
Sie erhält nie `PASS`. Ein Vertrag, der den Bau sperrt, sperrt ihn weiter.
Die Angabe erscheint in `--explain-contract`.
Passen Kennung oder Zielprofil nicht, warnt `lyxc` und wendet die Zeile nicht an.

`lyxc` prüft nicht, ob das Programm zur Laufzeit genau diese Bibliotheksdatei lädt.

## Prüfung der Prüfer

`tests/lib/edp_aufzaehlung.py` erzeugt kleine Programme für `@no_heap`, `@no_network` und `@wcet`.
Jedes angenommene Programm läuft mit allen Eingaben 0 bis 3 unter `strace`.
Kein angenommenes Programm darf den Vertrag verletzen.

`tests/edp_mutation_3757_test.sh` entfernt Prüfungen aus dem Freigabeprüfer und aus `lyxc`.
Jede Mutation muss rot werden.

Ein Zeitlimit beim Neubau ergibt `UNPROVEN`.
Die Analysen in `lyxc` haben eine feste Baumtiefe von 1024. Eine abgeschnittene Analyse ergibt kein `PASS`.

## Grenzen

- Die Aufzählung deckt Verzweigung, Schleife und direkte Aufrufe ab, nicht die ganze Sprache.
- `@wcet` zählt Schleifendurchläufe, keine Taktzyklen.
- Ein `FAIL` bei `@no_heap` beruht auf erreichbaren Pfaden im Aufrufgraphen.
  Der Pfad kann zur Laufzeit unerreichbar sein.
