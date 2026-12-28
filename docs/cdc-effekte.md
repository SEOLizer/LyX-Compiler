# Effektanalyse, Entfernung und Artefaktprüfung (CDC, #3670–#3676)

Diese Referenz beschreibt, was `lyxc --effects` berechnet und unter welchen Annahmen.
Ziel ist Linux x86-64. Status: Entwurf, Fachprüfung offen.

## Aufruf

`lyxc prog.lyx --effects -o prog` gibt je Effekt einen Aufrufpfad aus, dazu
die Effektmenge E und `Effektergebnis: PASS`, `PASS (ASSUMED)` oder `UNPROVEN`. Der Schalter
ändert das Erzeugnis und den Exit-Code nicht. Auf anderen Zielen bricht er ab (Exit-Code 1). Die Freigaberegel steht unten.

## Effekttabelle (#3670)

`src/security/effekte.lyx` nennt jedes Builtin genau einmal. Ein Effekt ist ein
Capability-Name, dazu `konsole` (Ausgabe auf Deskriptor 1 oder 2) und `unbekannt`.
Ein Builtin ohne Eintrag ist `unbekannt`, nie wirkungslos;
`tests/effekt_tabelle_3670_test.sh` wird dann rot. Derselbe Test hält die Tabelle gegen
den seccomp-Filter (`seccomp_gen.lyx`, gemessen über `tools/cap_inventur.py`).

| Aufruf | Bewertung |
|---|---|
| `open`, `sys_open` | Flags konstant (Literal, `con`, `\|`, parameterlose Funktion mit konstanten Rückgaben): `fs.read`/`fs.write`/`fs.create` nach Zugriffsart, `O_CREAT`, `O_TRUNC`. Sonst alle drei. |
| `mmap` | `memory.mmap`; `fs.write` bei beschreibbarer `MAP_SHARED`-Dateiabbildung; `unbekannt` bei `PROT_EXEC` oder unbekanntem `prot`. |
| `write` & Co. | Deskriptor konstant 1 oder 2: `konsole`. Sonst `fs.write`; erzeugt das Programm Sockets (oder empfängt Deskriptoren) und stammt der Deskriptor nicht nachweislich aus `open`, zusätzlich `unbekannt`. Ohne Socket: `ASSUMED`, geerbte Deskriptoren sind keine Sockets. |
| `read` & Co. | `fs.read`, auch auf Deskriptor 0: der seccomp-Filter gibt `read` ohne dieses Recht nicht frei. |
| `sys_socket` | Netzrechte nach Domäne und Art; unbekannt: alle `network.*`. |
| `ioctl`, `prctl`, `io_uring`, `seccomp` | `unbekannt` |

### Grenze der Konsolen-Ausnahme (Konzept 6.1b)

Ein Aufruf `write(1, …)` kann nur dann eine Datei erreichen, wenn Deskriptor 1 auf
eine beschreibbare Datei zeigt. Ein `open` mit Schreibzugriff steht selbst als
`fs.write` in E. Bleibt ein fremder Deskriptor, der auf 1 oder 2 umgelegt wird:
erreichbare `dup`, `dup2`, `dup3`, `fcntl(F_DUPFD)`, `recvmsg` und `pidfd_getfd`
heben die Ausnahme auf (E erhält `fs.write`). Was die Umgebung beim Start auf 0, 1
und 2 gelegt hat (etwa eine Umleitung in der Shell), ist Teil der Startrechte R und
nicht Teil der Zusage.

## Grundlage: welcher Aufrufgraph (#3671)

