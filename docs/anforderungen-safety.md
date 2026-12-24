# Anforderungen an die Safety-Mittel

Stand: 1.2.62A · Issue: #2921

Diese Datei ist **kein** DOORS-Ersatz und beschreibt nicht die Sprache. Sie
fuehrt allein fuer die Safety-Mittel (`@redundant`, `@integrity`,
`@flight_crit`, `@wcet`, `@stack_limit`, `@dal`, `--verify-tmr`,
`--mcdc-struktur`, `.meta_safe`) nummerierte, **einzeln verifizierbare**
Anforderungen auf.

## Warum es diese Ebene gibt

Nach DO-330 sind `@wcet`, `@stack_limit`, `@flight_crit` und `--verify-tmr`
**Criterion-2**-Werkzeuge (sie wuerden eine Verifikation ersetzen und koennten
einen Fehler uebersehen), also TQL-4. Die Qualifizierung verlangt
Tool-Anforderungen und Tests **gegen diese Anforderungen**. Vorhanden waren
bisher Sprachspezifikation (`ebnf.md`) und Arbeitsplaene (`work/*.md`), aber
keine Ebene dazwischen: jeder Test prueft damit das aktuelle Verhalten, nicht
eine Zusage — und ist als Nachweis nicht verwertbar.

## Gebrauch

- Jede Anforderung hat eine Nummer, die sich nicht aendert. Wird eine
  Anforderung falsch, wird sie **ersetzt** (neue Nummer) und die alte als
  `ZURUECKGEZOGEN` mit Grund stehen gelassen — wer eine Nummer in einem Test
  liest, muss sie wiederfinden.
- Die Spalte **Nachweis** nennt die Datei, die sie prueft. Steht dort `—`, ist
  die Anforderung **nicht** nachgewiesen; das ist eine Aussage, kein Versehen.
- Ein neuer Test zu einem Safety-Mittel traegt die Nummer im Namen der Pruefung
  oder im Kommentar. Umgekehrt verweist der Attributkommentar im Codegen auf
  die Nummer. Dann ist die Kette in **beide** Richtungen pruefbar.
- Was die Mittel ausdruecklich NICHT zusagen, steht in `ebnf.md` 20.2 — eine
  Anforderung, die dort als Nicht-Eigenschaft steht, gehoert hier nicht hin.

