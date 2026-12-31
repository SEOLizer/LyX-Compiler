# Herkunft des Seeds und die Bootstrap-Kette

> Stand 2026-12-09, angelegt mit #2955. Gemessen gegen den Baum bei
> Version 1.2.62E.

Diese Datei beantwortet eine Frage, die `make singularity` **nicht**
beantwortet: woher das Binary kommt, mit dem der Bau beginnt.

## Was im Checkout beginnt — und was nicht

`make build` ist `$(SEED) $(SRC) -o lyxc` mit `SEED := src/lyxc_bootstrap`,
einem statisch gelinkten Binary. Es liegt seit #3618 nicht mehr im Baum,
sondern als Asset `lyxc_bootstrap-<sha256>` im GitHub-Release `seed`;
`tools/seed_holen.sh` holt es, prueft die Summe und bricht bei Abweichung ab.
Assets werden nie ueberschrieben oder geloescht, sonst wird der zugehoerige
Stand unbaubar. Aeltere Staende tragen das Binary noch in der Git-Historie.
**Stage 1 ist
nicht Teil dieses Repos**: die Pascal-Dateien hier sind Testfixtures, der
FreePascal-Compiler fuer Lyx liegt im getrennten Bestand `lyx-pascal`
(`grep -niE "fpc|pascal" Makefile` → kein Treffer). Die Kette beginnt im
Checkout also bei **Stage 2**.

```text
Stage 1: FreePascal → lyxc            (getrennter Bestand lyx-pascal)
         ───────────────────────────── ausserhalb dieses Repos
Stage 2: src/lyxc_bootstrap → lyxc    (make build)
Stage 3: lyxc → lyxc
Stage 4: lyxc → lyxc
         SHA-256(Stage 3) == SHA-256(Stage 4) → Fixpunkt (make singularity)
```

## Was `make singularity` belegt

**Selbstkonsistenz.** Der Compiler erzeugt sich selbst bytegleich (S3 == S4),
und der Seed ist auf diesem Fixpunkt verankert. Das schliesst eine ganze Klasse
von Fehlern aus.

**Nicht die Herkunft.** Ein Seed, der eine zusaetzliche Eigenschaft mitbringt
und sie beim Selbstbau reproduziert, erzeugt genau dasselbe gruene Ergebnis —
der Fixpunkt ist gegen diesen Fall blind (Thompson, „Reflections on Trusting
Trust"). Zur Klarheit: hier ist **kein** solcher Fall gemessen oder behauptet.
Gemessen ist, dass der Checkout die Frage nicht beantworten kann.

## Was jetzt nachpruefbar ist

**1. Die Pruefsumme des Seeds steht als Datei im Repo.**

```
$ make seed-pruefen
src/lyxc_bootstrap: OK
```

`src/lyxc_bootstrap.sha256` haelt
`e88ceb5681989a792bb202ef86a53cb33368c2db798e5d08a92bd82f3536bb7c`.
`make singularity` haengt an `seed-pruefen`, der Abgleich laeuft also in jeder
CI-Gruppe, die den Fixpunkt prueft. Vorher stand der verankerte Stand nur im
Commit-Text; es gab nichts, wogegen man pruefen konnte, und ein stiller
Austausch des Seeds waere nicht aufgefallen — `singularity` waere mit dem
ausgetauschten Seed weiter gruen gewesen.

**Nach einem gewollten Neuverankern** (jede Codegen-Aenderung, jeder
Versionsbump) gehoert die Pruefsumme mit in denselben Commit:

```
cp <fixpunkt> src/lyxc_bootstrap
sha256sum src/lyxc_bootstrap > src/lyxc_bootstrap.sha256
make singularity        # muss SINGULAR melden
# VOR dem Push hochladen (#3618), sonst kann niemand den Stand bauen:
n=lyxc_bootstrap-$(cut -c1-64 src/lyxc_bootstrap.sha256)
cp src/lyxc_bootstrap ../$n && gh release upload seed ../$n --repo SEOLizer/LyX-Compiler && rm ../$n
```

`tests/seed_pruefsumme_test.sh` prueft zusaetzlich, dass die Datei genau eine
Zeile mit dem Dateinamen fuehrt und zum Binary passt.

**2. Der Seed ist der Fixpunkt des aktuellen Quellstands.** Das ist die
starke Aussage, die dieses Repo wirklich tragen kann: `make singularity` baut
S3 mit dem Seed und S4 mit S3 und vergleicht sie byteweise. Faellt das, ist der
Seed nicht mehr der Fixpunkt dieser Quellen.

## Was zur vollstaendigen Kette fehlt

**Stage 1 ist nicht nachfahrbar.** Der Bestand `lyx-pascal` ist kein
veroeffentlichtes Repo mit Commit-Geschichte, auf das sich hier verweisen
liesse; was sich heute angeben laesst, ist nur eine Momentaufnahme der
Arbeitskopie:

| | Wert |
|---|---|
| Pascal-erzeugtes `lyxc` (Arbeitskopie) | SHA-256 `5daba67267682222f646202d1a89448eaedd5801d9d7e6b9c4631ad820b46383`, 2 172 512 Byte, 2026-06-21 |
| FreePascal auf dieser Maschine | 3.2.2 |

Das ist **kein** Herkunftsnachweis: eine Momentaufnahme einer Arbeitskopie ist
nicht nachfahrbar, und das Pascal-Erzeugnis ist nicht der heutige Seed (das
waere auch nicht zu erwarten — der Seed ist ein viel spaeterer Fixpunkt). Was
es braucht, in dieser Reihenfolge:

1. `lyx-pascal` als Repo mit Commit-Geschichte, erreichbar fuer die CI.
2. Ein Ziel, das es auscheckt, mit einer **benannten** FreePascal-Fassung den
   Seed baut und das Ergebnis byteweise gegen eine mitgeschriebene Pruefsumme
   haelt. Ein Ziel, das nur „Seed gebaut" meldet, belegt nichts; interessant ist
   genau der Byte-Vergleich, auch und besonders wenn er abweicht
   (FreePascal-Fassung, Zeitstempel, Pfadabhaengigkeiten).
3. Erst danach hat eine **Diverse Double-Compilation** (zweiter Seed aus
   anderer Quelle, beide Wege muessen zum selben Fixpunkt fuehren) eine
   Grundlage. Das ist der einzige bekannte Nachweis gegen den
   Trusting-Trust-Fall und fuer ein Werkzeug mit DO-178C-Anspruch das passende
   Ziel — als eigenes Vorhaben.

Punkt 1 ist eine Entscheidung ueber einen anderen Bestand und steht deshalb
nicht in diesem Repo; Punkte 2 und 3 haengen daran.

## Verwandte Stellen

* `README.md`, Abschnitt „Bootstrap Chain" — die Kette in Kurzform
* `docs/sprachen-und-toolchain.md` — welche Sprachen und Werkzeuge im Baum
  zulaessig sind (#2957)
* #2954 — die CI-Eingaben (Actions, pip, apt) sind nicht gepinnt; solange das
  so ist, ist „Lauf X war gruen" nicht reproduzierbar, selbst wenn der
  Compiler bitgleich entsteht