Grundlage ist `src/cg_erreichbar.lyx` (#2551): Es kennt alle Units und entscheidet
bereits, was emittiert wird. Ein vierter Graph ist nicht entstanden.

| Graph | Ebene | Verhältnis |
|---|---|---|
| `cg_erreichbar.lyx` | Funktionen, alle Units | Grundlage für E und für das Entfernen |
| `ir_call_graph.lyx` | Funktionen der Wurzeldatei | nur Bericht `--call-graph` (Rekursion, Laufzeit im schlechtesten Fall) |
| `security/cap_graph.lyx` | Module | deklarierte Rechte über Importe; obere Schranke, ersetzt keine Analyse |
| `security/cap_stripper.lyx` | Module | verwirft ganze Module ohne gewährtes Recht; ergänzt das Entfernen, ersetzt es nicht |

E ist die Vereinigung der direkten Effekte aller erreichbaren Rümpfe. Rekursion und
lange Ketten brauchen deshalb keinen eigenen Fixpunkt.

**Wurzeln:** `main`; jede Funktion mit Annotation; Konstanten, `@if`-Inhalte und
Anfangswerte mit Wirkung auf oberster Ebene; Feldvorgaben; bei `--compile-unit`, `--shared` und
`--emit=obj` jede `pub`-Funktion. Ein Funktionsname als Wert (Thread-Einstieg,
Callback) macht die Funktion erreichbar.

**Konservativ, mit Folgen:**

- Ohne `--gc-functions` wird jede Methode erzeugt, also zählen die Effekte aller Methoden aller
  importierten Units zu E.
- Ein Name zählt, gleich wo er steht: Ein Feld, das wie eine freie Funktion heißt,
  macht sie erreichbar. Gleichnamige Funktionen verschiedener Units gelten gemeinsam.

## Hülle je Vertragsfunktion (#3731)

Trägt eine Funktion oder Methode `@performance`, `@stack_limit`, `@wcet` oder einen anderen
Funktionsvertrag, berechnet `src/cg_effekte.lyx` zusätzlich ihre Hülle: alle von ihr aus
erreichbaren Funktionen und Methoden, deren Effekte und die erste offene Kante.
Die Einordnung ist dieselbe wie für die Effektmenge; ein zweiter Graph ist nicht entstanden.

- Offen ist alles aus dem Abschnitt „Offene Ziele“, dazu der Aufruf einer geschachtelten Funktion
  und jede `extern fn`, auch eine angenommene aus dem vertrauten Baum: eine Annahme trägt keine Schranke.
- Rekursion, auch indirekte, macht die Hülle unbekannt.
- Methodenaufrufe und `new`/`dispose` zählen zu jeder Methode des Namens (`Create`, `Destroy`).
  Das kann eine Rekursion oder offene Kante melden, die der Lauf nie nimmt.
- Von `@performance`-Funktionen mit unbekannter Hülle meldet `lyxc` `LYX-PERF-003`
  mit der ersten offenen Kante.
- Nicht erfasst: die Laufzeithelfer, die der Codegen als Maschinencode einsetzt.

## Speicheranforderungen (erst nach dem Codegen)

Lokale Felder, `pchar + pchar`, Laufzeithelfer und Anfangswerte fordern Speicher an,
ohne dass ein Builtin im Quelltext steht. Der Codegen merkt sich je Funktion, dass er
eine Anforderung erzeugt hat; daraus wird `system.memory.heap`. Eine Anforderung
außerhalb einer erfassten Funktion zählt immer. Deshalb stehen `Effektmenge` und
`PASS` erst nach dem Codegen; bricht er ab, gibt es kein `PASS`.

## Offene Ziele: UNPROVEN (#3676)

E enthält `unbekannt`, und der Bericht nennt Herkunft und Pfad, bei:

- Aufruf einer fremden `extern fn` (vertraute siehe unten; ein direktes `dlopen` weist `lyxc` schon als gesperrtes FFI-Symbol ab)
- Aufruf über einen berechneten Zeiger (`tabelle[i](x)`), `method`-Zeiger oder `_indirect_call_N`
- Aufruf über Funktionszeiger oder virtueller Aufruf, dessen Zielmenge nicht abgeschlossen ist (nächster Abschnitt)
- Inline-Assembler
- unbekanntes Ziel, etwa eine Funktion nur aus einer `.lyu`
- `mmap` mit `PROT_EXEC` (JIT, nachgeladener Code)

`UNPROVEN` ist hier ein Analyseergebnis. Ob es den Build bricht, bestimmt das
Profil (#3669, #3672).

## Abgeschlossene Zielmengen (#3684)

`src/frontend/cdc_ziele.lyx` prüft, ob in Funktionszeiger nur Funktionsnamen gelangen. Erlaubt sind
ein Funktionsname, ein anderer Zeigerplatz, das Ergebnis einer Funktion mit Zeigerrückgabe und `null`.
Ein Verstoß an einer Stelle lässt alle Zeigeraufrufe offen. Der Bericht nennt die Stelle.

| Aufruf | abgeschlossen, wenn |
|---|---|
| Funktionszeiger, Callback, Funktionsfeld | die Regel oben hält; Zielmenge sind alle Funktionen, deren Name als Wert vorkommt |
| virtuell, Interface | jede Methode des Namens hat einen Rumpf im Quelltext oder ist abstrakt |
| Einstieg von `ThreadCreate`, `ThreadCreateMitStack` | jeder Aufruf übergibt einen Funktionsnamen |

Die Effekte aller Ziele stehen schon in E. Der Bericht führt je Aufruf eine Zeile `Ziele abgeschlossen`.
Bei `--compile-unit`, `--shared` und `--emit=obj` bleibt alles offen: Fremde Aufrufer reichen beliebige Werte.
Generische Funktionen werden einmal über alle Typargumente bewertet, nicht je Spezialisierung.

Grenzen:

- Annahme: `poke` und `memcpy` überschreiben keinen Funktionszeiger.
- Die Hülle je Vertragsfunktion (`@wcet`, `@stack_limit`, `@performance`) bleibt bei solchen Aufrufen offen.
- `std.result` und `std.rt` rufen über `_indirect_call_N` und bleiben offen.
- `lyxc-capcheck` lehnt jeden indirekten Aufruf im Erzeugnis ab, auch einen abgeschlossenen.

## `extern fn` aus dem vertrauten Baum

Vertraut ist eine Unit `std.*` oder `src.*`, deren Datei im maßgeblichen Baum liegt
(`--std-path`, sonst die Installation; `cdc-spezifikation.md` Abschnitt 9).
Der Aufruf ist dann nicht `unbekannt`, sondern eine Annahme. Als Effekt zählt die
Angabe an der Deklaration, sonst die Angabe der Unit. Der Bericht nennt jede
Annahme mit einer Zeile `ASSUMED` und Pfad.

| Lage | Ergebnis, wenn sonst nichts `unbekannt` ist |
|---|---|
| jede Annahme mit Angabe, auch die Deskriptor-Annahme | `PASS (ASSUMED)` |
| mindestens eine ohne Angabe | `UNPROVEN` |

Eine Angabe wird nicht geprüft: Der Rumpf liegt außerhalb des Programms.

## Fremde `extern fn` mit Vertrag (#3686)

Eine fremde Bibliothek zählt erst mit einem Vertrag als beschrieben.
Der Vertrag steht in der Datei `--flow-trust=<Datei>` (`ifc-spezifikation.md` Abschnitt 10):

```
contract foo_add link=libfoo.so lib=libfoo.so sha256=<hex> abi=sysv64 params=2 owner=team-a effects=none
```

`effects=` nennt die Rechte, die der Aufruf braucht, als Liste genauer Rechtenamen.
`effects=none` heißt: kein Effekt. Ohne `effects=` bleibt der Aufruf `unbekannt`.

Der Vertrag gilt nur, wenn alles zutrifft:

- `link` und `params` passen zur Deklaration.
- Der Dateiname von `lib` beginnt mit `link`.
- Der SHA-256-Wert der Datei `lib` stimmt mit `sha256` überein.

Sonst bleibt der Aufruf `unbekannt`. Bei falschem Hash warnt `lyxc` mit `LYX-IFC-016`.
Unter `--flow` bricht ein falscher Hash weiterhin ab.

Die Rechte aus `effects=` zählen wie eigene Effekte: `@capabilities` muss sie nennen, `@forbid` gilt.
Das beste Ergebnis ist `PASS (ASSUMED)`. Der Bericht nennt Eigentümer und Hash.
`@no_heap` und `@no_network` gelten mit Vertrag nicht als bewiesen.

Ungeprüfte Annahmen:

- Die Bibliothek tut nur, was `effects=` nennt. Das gilt auch für ihre Konstruktoren und ihre eigenen Abhängigkeiten.
- Die Datei unter `lib=` ist die, die beim Start geladen wird. Das Programm prüft ihren Hash erneut (siehe unten).
- Konstruktoren laufen unter dem seccomp- und Landlock-Filter des Programms (#4132, siehe unten).

## Zeitpunkt der Installation (#4132)

Ein Programm mit `extern fn` installiert Landlock und seccomp in `DT_PREINIT_ARRAY`.
Der Lader führt diesen Eintrag vor den Konstruktoren der Bibliotheken aus.
Ein Konstruktor braucht deshalb dieselben Rechte wie `main`.
Fehlt ein Recht, beendet der Kernel das Programm mit `SIGSYS`.

Kennt der Lader `DT_PREINIT_ARRAY` nicht, installiert `main` beide Filter selbst.
Die Konstruktoren laufen dann ohne Filter.

Vor dem Filter laufen:

- IFUNC-Auflöser (sie laufen beim Relozieren),
- Konstruktoren einer Bibliothek, die mit `-z initfirst` gebunden ist.

Bei einem Bau mit Filter weist `lyxc` eine Bibliothek mit `contract`-Eintrag deshalb mit `LYX-IFC-016` ab,
wenn sie ein IFUNC-Symbol definiert, eine `IRELATIVE`-Relokation hat oder `DF_1_INITFIRST` setzt.
Die GNU-C-Bibliothek enthält IFUNC-Symbole.
Ein `contract`-Eintrag auf `libc.so.6` baut deshalb nur ohne Filter.
Nicht geprüft werden Bibliotheken ohne `contract`-Eintrag und die Abhängigkeiten einer Bibliothek.
Den Hash jeder Bibliothek mit `contract`-Eintrag prüft das Programm beim Start erneut (#4132).
Die Prüfung liest die Datei, die der Lader benutzt, und läuft vor den Konstruktoren.
Bei Abweichung meldet das Programm `lyx: Bibliothek weicht vom SHA-256 des Vertrags ab -- Abbruch` und endet mit 126.

Grenzen:

- Nur ausführbare x86-64-ELF. Für andere Ziele warnt `lyxc`.
- Nicht geprüft werden Bibliotheken ohne `contract`-Eintrag und die Abhängigkeiten einer Bibliothek.
- Geprüft wird die Datei nach dem Einblenden. Wer die Datei dazwischen austauscht, wird nicht erkannt.
- Kennt der Lader `DT_PREINIT_ARRAY` nicht, läuft die Prüfung erst in `main`, nach den Konstruktoren.
- Wird eine Bibliothek nach dem Bau gegen eine mit IFUNC oder `-z initfirst` getauscht, läuft deren Code vor der Prüfung.

## Fremder Code im Worker-Prozess (#3686)

Ohne Vertrag läuft die fremde Bibliothek in einem eigenen Programm, dem Worker.
`strict` weist den Worker dann mit `CDC004` ab. Übersetzen Sie ihn mit `@capabilities`, `--capability-profile=audit` und `--capability-report=<Datei>`.
Ein `audit`-Programm bricht nicht ab, wenn der Kern den Filter ablehnt.
Der Elternprozess bindet die Bibliothek nicht. Beide reden über `std.worker`:

- Elternprozess: `WorkerStart`, `WorkerCall` mit Frist, `WorkerStop`.
- Worker: `WorkerRecv`, `WorkerSend`.
- Ein Rahmen trägt höchstens `WK_MAX` Byte (1 MiB).

Antwortet der Worker nicht, falsch oder gar nicht mehr, beendet `std.worker` ihn.
Der Elternprozess bekommt einen Fehlerwert.

Der Elternprozess braucht diese Rechte:

```
@capabilities([process.exec(path: "/opt/app/worker"), io.fd, io.wait, process.signal, system.time, fs.read, fs.write])
```

`strict` lässt `process.exec` sonst nicht zu. Die Ausnahme gilt, wenn alles zutrifft:

- Jede Angabe `process.exec` hat nur `path:`.
- Zu jedem Pfad steht in `--flow-trust` ein Eintrag `worker <Pfad> sha256=<hex> report=<Datei> owner=<wer>`.
- Der Hash passt zur Datei.
- `report` ist der Capability-Bericht dieses Erzeugnisses und nennt einen installierten Filter.
- `fs.exec` ist nicht angegeben.

Das Ergebnis ist höchstens `PASS (ASSUMED)`.

Ungeprüfte Annahmen und Grenzen:

- Den Worker begrenzt nur sein eigener Filter. Beleg ist der Bericht; `lyxc` prüft den Filter im Erzeugnis nicht selbst.
- Konstruktoren der Bibliothek laufen unter dem Filter des Workers (#4132).
- Den Hash des Worker-Programms prüft `lyxc` beim Übersetzen, nicht `WorkerStart`. Die Bibliotheken des Workers prüft der Worker selbst beim Start, wenn er mit `contract`-Einträgen gebaut ist.
- Der Worker startet mit leerer Umgebung. `LD_LIBRARY_PATH` wirkt nicht; nennen Sie in `link` den vollen Pfad.
- `lyxc-capcheck` prüft Elternprozess und Worker getrennt (siehe „Worker prüfen“ unten).
- Nur Linux x86-64.

## LyxOS: Abbildung der Rechte (#3685)

`--target=lyxos` nimmt weder ein Profil noch `@forbid` an (`CDC006`). Für kein Recht ist die
Gleichwertigkeit nachgewiesen. Die Meldung nennt den Grund je verbotenem und je deklariertem Recht.

| Recht | CAPS-Bit | Kernrecht | Befund |
|---|---|---|---|
| `fs.read`, `fs.write` | 1, 2 | VFS | ein Bit erlaubt Lesen und Schreiben |
| `fs.create` | 4096 (`0x1000`) | FSCREATE | mkdir 139, rename 96, Name binden 176 |
| `fs.delete` | 8192 (`0x2000`) | FSDELETE | unlink 97, rename 96, Name lösen 177 |
| andere `fs.*` | keines | keines | nicht durchgesetzt |
| `network.*` | 4 | NET | ein Bit für alle Netzrechte, UDP 321 bis 326 eingeschlossen |
| `process.exec`, `process.fork` | 8 | EXEC, PROC | grob; Start über 91, 200, 215, 217 |
| andere `process.*` | keines | keines | nicht durchgesetzt |
| `ki.graph` | 32 | KIGRAPH | schreibende Graph-Aufrufe 2063 bis 2065 |
| `ki.embed` | 16 | keines | der Kern hat keinen Aufruf dafür (lyx-os `bdeaa7f`, `syscall_capability_class`); `--target=lyxos` warnt |
| `system.config` | 128 | CONFIG | Vollständigkeit nicht nachgewiesen |
| `hardware.block` | 64 | BLOCK | Vollständigkeit nicht nachgewiesen |
| `hardware.gpio`, `.i2c`, `.spi`, `.usb` | 256 | DEVICE | ein Bit für vier Rechte |
| `audio.mic` | 512 (`0x200`) | keines | der Kern hat keinen Aufruf für Aufnahme; `--target=lyxos` warnt |
| `audio.play` | 1024 | AUDIO | Vollständigkeit nicht nachgewiesen |
| `ui.notify` | 2048 | TOAST | Vollständigkeit nicht nachgewiesen |
| alle anderen | keines | keines | nicht durchgesetzt |

`rename` braucht `fs.create` und `fs.delete` zusammen, wie unter Linux.
`open` mit `O_CREAT` verlangt weiterhin nur VFS, nicht `fs.create`.
Programme ohne Manifest (ELF) sind unbeschränkt.
Ein LBF, das mit einem älteren `lyxc` gebaut wurde, trägt die Bits 4096 und 8192 nicht.
Übersetzen Sie es neu und deklarieren Sie `fs.create` oder `fs.delete`.

Die Kernseite steht in LyxOS in `kernel/ring3.lyx` und `kernel/lbf_exec.lyx`.
Ihre Wirkung prüft `tools/abnahme/rechte.sh` im LyxOS-Repository.
Der Lauf misst 96, 97, 139, 91, 215, 321 und 2063 im Gast.
Die übrigen Nummern sind nur am Kernquelltext belegt.

Für ein strenges Profil muss LyxOS:

1. jeder Nummer mit Wirkung ein Recht zuordnen,
2. VFS nach Lesen und Schreiben teilen und `O_CREAT` an `fs.create` binden.

`--target=lyxos-kernel` nimmt ebenfalls weder Profil noch `@forbid` an: Ein Kernel hat keinen Filter.

## Freigaberegel und Profile (#3669, #3672, #3677)

`--capability-profile=legacy|strict|audit`, Vorgabe `legacy`. Nur linux-x86_64, sonst `CDC006`.
Die Prüfung läuft, sobald ein Profil ungleich `legacy` oder ein `@forbid` vorliegt.
Sie läuft nach der Codeerzeugung und vor dem Schreiben: Ein Verstoß hinterlässt kein Erzeugnis.

| Befund | `legacy` | `strict` | `audit` |
|---|---|---|---|
| `CDC001` verbotener Effekt, mit Aufrufkette | Fehler | Fehler | Fehler |
| `CDC002` Erlaubnis gegen Verbot | Fehler | Fehler | Fehler |
| `CDC003` Effekt ohne Recht | keine Prüfung | Fehler | Bericht |
| `CDC004` Effekt unbekannt | Warnung, nur mit `@forbid` | Fehler | Bericht |

A ist die Vereinigung aller `@capabilities` der Wurzeldatei.
Immer erlaubt sind Konsole, `system.exit`, `system.memory.heap` und `system.memory.stack`.
Das anonyme `mmap` von `std.alloc` und `src.std.alloc` zählt als `system.memory.heap`.

`strict` zusätzlich:

- Die Sandbox wird auch ohne `@capabilities` installiert. Unter Landlock-ABI 3 bricht das Programm mit 126 ab.
- Nicht durchsetzbare Angaben sind Fehler (`CDC005`), ebenso `@capabilities(dynamic)` und `--capabilities=compat`.
- An `extern fn` bleiben `system.ffi` und `system.unsafe.ffi` eine Warnung.
- `grant` darf enger sein als die Deklaration der Unit. Geprüft werden die erreichbaren Effekte der Unit
  und ihrer Importe; bei `restrict` gilt `restrict` ∩ A.
- Erreichbare fremde `extern fn` und erreichbarer Assembler sind `CDC004` mit Aufrufpfad. `extern fn` aus dem
  vertrauten Baum bleiben Annahmen und stehen im Bericht.

Grenzen: `--compile-unit`, `--emit=obj` und `--shared` werden statisch geprüft, installieren aber keine
Sandbox für den Aufrufer. Bei `--compile-unit` fehlen die Speicheranforderungen des Codegens.
Alle Methoden importierter Units gelten als erreichbar.

## Prüfung am fertigen Code (#3674)

Nach der Codeerzeugung liest `src/frontend/cdc_artefakt.lyx` die Systemaufrufe des Erzeugnisses.
Der Lauf folgt Aufrufen und Sprüngen ab dem Programmstart und ab jeder erreichbaren Funktion.
Die Installationsblöcke der Sandbox bleiben aus.
Ob ein Recht eine Nummer deckt, beantwortet der seccomp-Filterbauer selbst.

| Stelle | Ergebnis |
|---|---|
| Nummer steht in der Grundlinie oder ist durch A oder E gedeckt | kein Befund |
| nur ein Recht aus `@forbid` deckt sie | `CDC001` |
| sonst | `CDC003` (`strict` Fehler, `audit` Bericht) |
| Nummer nicht lesbar, `int 0x80`, `sysenter` | `CDC004`, `UNPROVEN` |

`std.alloc` ruft für große Blöcke `madvise(MADV_HUGEPAGE)`. Diesen einen Hinweis erlaubt jeder Filter.
Unter `strict` und `audit` erlaubt er `madvise` mit jedem Hinweis.

## Laufzeit unter `strict` (#3678)

Scheitert die Installation der Sandbox, endet das Programm vor `main` mit 126. Das gilt bei:
Landlock-ABI unter 3, `landlock_add_rule`, `landlock_restrict_self`, `prctl` (seccomp) oder ein
deklarierter `path:`, den es nicht gibt. Fehlt ein Gerät eines Hardwarerechts, entfällt nur dessen Regel.

`strict` lehnt ab, was der Kern nicht durchsetzt (`CDC005`):

- `process.exec`: gestartete Programme sind nicht begrenzt.
- `host:` und `port:`: Diese Grenzen prüft ein Hilfsprozess ohne Filter.

Der Bericht nennt die deklarierten, die benötigten und die durchgesetzten Rechte getrennt.
Der Filter trägt die deklarierten Rechte; ein engerer Filter aus den benötigten entsteht nicht.
Threads erben Filter und Landlock-Regeln.

## Pfade und geerbte Deskriptoren (#3679)

Jedes `path:` wird eine eigene Landlock-Regel. Gibt ein Recht ohne Pfad dieselben Zugriffe frei,
ist das unter `strict` ein Fehler.

Der Compiler prüft nur wörtliche Pfade (`src/frontend/cdc_pfad.lyx`, #3682): absolut, ohne `..` und ohne
Escape, direkt oder über Parameter an den Systemaufruf gereicht. Liegt ein solcher Pfad außerhalb jedes
`path:` des Rechts, meldet `strict` den Fehler `CDC003` und `audit` eine Zeile. Verglichen wird je
Pfadkomponente: `/etc/myapp2` liegt nicht in `/etc/myapp`. Alle anderen Pfade nennt der Bericht
„statisch ungeklärt“. Die Grenze setzt der Kern.

Liegt ein `path:` unter einem anderen `path:` desselben Rechts, ist er wirkungslos (#3686).
Landlock vereinigt die Regeln, die breite Regel gilt also auch dort.
`strict` meldet dafür `CDC005`, `audit` eine Zeile und das Ergebnis `FAIL`.

Unter `strict` schließt das Programm beim Start alle Deskriptoren ab 3 (`close_range`).

| Fall | Stand |
|---|---|
| Symlink aus dem erlaubten Pfad hinaus | verweigert (Landlock prüft das Ziel), getestet |
| geerbter Deskriptor ab 3 | geschlossen, getestet |
| Deskriptor 0, 1, 2 | Annahme: Die Umgebung legt fest, worauf sie zeigen |
| Mount unterhalb eines erlaubten Pfads | gehört zum erlaubten Baum, nicht getestet |
| harter Verweis im erlaubten Pfad | gehört zum erlaubten Baum, nicht getestet |

## Entfernen (#3673)

Das Entfernen bleibt Opt-in über `--gc-functions`; ohne den Schalter ist das
Erzeugnis unverändert. Entfernt werden freie Funktionen samt ihren
Zeichenkettenliteralen, dazu Methoden, deren Name nirgends genannt wird (#3684).
Der VMT-Platz einer entfernten Methode zeigt auf einen Rumpf, der meldet und abbricht.
Immer behalten: `Create`, `Destroy`, die Operatormethoden, `Get`, `Set`, Zugriffsmethoden von
Eigenschaften, annotierte Methoden und beim Bibliotheksbau `pub`-Methoden. Eine Modulvariable
fällt weg, wenn ihr Anlegen ohne Wirkung ist und kein erreichbarer Rumpf sie
nennt; beim Bibliotheks- und Objektbau bleibt sie. Ein erreichbarer Aufruf wird nie entfernt: Fehlte der
Rumpf doch, bricht der Build mit `undefined function` ab.

## Artefaktprüfung (#3675)

`tools/effekt_artefakt.py` vergleicht die erreichbare Menge mit den Symbolen aus
`--map-file` und mit den Syscall-Stellen im Code. Ein fehlender Symbolname allein
beweist nichts, weil Inlining Code verlegt.

## Unabhängiger Prüfer `lyxc-capcheck` (#3681)

`make capcheck` baut den Prüfer. Das mit `make deb` gebaute Debian-Paket liefert ihn mit, `make package` nicht.

```
lyxc-capcheck --artifact <elf> --report <json> --policy <datei> [--require-pass] [--befehle]
```

Die Richtlinie legt fest, was erlaubt ist. Je Zeile steht ein Recht, wahlweise mit Pfad:

```
fs.read /etc
system.time
```

Exit-Code 0 heißt angenommen, 1 abgelehnt, 2 Aufruf- oder Lesefehler. Ohne Richtlinie prüft er nicht.

Er prüft am Erzeugnis: Hash gegen den Bericht, Systemaufrufe im Code, den installierten seccomp-Filter gegen die Richtlinie und die Landlock-Pfade.
Er verlangt außerdem, dass ein Installationsfehler den Start abbricht. Ein Build mit `audit` besteht darum nicht.
Er benutzt keine Analyse des Compilers. Gemeinsam ist nur der Befehlsdekodierer in `src/tools/disasm`.
Den Dekodierer prüft `tools/befehlsgrenzen.sh <elf> <liste>` gegen GNU `objdump`.
Die Liste ist die Ausgabe mit `--befehle`.
Exit-Code 0 heißt, dass `objdump` jeden gelesenen Befehl an derselben Stelle beginnt und beendet (#4132).

Grenzen:

- Er kennt die Rechte `system.exit`, `system.memory.heap`, `system.memory.stack`, `system.time` und `fs.read|write|create|delete|meta`. Jedes andere Recht lehnt er ab.
- Er verfolgt Sprünge und direkte Aufrufe. Bei einem indirekten Aufruf lehnt er ab, auch wenn der Compiler ihn auflösen konnte.
- Er prüft keine Signatur.

### Worker prüfen (#4132)

Prüfen Sie Worker und Elternprozess in zwei Läufen.

1. Bauen Sie den Worker mit `--capability-profile=strict` und `contract`-Einträgen für seine Bibliothek.
2. Schreiben Sie die Richtlinie des Workers. Sie enthält die Zeile `fremdcode` und die Rechte des Workers.
3. Schreiben Sie die Richtlinie des Elternprozesses:

```
process.exec /opt/app/worker
worker /opt/app/worker sha256=<hex>
io.fd
io.wait
```

Die Zeile `worker` steht nach der Zeile `process.exec` mit demselben Pfad.

Bei `fremdcode` verlangt der Prüfer:

- `DT_PREINIT_ARRAY`, damit der Filter vor den Konstruktoren steht.
- Keine `DT_INIT`, `DT_INIT_ARRAY`, `DT_FINI`, `DT_JMPREL`, `DT_REL` und `DT_TEXTREL`.
- Nur Relokationen vom Typ `GLOB_DAT`.
- Den Programmlader `/lib64/ld-linux-x86-64.so.2`.

Der Prüfer nimmt an und gibt aus oder setzt voraus:

- Der Proxy-Kindprozess läuft ohne Filter. Der Prüfer begrenzt nur die Nummern seiner Systemaufrufe. Er prüft nicht, welchen Pfad der Proxy startet.
- Die Bibliotheken des Workers prüft er nicht. Sie begrenzt nur der Filter des Workers.