## SR-TMR — `@redundant` (TMR)

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-TMR-01 | Eine `@redundant`-Variable wird dreifach abgelegt. | — nicht nachgewiesen: `tests/tmr_test.lyx` prueft den Wert-Rundlauf (Initialisierung, Zuweisung, mehrere Variablen), nicht die Ablage. Ein Wert, der einfach abgelegt waere, erfuellte jede dieser Pruefungen |
| SR-TMR-02 | Ein Lesezugriff liefert den Mehrheitswert aus den drei Kopien. | — nicht nachgewiesen: eine Kopie gezielt zu verfaelschen braucht einen Adress-Operator, den es nicht gibt (Vermerk im Kopf von `tests/tmr_test.lyx`). Nachweisbar waere es am ERZEUGNIS (drei Lesezugriffe und ein Vergleichspaar je Lesestelle) |
| SR-TMR-03 | Bei 2:1 wird die Minderheit auf den Mehrheitswert geheilt. | — nicht nachgewiesen, derselbe Grund wie SR-TMR-02 |
| SR-TMR-04 | Bei drei verschiedenen Werten (1/1/1) wird **kein** Wert geliefert, sondern ein Fehlerzustand hergestellt. | — offen, #2912 (heute wird still Kopie B genommen und der Doppelfehler geloescht) |
| SR-TMR-05 | Jede Umgehung des Voters wird gemeldet; unter `--verify-tmr` als Fehler. | `tests/verify_tmr_test.sh` |
| SR-TMR-06 | Die drei Kopien liegen nicht unmittelbar hintereinander, damit ein gemeinsamer Ausfallmodus (benachbarte Zellen, eine Cachezeile) ausgeschlossen ist. | — offen, #2916 |
| SR-TMR-07 | Korrigierte 2:1-Faelle und erkannte Doppelfehler sind zur Laufzeit abfragbar. | — offen, #2914 |
| SR-TMR-08 | `@redundant` ist auf **jedem** Ziel entweder umgesetzt oder ein harter Fehler, nie eine stille Nicht-Operation. | `tests/flight_crit_luecken_tanz3_test.sh` (#2913: macos-arm64 weist ab), `tests/speicherregionen_2908_test.sh` (arm64, riscv64, lyxos, wasm32 umgesetzt), `tests/tmr_frei32_4028_test.sh` (arm-cm, xtensa) |
| SR-TMR-09 | Ein periodischer Sweep (`--tmr-sweep=schleife`) heilt eine verfaelschte globale Kopie und die Kopien der `@redundant`-Lokalen im Gueltigkeitsbereich der Schleife ohne Funktionseintritt dazwischen; ohne Schalter bleibt sie verfaelscht. Das Intervall ist in Schleifendurchlaeufen gezaehlt, nicht in Zeit, und nicht aus einer SEU-Rate hergeleitet; es ist mit `--tmr-sweep-periode=N` einstellbar (Standard 1024, 1..2147483647). Vektorisierte Schleifen sweepen am Eintritt der Vektorfassung, nicht je Block. | `tests/tmr_sweep_schleife_2923_test.sh` (Intervall-Abnahme, Gegenprobe, Eintritt heilt nicht). `tests/tmr_sweep_lokal_3288_test.sh` (Lokale, Gueltigkeitsbereich, Bilanz). `tests/tmr_sweep_periode_3447_test.sh` (Periode 7 heilt am 7. Check, Periode 8 nicht; Abweisung). `tests/tmr_sweep_vektor_3447_test.sh` (Vektoreintritt heilt). Auf arm64, riscv64, lyxos, wasm32, arm-cm und xtensa heilt der Sweep die Lokalen und die `@redundant`-Modulvariablen in Regionen, `tests/tmr_sweep_ziele_3487_test.sh`. Offen: Herleitung von N aus der SEU-Rate (Durchlaufzeit zur Uebersetzungszeit unbekannt) |
| SR-TMR-10 | Mit `--tmr-pruefbits` werten `TmrGekippt()` und der Sweep die CRC-8-Bytes je Kopie aus; der Sweep frischt sie beim Heilen auf. Ein verfaelschtes CRC-Byte bei intaktem Wert wird erkannt. | `tests/tmr_pruefbits_sweep_2911_test.sh` (CRC-Byte 0 -> erkannt, nach Sweep 173). Offen: lokale Variablen, Strukturbericht LF-08 |
| SR-TMR-11 | `tmr_upgrade(x)` macht eine lokale skalare Variable nachtraeglich zu `@redundant`; davor liest der Code ungeschuetzt, danach ueber den Voter. Nur Oberebene, nur x86-64, ohne `@x` auf die Variable. | `tests/tmr_upgrade_2909_test.sh` (Lesezaehlung vor/nach dem Upgrade, 7 Ablehnungen). Offen: globale Variablen; Pruefung ungeschuetzter Rueckgaben/Uebergaben: siehe SR-TMR-12 Typattribut steht aus) |
| SR-TMR-12 | Unter `--verify-tmr` ist eine ungeschuetzte Weitergabe eines `@redundant`-Namens ein Fehler mit Quellzeile und Exit 1: `return k;` und jeder Aufruf mit dem blossen Namen als Argument (Builtins wie `PrintLn` und Benutzerfunktionen, auch wenn sie klein sind). Ausgenommen: `is_tmr` und `tmr_upgrade`. Ohne `--verify-tmr` ist die Pruefung ein Leerlauf: der Erzeugnis-Code bleibt byte-gleich. Kein neues Typattribut (LF-05 ist damit auf den Schalter gelegt, nicht auf den Typ). | `tests/tmr_abnahme3_2909_test.sh` (8 PASS). Sweep: in den `.lyx`-Dateien von std/, tests/, examples/ enthalten nur drei `@redundant` (keine aendert sich); in den Shell-Tests fahren vier Suiten `--verify-tmr` (verify_tmr, tmr_ir_lokal, tmr_upgrade, tmr_abnahme3), alle gruen; die uebrigen `@redundant`-Tests laufen ohne den Schalter und sind per Konstruktion unberuehrt. Offen: Markierung ausdruecklich geprueft weiterzugebender Funktionen, Pruefung der Schleifenvariablen |

