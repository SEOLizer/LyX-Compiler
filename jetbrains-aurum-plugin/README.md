# JetBrains-Plugin fuer Lyx

Syntaxhervorhebung fuer `.lyx`-Dateien in IntelliJ-IDEA-basierten Entwicklungs-
umgebungen (PhpStorm, IDEA). Kotlin, gebaut mit Gradle.

## Zustand: nur Quelle, kein Bau (#2957, Zustand 2)

Dieses Teilprojekt wird von **keinem** `make`-Ziel gebaut und von keiner
CI-Gruppe getestet; die Sprach- und Toolchain-Richtlinie
(`doc/sprachen-und-toolchain.md`) fuehrt es deshalb als „nur Quelle". Der Stand
ist damit **ungeprueft**: ob er mit einer heutigen IDEA-Fassung uebersetzt und
laedt, sagt dieses Repo nicht.

Gebaut wird es von Hand:

```
cd jetbrains-aurum-plugin
./gradlew buildPlugin      # Ergebnis in build/distributions/
./gradlew runIde           # IDEA mit dem Plugin in build/idea-sandbox/
```

## Warum `build/` nicht im Repo liegt (#2953)

Bis 1.2.62D waren **1959** Dateien unter `build/` getrackt — 34 % aller Dateien
des Repos, 15 MB. Davon lagen 1670 unter `build/idea-sandbox/IU-2024.3/`: der
Sandbox-Inhalt einer IntelliJ-IDEA-**Ultimate**-Installation, also Drittinhalt
(u. a. Daten des Plugins `com.intellij.database`) ohne jede Lizenz- oder
NOTICE-Datei, in einem Repo unter proprietaerer Lizenz. Die eingecheckten
Klassen hiessen ausserdem noch `AurumFileType.class`, waehrend die Quellen
heute `LyxFileType.kt` heissen — sie entsprachen keinem heutigen Quellstand.

`.gitignore` nannte `build/` schon; eine Ignore-Regel entfernt aber nichts, was
im Index steht. Seit #2953 ist der Baum aus der Versionskontrolle genommen (die
Dateien bleiben lokal liegen) und `tests/repo_artefakte_test.sh` prueft den
**Index**, nicht die Ignore-Datei.
