# Capability-Driven Compilation: Entwurfsentscheidungen (#3664)

Capability-Driven Compilation (CDC) soll erreichbare Rechte gegen eine Richtlinie prüfen.
Dieses Dokument entscheidet die offenen Punkte vor der Implementierung.
Der gemeinsame Rahmen steht in `docs/edp-rahmen.md`.
Zwei Kurzformen: Aufrufe fremder Bibliotheken (FFI) und die versionierte Kernelschnittstelle (ABI).

Status: Entwurf, Fachprüfung offen.
`@forbid`, `--capability-profile` und die Freigaberegel sind umgesetzt (#3667, #3669, #3672, #3677, siehe `docs/cdc-effekte.md`).

Gemessen mit lyxc 1.3.15A, Quellstand d0e43ca96, Linux x86-64, Kernel 7.0.

Spalte „Herkunft“: **Nutzer** heißt Entscheidung vom 2026-12-26.
**Entwurf** heißt Entwurfsentscheidung dieses Dokuments.

## 1. Bestand, auf dem die Entscheidungen beruhen

| Beobachtung | Messung |
|---|---|
| Ohne `@capabilities` installiert das Programm keinen seccomp-Filter | `strace -e trace=prctl,seccomp` zeigt keine Aufrufe |
| `grant [fs.read]` mit `import std.fs` bricht ab | `grant fuehrt nicht, was das Modul deklariert: fs.create` |
| `import std.fs` ohne `grant` übersetzt | nur Warnungen |
| `restrict` prüft seit #3816 die Deklaration | `docs/cdc-registry.md` |
| Zwei `@capabilities` in Folge: das erste entfällt ohne Meldung | `fs.read` fehlt im Bericht, `open` zum Lesen schlägt fehl |
| `system.memory.heap` lässt sich deklarieren | übersetzt, obwohl `docs/capabilities.md` „nicht deklarierbar“ sagt |
| `network` und `fs.mutate` sind keine Namen | `unbekannte Capability` |
| `--effects` meldet FFI als `unbekannt` | `UNPROVEN extern-Aufruf (FFI) 'getpid'` |
| `--capability-profile` gibt es nicht | `unbekannter Schalter` |

## 2. Grammatik und Position von `@forbid`

Entwurfssyntax:

```ebnf
ForbidAttr     = "@forbid" "(" "[" ForbidName { "," ForbidName } "]" ")" ;
ForbidName     = CapabilityName | GroupName ;
```

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Form | nur Listenform; `@forbid(network)` ist ein Fehler | eine Form, eindeutig zu verarbeiten | Nutzer |
| Argumente wie `path:` | nicht erlaubt | ein Verbot gilt ganz; Teilverbote brauchen Pfadprüfung | Entwurf |
| Position | Dateikopf: nach `unit`, vor dem ersten `import` und der ersten Deklaration | die Wirkung ist programmweit | Entwurf |
| Doppelte Angabe in einer Datei | Fehler `CDC005` | das zweite `@capabilities` verdrängt heute das erste | Entwurf |
| `@forbid` in importierter Unit | gilt zusätzlich, Vereinigung für das Programm | ein Verbot kann nur verschärfen; Ignorieren wäre stilles Verhalten | Entwurf |
| Unbekannter Name | Fehler `CDC005` in jedem Profil | keine stille Wirkungslosigkeit | Entwurf |

## 3. Profile und Schalter

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Schalter | `--capability-profile=legacy\|strict\|audit`, Vorgabe `legacy` | bestehende Builds ändern sich nicht | Nutzer |
| `legacy` | bytegleiches Erzeugnis wie ohne Schalter | Opt-in | Nutzer |
| `audit` | `CDC003` und `CDC004` nur im Bericht; Verletzungen von `@forbid` bleiben Fehler | Einführung ohne Risiko, ohne einen Vertrag im Quelltext aufzuheben | Entwurf |
| `--capabilities=compat` | schaltet nur die Laufzeitdurchsetzung ab, kein Profil; Name bleibt | `compat` heißt heute „kein seccomp und kein Landlock“ | Entwurf |
| `strict` mit `compat` | Fehler | `strict` verlangt Durchsetzung | Entwurf |
| zwei verschiedene Profilangaben | Fehler | ein späterer Schalter darf nicht still herabstufen | Entwurf |

Wirkung je Befund:

| Befund | `legacy` | `strict` | `audit` |
|---|---|---|---|
| `@forbid` verletzt (`CDC001`) | Fehler | Fehler | Fehler |
| Widerspruch Erlaubnis gegen Verbot (`CDC002`) | Fehler | Fehler | Fehler |
| Effekt ohne Recht (`CDC003`) | wie heute | Fehler | Bericht |
| Effekt `unbekannt` (`CDC004`) | Warnung, nur mit `@forbid` | Fehler | Bericht |

`@forbid` wirkt in jedem Profil. Kein Schalter hebt eine Angabe im Quelltext auf.
Grund: Wer die neue Angabe schreibt, hat sich entschieden.
Kein heutiges Programm enthält sie, also bleibt `legacy` bytegleich.

## 4. Startrechte R

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Ohne Deklaration | A ist leer; R enthält Programmende und Konsole (stdout/stderr) | so entschieden | Nutzer |
| Implizites `write` | zählt als Effekt `konsole` nur auf Deskriptor 1 und 2 | Deskriptor 1 und 2 sind Teil der Umgebung | Nutzer |
| Bericht | R steht immer im Bericht | der Anwender muss sie sehen | Nutzer |
| Implizite Rechte `system.memory.heap` und `system.memory.stack` | gelten ohne Deklaration als Laufzeitgrundlinie, nicht als Teil von R | sie sind laut `docs/capabilities.md` immer aktiv; ein Programm mit `StrConcat` braucht Heap | Entwurf |
| Startaufrufe wie `mmap`, `getrandom`, `prlimit64` | stehen als Grundlinie im Bericht, nicht in R | sie laufen vor `main` (`docs/cdc-effektquellen.md`) | Entwurf |
| `@forbid` auf ein implizites Recht | wirkt; `@forbid([system.memory.heap])` ist zulässig | ein Verbot hat Vorrang | Entwurf |
| Lesen von Deskriptor 0 | zählt als `fs.read` | der seccomp-Filter gibt `read` in der Grundlinie nicht frei (Abbruch mit `SIGSYS`) | Entwurf |

Freigaberegel: E ohne die impliziten Rechte liegt in A ∪ R.
E schneidet F nicht. A schneidet F nicht, nach Expansion der Gruppen.

## 5. Taxonomie und Versionierung

Entscheidung (Nutzer): Es gibt die Gruppen `network` und `fs.mutate`, versioniert.

Mitglieder (Entwurf), einzeln aufgezählt und aus der Registry geprüft:

| Gruppe | Version | Mitglieder |
|---|---:|---|
| `network` | 1 | `network.tcp.bind`, `network.tcp.connect`, `network.udp.bind`, `network.udp.connect`, `network.unix`, `network.raw` |
| `fs.mutate` | 1 | `fs.write`, `fs.create`, `fs.delete`, `fs.perm`, `fs.xattr` |

| Punkt | Entscheidung | Grund |
|---|---|---|
| Expansion | Liste im Compiler, keine Präfixregel | eine Präfixregel vergibt Rechte zu weit (#1823) |
| Neue Mitglieder | neue Gruppenversion | ein Nachweis darf sich nicht still ändern |
| Version im Bericht | Gruppenname mit Version | der Prüfer braucht den Umfang |
| `fs.meta`, `fs.read`, `fs.exec` | nicht in `fs.mutate` | sie ändern keine Dateien |
| `rename` | gedeckt durch `fs.create` und `fs.delete` | beide Rechte sind dafür nötig |
| `fs.xattr` | in `fs.mutate`, obwohl er auch liest | der Name trennt Lesen und Setzen nicht |
| beschreibbare Abbildung | als `fs.write` erfasst | `docs/cdc-effekte.md` |

Herkunft dieser Tabellen: Gruppen **Nutzer**, Mitglieder und Regeln **Entwurf**.
Die Gruppen sind umgesetzt (#3668). Der Bericht nennt Gruppe und Version.

## 6. Plattformanforderungen von `strict`

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Ziel | x86-64 Linux; andere Ziele werden laut abgewiesen (`CDC006`) | siehe `docs/edp-rahmen.md`, Abschnitt 7 | Nutzer |
| Ohne Landlock | Abbruch beim Start, auch ohne `path:` | eine fehlende Durchsetzung darf nicht still entfallen | Nutzer |
| Mindest-ABI | Landlock-ABI 3 | erst ab ABI 3 beschränkt Landlock das Kürzen von Dateien | Entwurf |
| ABI-Abfrage | Startcode muss die gemeldete Version vergleichen | heute prüft er nur, ob die Abfrage negativ ist | Entwurf |

Heute bricht nur ein Programm mit `path:` oder Hardwarerecht beim Start ab (#3815).
`/usr/include/linux/landlock.h` sagt zu `LANDLOCK_ACCESS_FS_TRUNCATE`:
„available since the third version of the Landlock ABI“.
Welche Kernelversion ABI 3 liefert, ist hier nicht geprüft. Auf einem alten Kernel ist nichts gemessen.
Die Masken führen `TRUNCATE` inzwischen; unter ABI 3 nimmt der Startcode das Bit heraus.
Unter `strict` bricht das Programm unter ABI 3 vor `main` ab (Rückgabewert 126).

## 7. `grant` und `restrict`

Entscheidung (Nutzer): Die Änderung gilt nur unter `strict`. Die anderen Profile bleiben bytegleich.

| Fall | `legacy` und `audit` | `strict` (Entwurf) |
|---|---|---|
| `grant` enger als die Unit-Deklaration | Fehler | erlaubt, wenn die erreichbaren Effekte des Imports im `grant` liegen |
| erreichbarer Effekt außerhalb des `grant` | Lauf endet mit `SIGSYS` oder unbemerkt | Fehler `CDC003` |
| Import ohne `grant` | Warnung | erreichbare Effekte müssen in A ∪ R liegen, sonst Fehler `CDC003` |
| `restrict` | Deklaration muss in der Liste stehen (#3816) | erreichbare Effekte müssen in `restrict` ∩ A liegen |

Gründe:

- Ein `grant` gilt für den Import und alles, was er importiert (`docs/capabilities.md`, 5.4).
- Die Deklaration ist eine Obergrenze. Sie gibt kein Recht.
- Eine breite Deklaration wie bei `std.fs` darf eine enge Nutzung nicht verhindern.
- Ein vergessenes Recht in der Deklaration darf keine Lücke öffnen.

Regressionstests gehören zu #3669. Ohne Schalter muss das Erzeugnis bytegleich sein.

## 8. Bibliotheken

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Wurzeln | alle zugesagten Exporte | eine Anwendung kann jeden Export aufrufen | Nutzer |
| Bestand | `--compile-unit`, `--shared` und `--emit=obj` nehmen jede `pub`-Funktion als Wurzel | `docs/cdc-effekte.md` | Entwurf |

## 9. `std.*` und `src.*` als FFI-Herkunft

Entscheidung (Nutzer): Das Vertrauen bleibt. Jede Stelle steht im Bericht.

| Punkt | Entscheidung | Grund | Herkunft |
|---|---|---|---|
| Vertrauen | nach Herkunft der Datei (`src/herkunft.lyx`), nicht nach Namen | ein Verzeichnis `std/` neben der Quelle darf nichts gewinnen | Entwurf |
| Vertraute `extern fn` mit eigener Angabe | die Angabe zählt als Effekt, Nachweisart `ASSUMED` | sonst lehnt `strict` die Bibliothek ab | Entwurf |
| ohne eigene Angabe, Unit mit `@capabilities` | die Unit-Angabe zählt als Effekt, `ASSUMED` | die Unit erklärt damit ihren Bedarf | Entwurf |
| ohne beides | kein Abbruch; Bericht mit `ASSUMED`, Effekt „nicht angegeben“; `@forbid` meldet für diese Stelle `UNPROVEN` in der Zusammenfassung, ohne `CDC004` | die Vertrauensentscheidung gilt; die Lücke bleibt sichtbar | Entwurf |
| fremde `extern fn` | Effekt `unbekannt` | unverändert | Entwurf |

Zählung in `std/` und `src/std/` (Skript über die Quelltexte, Quellstand d0e43ca96):
619 `extern fn`, davon 18 mit eigener Angabe.
Von den übrigen stehen 85 in Units mit `@capabilities` und 516 in Units ohne.
Die 516 sind damit die Hauptlücke. Ein `strict`-Nachweis mit ihnen bleibt eine Annahme.
Die Freigabeprüfung (#3756) kann solche Annahmen ablehnen.

## 10. Reichweite von `@forbid`

Entscheidung (Nutzer): `@forbid` gilt nur für erreichbaren Code.
Die bloße Erwähnung ist erlaubt.
Grund: Die Prüfung läuft auf dem Aufrufgraphen, der den Code auch erzeugt.

Grenze: Alle Methoden importierter Units gelten als erreichbar (`docs/cdc-effekte.md`).
Deshalb sind Fehlalarme möglich.

## 11. Diagnosecodes

Ein Code je Ursache, damit ein Werkzeug die Abhilfe ohne Textvergleich findet.

| Code | Bedeutung |
|---|---|
| `CDC001` | verbotener Effekt erreichbar, mit Aufrufpfad |
| `CDC002` | Widerspruch zwischen Erlaubnis und Verbot |
| `CDC003` | erreichbarer Effekt ohne Recht |
| `CDC004` | Effekt `unbekannt` |
| `CDC005` | ungültige Angabe: Name, Form, Position, Doppelung |
| `CDC006` | Ziel für das Profil nicht unterstützt |

Herkunft: Familie **Nutzer**, einzelne Nummern **Entwurf**.

## 12. Testfälle nach Ausbaustufe

Stufe 1 sind die Pakete #3667 bis #3683, Stufe 2 die Pakete #3684 bis #3686.

### Pilotmatrix (Konzept, Abschnitt 18)

| Fall | Stufe | Paket |
|---|---:|---|
| Lesen im erlaubten Verzeichnis | 1 | #3678, #3679, #3682 |
| Lesen außerhalb (statisch und zur Laufzeit) | 1 | #3679, #3682 |
| erreichbares `WriteFile` bei Verbot | 1 | #3672, #3682 |
| unbenutztes `WriteFile` wird entfernt | 1 | #3673, #3675 |
| unbekannter Funktionszeiger | 1 (Abweisung), 2 (Zielmengen) | #3672, #3684 |
| fehlende Landlock-Unterstützung | 1 | #3678 |
| manipuliertes Artefakt | 1 | #3680, #3681 |

### Compiler-, Artefakt- und Laufzeitfälle (Konzept, Abschnitt 11)

| Fall | Stufe | Paket |
|---|---:|---|
| reiner Code mit Laufzeitstart | 1 | #3682 |
| Lesen mit Pfad und Metadatenrecht | 1 | #3682 |
| Schreibfunktion unbenutzt oder erreichbar | 1 | #3672, #3673 |
| Gruppen, unbekannte Namen, Widersprüche | 1 | #3668, #3669 |
| Rekursion und Initialisierer | 1 | #3671 |
| Generika, indirekte Aufrufe, Threads | 2 | #3684 |
| dynamische Flags, FFI, Assembler | 1 | #3677 |
| fehlende Registry-Zuordnung | 1 | #3670 |
| Symbole und Linker-Map | 1 | #3675 |
| inlinierte Effekte nach Optimierung | 1 | #3674 |
| Differenztests und Fuzzing | 1 | #3682 |
| Pfadgrenzen, Symlinks, geerbte Deskriptoren | 1 | #3679 |
| Netz, Prozessstart, FFI je Profil | 1 | #3677, #3682 |
| Sandbox-Installation scheitert | 1 | #3678 |
| LyxOS-Abbildung | 2 | #3685 |

## 13. Abnahme von #3664

| Lieferumfang | Abschnitt |
|---|---|
| Grammatik und Position von `@forbid` | 2 |
| Profilnamen, Schalter, Verhältnis zu `compat` | 3 |
| Menge R mit implizitem `write` | 4 |
| Taxonomie und Versionierung | 5 |
| Plattformanforderungen | 6 |
| Änderung der `grant`-Semantik | 7 |
| Bibliotheken | 8 |
| `std.*`/`src.*` im strengen Profil | 9 |
| Reichweite von `@forbid` | 10 |

Offene Punkte für neue Issues:

1. Erledigt: doppeltes `@capabilities` ist `CDC005`.
2. Erledigt: die Referenz nennt `system.memory.heap` deklarierbar.
3. Erledigt: `TRUNCATE` steht in der Maske, `strict` bricht unter Landlock-ABI 3 ab (#3669).
4. `std/`: Capability-Angaben für `extern fn` ohne Angabe ergänzen. `--effects` meldet sie als `ASSUMED`.
5. Erledigt: die drei Lücken in `docs/edp-rahmen.md`, Abschnitt 3, sind geschlossen.
