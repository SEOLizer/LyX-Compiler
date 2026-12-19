# Berichtsvorlage (je Fund)

- **Titel:** Was arbeitet falsch, auf welchen Zielen
- **Commit / Compiler:** `git rev-parse --short HEAD`, `./lyxc --version`
- **Startwert:** Werkzeug und Startwert/Saat, oder "Handsonde"
- **Minimalprogramm:** verkleinert, mit `unit main;`, geprüfter Wert wird benutzt
- **Soll:** Wert, stdout, rc
- **Ist:** dasselbe, je Ziel und Stufe
- **Ziele:** x86-64 / arm64 / riscv: betroffen, nicht betroffen, nicht gemessen
- **Optionen:** Compiler-Schalter (`-O0`, `--runtime-checks`, ...)
- **Reproduktionsbefehl:** eine Zeile aus der Repo-Wurzel, mit `ulimit -v`
- **Spezifikationsstelle:** Abschnitt in `ebnf.md` oder Zeile im Katalog.
  Fehlt sie: als **Spezifikationsfrage** melden, nicht als Fehler.