| SR-FN-01 (#2911 LF-05/06/07) | `FunktionenPruefen()` vergleicht den CRC-32 (IEEE, wie `cg_crc32`; das Lastenheft nennt MD5 nur als Beispiel) jeder einbezogenen Funktion mit dem Referenzwert aus der Erzeugung und liefert die Zahl der jetzt abweichenden Funktionen; jeder Aufruf erhoeht `fn_abweichungen_zaehler` (std.safety, gesaettigt bei int64-Maximum). `FunktionenUeberwacht()` liefert den Umfang. Nur x86-64 linux; arm64/riscv und win64 brechen laut ab (win64: der Lader verschiebt Code per PE .reloc, die Pruefsumme waere falsch). | `tests/fn_integritaet_2911_test.sh` (Bitkipp auf der Platte: 1 Abweichung, kumuliert 1, 2; Umfang +1 je Funktion; Saettigung MAX-2, MAX-1, MAX; Register am Aufrufort; win64 und arm64 laut) |
| SR-FN-02 (#2911 LF-08) | `IntegritaetAuswerten(TmrGekippt())` liefert in EINEM Aufruf die Zustaende der TMR-Globalen und der Code-Integritaet (`Integritaetsbericht`). Die TMR-Zahl kommt vom Aufrufer, weil `TmrGekippt()` die Globalen der Einheit zaehlt, in der es steht. | `tests/fn_integritaet_2911_test.sh` (Bericht, gemischt: tmrGekippt 1, fnAbweichend 1) |
| SR-TMR-13 (#3288) | Die Basis der drei Kopien jeder globalen `@redundant`-Variable liegt auf einer durch 8 teilbaren Adresse, auch wenn davor ein Datenfeld ungerader Laenge steht. | `tests/tmr_basis_ausrichtung_3288_test.sh` (Seed rot, neu gruen; Basis im RW-Segment des Erzeugnisses) |
| SR-TMR-14 (#2911 LF-04) | `TmrAktiv()` liefert die Zahl der `@redundant`-Globalen der aufrufenden Einheit (wie `TmrGekippt()` nur diese Einheit; Lokale nicht enthalten). `IntegritaetAuswerten(TmrGekippt(), TmrAktiv())` uebergibt sie in `Integritaetsbericht.tmrAktiv`. x86-64 linux; arm64/riscv brechen laut ab. | `tests/tmr_aktiv_2911_test.sh` (0, 1, 3 Variablen; Bericht; arm64 laut) |
| SR-TMR-15 (#2911 LF-03) | Eine 1/1/1-Lage (drei verschiedene Kopien) bricht den Prozess ab (Meldung auf stderr, exit 1), im Voter wie im Sweep. Ein Zaehler dafuer wuerde nie gelesen: der Prozess endet beim ersten Fall. Die Ereignisse sind damit die Abbruchmeldung, kein Zaehlerstand. | Befund, kein Zaehler; gemessen in `folge.md` (r4) |

Nicht messbar am Host oder bewusst ausserhalb (benannt, nicht stillschweigend):
- LF-09 nennt u64 nur als Beispiel ("z. B."). Umgesetzt: int64 mit Saettigung bei 2^63-1; ein Zaehlerstand oberhalb 2^63-1 ist nicht darstellbar, der Zaehler bleibt dort stehen statt zu ueberlaufen.
- LF-03 (unaufloesbare Konflikte 1/1/1) haengt an #2912; unaufloesbare Konflikte werden nicht gezaehlt.
- LF-04 (aktive TMR-Zahl zur Laufzeit) ist nicht umgesetzt; die Zahl zur Uebersetzungszeit (`tmrVarCount`) existiert.
- Die Funktionstabelle liegt im beschreibbaren Datenbereich und ist nicht gegen Verfaelschung geschuetzt (kein Dreifachspeicher). Wird die Tabelle allein veraendert, meldet die Pruefung falsch; wird Code und Tabelle gemeinsam veraendert, bleibt die Abweichung verdeckt.
- Die Pruefung laeuft gegen den Speicher, nicht die Datei: ein Angreifer, der Code und Tabelle im Speicher gemeinsam aendert, bleibt unentdeckt. Kein Zielprofil (LNF-04) und kein Zeitbudget (LNF-01) am Host gemessen.
- LNF-02 (Atomaritaet gegen Unterbrechungen) wird nicht modelliert: Einfadenbetrieb.
- LyxOS-Ziel mit PT_LYXRELOC: der Kern kann Code-Bytes verschieben (Basis != CG_ELF_BASE). Die Pruefsumme gilt dort nur bei unverschobenem Lauf. Nicht gemessen, nicht gesperrt: offen (siehe folge.md).

## SR-FC — `@flight_crit`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-FC-01 | Der Prolog loescht die MXCSR-Masken fuer *invalid* und *divide-by-zero*, der Epilog stellt den alten Wert wieder her. | `tests/flight_crit_test.sh` |
| SR-FC-02 | Eine entstehende NaN loest SIGFPE aus; der Handler nennt das Attribut und den Funktionsnamen und endet mit 134. | `tests/flight_crit_test.sh` |
| SR-FC-03 | Die Zusage gilt dynamisch, also auch fuer alles, was die annotierte Funktion ruft. | `tests/flight_crit_transitiv_test.sh` |
| SR-FC-04 | Eine Allokation im Geltungsbereich wird gemeldet — **jede**, unabhaengig vom Namen des Builtins und ueber Unit- und Methodengrenzen hinweg. | teilweise `tests/flight_crit_heap_test.sh`; offen #2925, #2926, #2928 |
| SR-FC-05 | Die Pruefung bricht nicht ab, auch nicht bei grossen Aufrufgraphen; eine Grenze wird gemeldet, nicht stillschweigend ueberschritten. | — offen, #2927 (ab 511 Funktionen plus Rekursion SIGSEGV) |
| SR-FC-06 | Die Panikmeldung nennt den Namen der Funktion, in der die Ausnahme entstand, und nur dort. | — offen, #2929 (Meldung nennt `@flight_crit` auch ausserhalb, mit leerem Namen) |
| SR-FC-07 | Zugesagt sind NaN und Division durch 0. Ueberlauf, Unterlauf und Ungenauigkeit bleiben maskiert (`ebnf.md` 20.1). Was `ebnf.md` zusagt und was trappt, muss uebereinstimmen. | — offen, #2929 (Ueberlauf-Inf trappt nicht, `ebnf.md` nennt "NaN oder Inf") |

## SR-WCET — `@wcet`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-WCET-01 | Die Schranke zaehlt ITERATIONEN, kumulativ ueber geschachtelte Schleifen; sie ist keine Zeit- und keine Zyklenschranke (`ebnf.md` 20.2). | `tests/wcet_test.sh` |
| SR-WCET-02 | Nicht abzaehlbare Konstrukte (berechnete Grenzen, `repeat/until`, C-artiges `for`, Rekursion, Aufruf ohne eigene Schranke) sind ein **harter Fehler**, kein stiller Durchlass. | `tests/wcet_test.sh` |
| SR-WCET-03 | Traegt der Gerufene selbst `@wcet`, geht dessen Schranke in die Summe ein. | `tests/wcet_test.sh` |

## SR-SL — `@stack_limit`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-SL-01 | Die Rahmengroesse der annotierten Funktion wird gegen die Schranke in Bytes geprueft. | `tests/stack_limit_test.sh` |
| SR-SL-02 | Eine annotierte Funktion darf nicht rekursiv sein, auch nicht indirekt ueber den Aufrufgraphen. | `tests/stack_limit_test.sh` |
| SR-SL-03 | Die Summe entlang der Aufrufkette wird geprueft, nicht nur der Einzelrahmen. | — offen, #2919 |

## SR-INT — `@integrity` und `.meta_safe`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-INT-01 | `.meta_safe` traegt die Seitenhashes des Codes; `MetaSafeVerify` rechnet ueber die DATEI, `MetaSafeVerifyMemory` ueber die geladenen Seiten. | `tests/meta_safe_test.lyx` (unversehrtes Erzeugnis, CRC-Testvektoren). Der verfaelschte Fall ist nicht geprueft |
| SR-INT-02 | Die Hashtabelle liegt im Format v2 dreifach vor; gelesen wird per Mehrheitsentscheid, und drei verschiedene Kopien sind ein EIGENER Fall (-3), kein Rueckfall auf die erste. | — nicht nachgewiesen: `tests/meta_safe_test.lyx` prueft CRC-Testvektoren, `MetaSafeVerify() == 0` am unversehrten Erzeugnis und `GetPageHash`; der Fall dreier verschiedener Kopien kommt darin nicht vor |
| SR-INT-03 | Schreiber und Leser bestimmen den Codeoffset auf **demselben** Weg; eine feste Zahl ist unzulaessig. | — offen, #2915 (Leser liest 176 fest, Schreiber bekommt ihn seit #2144 dynamisch) |
| SR-INT-04 | Das Verfahren ist CRC32 (IEEE 802.3) und beantwortet SEU-Erkennung, nicht Authentizitaet (`ebnf.md` 20.2). | `ebnf.md` 20.2, `COMPILER_MANUAL.md` 6.2a |
| SR-INT-05 | `@integrity` ist auf jedem Ziel entweder umgesetzt oder ein harter Fehler (#1917). | `tests/integrity_test.sh` |

## SR-DAL — `@dal`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-DAL-01 | Die Stufe wird auf ihre Argumentform geprueft; unbekannte Stufen werden abgewiesen. | `tests/attribute_test.sh` (`@dal(Z)` abgewiesen, `@dal(A)` angenommen) |
| SR-DAL-02 | Die Stufe erbt entlang des Aufrufgraphen: eine von DAL A gerufene Funktion ist mindestens DAL A. | — offen, #2918 |
| SR-DAL-03 | `@dal` weist **nichts** nach und wird als Vermerk gemeldet (`ebnf.md` 20.1). | `tests/wcet_test.sh` (Meldung "NICHT nachgewiesen" bleibt) |

## SR-MCDC — `--mcdc-struktur`

| Nr | Anforderung | Nachweis |
|---|---|---|
| SR-MCDC-01 | Gezaehlt werden Entscheidungen und ihre Bedingungen; `&&`/`\|\|` zaehlen je Bedingung, nicht als eine. | `tests/cli_schalter_z6_test.sh` (#1524) |
| SR-MCDC-02 | Gemeldet wird die untere Schranke n+1 fuer die Zahl der Testfaelle. | `tests/cli_schalter_z6_test.sh` |
| SR-MCDC-03 | Es wird **nichts** instrumentiert und nichts zur Laufzeit gemessen; die erreichte Abdeckung liefert das Werkzeug nicht (#2917). | `USER_GUIDE.md` 4.1, `COMPILER_MANUAL.md` 6.2 
| SR-MCDCL-00 | Die erreichte MC/DC-Abdeckung (Zaehler, Zusammenfuehrung ueber Laeufe, Bericht der nicht abgedeckten Paare) ist als eigenes Mittel zu erbringen; die Anforderungen SR-MCDCL-* entstehen mit ihm. | Teil 1 (Zaehler) `tests/mcdc_laufzeit_2943_test.sh`; Teil 2 (Paare, Vereinigung, Pruefsumme) `tests/mcdc_paare_2943_test.sh`, Format `docs/mcdc-format.md`. Offen: Qualifikation |

## Werkzeug-Betriebsanforderungen MC/DC (#2943) — nicht qualifiziert

Stand: `--mcdc-laufzeit` zaehlt je `if`-Entscheidung, nicht je Bedingungspaar. Das Werkzeug ist
damit **nicht** qualifiziert und liefert **keine** MC/DC-Abdeckung im Sinne von DO-178C.
Die folgenden Anforderungen an den Betrieb gelten fuer das, was heute existiert:

| Nr | Betriebsanforderung | Nachweis |
|---|---|---|
| BA-MCDC-01 | `--mcdc-laufzeit` und `--mcdc-struktur` nur mit der Compilerversion verwenden, deren Stand im Pruefprotokoll steht; ein anderer Stand wird neu geprueft. | Versionsbanner der Pruefung |
| BA-MCDC-02 | Die Zaehler laufen auf `--target=linux` (x86-64), `arm64` und `riscv64`; auf anderen Zielen weist der Compiler den Schalter ab. | `tests/mcdc_laufzeit_2943_test.sh`, `tests/mcdc_ziele_3486_test.sh` |
| BA-MCDC-03 | Die Zaehler kosten Laufzeit und Code. Ein Lauf unter `@wcet` ist deshalb nicht Grundlage einer Zeitaussage. | `ebnf.md` 20.2 |
| BA-MCDC-04 | Ein Zaehlerstand ist keine Abdeckung der Bedingungspaare; ein Bericht darf ihn nicht als solche ausgeben. Der Paarbericht (`--mcdc-bericht`) nennt nur Paare aus den gemessenen Zeilen; eine Bedingung ohne Paar gilt als NICHT abgedeckt, auch wenn der Lauf sie nie erreicht hat. | `tests/mcdc_paare_2943_test.sh` (Einzellauf: alle Luecken; vier Laeufe: alle abgedeckt; ohne einen Lauf: fehlendes Paar benannt). Offen: Bedingungsnamen (nur Index in Auswertungsreihenfolge), Qualifikation |

Testnachweis (kein Qualifikationsnachweis): `tests/mcdc_laufzeit_2943_test.sh` (5 Pruefungen) und
`tests/cli_schalter_z6_test.sh` (Strukturschalter). Die Pruefungen messen am Erzeugnis und am Lauf, nicht
am eigenen Bericht. Offen (Folge zu #2943): Zaehler je Bedingungspaar, Ablage je Lauf mit Pruefsumme,
Zusammenfuehrung, Bericht nicht abgedeckter Paare, und die Qualifikation nach DO-330 (TQL-4, Criterion 2)
mit eigenen Anforderungen SR-MCDCL-* und Tests gegen diese Anforderungen.

## Stellenliste `.meta_safe`-Format

Drei Stellen muessen uebereinstimmen; eine Formataenderung ist erst
vollstaendig, wenn alle drei und die Tests nachgezogen sind. Der Wechsel
v1 -> v2 steht als #1877 im Kommentar, eine Liste der betroffenen Artefakte
gab es bis #2921 nicht — und genau dort sitzt #2915.

| Rolle | Stelle |
|---|---|
| Schreiber | `src/lyxc.lyx` (`ms_appendMetaSafe`, `ms_crc32`, `LYU_META_OFF_CODELEN`) |
| Leser | `std/meta_safe.lyx` (`MetaSafeVerify`, `MetaSafeVerifyMemory`, `_ms_crc32`) |
| Codegen-Tabelle fuer `@integrity(mode: scrubbed)` | `src/codegen_x86.lyx` (eigene Tabelle im Datenbereich, siehe Kommentar bei `ms_crc32`) |
| Tests | `tests/meta_safe_test.lyx`, `tests/integrity_test.sh` |

## Nicht in dieser Datei

- Was die Mittel nicht zusagen: `ebnf.md` 20.2 (Partitionierung, WCET in
  Zyklen, Authentizitaet, Unabhaengigkeit der Verifikation).
- Die Sprachgrammatik: `ebnf.md`.
- Arbeitsplaene und Rueckblicke: `work/*.md`.
