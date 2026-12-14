# DADQ: Stand des Angriffs T-2.2

Nachgemessen am 2026-12-14 (#3027) mit den Bestandsprogrammen
`tests/dadq_phase2.lyx` bis `phase6.lyx`.

## Befund: offen

| Lauf | Ausgabe |
|---|---|
| phase2 | `KRITISCH T-2.2: Spalteninverse-Angriff erfolgreich ohne sk.` |
| phase3 | `KRITISCH AP-3.1b: Asymmetrischer Modus (pk=T_pub) ist ANGREIFBAR.` |
| phase5 | `pk_pke = 65536 Bytes (= 64 KB, DADQ-PKE; strukturell gebrochen)` |

`T_pub` ist ein lateinisches Quadrat. Seine Spalteninverse ist in O(n^2) aus
dem oeffentlichen Schluessel berechenbar; damit entschluesselt jeder, der den
oeffentlichen Schluessel hat. Phase 3 haelt nur den symmetrischen Betrieb
(`T_pub` geheim) fuer nicht angreifbar auf diesem Weg -- das ist keine
Public-Key-Verschluesselung und ohne Analyse durch Dritte auch kein Beleg fuer
Sicherheit.

Die Programme laufen mit rc=0, weil sie den Angriff berichten und nicht als
Testfehler werten. "Gruen im Lauf" sagt ueber DADQ deshalb nichts.

## Entscheidung

Kennzeichnen statt entfernen (umkehrbar): die Unit heisst jetzt
`std.crypto.experimental.dadq` mit Warnkopf, README fuehrt sie als gebrochen,
die PQC-Fassade erreicht sie nicht (`tests/pqc_kat_test.sh`).
Wer sie ganz entfernen will, streicht die Unit, die `dadq_*`-Tests und die
Eintraege in `tests/suite-full.txt` und `packages/std.crypto/lyx.toml`.
