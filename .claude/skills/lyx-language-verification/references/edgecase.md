# Betriebsart edgecase

Grenzen stehen im Quelltext. Dort suchen, dann gezielt treffen.

1. **Feste Kapazitäten:**

       grep -rnE 'con [A-Z0-9_]*(MAX|CAP|SIZE|LIMIT)[A-Z0-9_]*: *int64' src

2. **Sprung- und Immediate-Reichweiten:**

       grep -rniE 'rel8|rel32|imm(12|19|26)' src/codegen_x86.lyx src/backend

3. **Schon geprüft?** `tests/*grenze*_test.sh`, `tests/grenzmatrix_test.sh`,
   sowie der Konstantenname in `tests/` (`grep -rn <NAME> tests`).
4. **Je Grenze N-1, N, N+1** als Programm erzeugen (Shell-Schleife), unter
   `ulimit -v` und `timeout` übersetzen und ausführen. Erwartet: korrekt, oder
   laute Meldung mit rc != 0. Stilles Kürzen, Absturz, Hänger sind Funde.
   Muster (`CG_DEFER_MAX`; gemessen: 4095 und 4096 laufen mit allen defers,
   4097 meldet die Grenze mit rc 70):

       for n in 4095 4096 4097; do
         { printf 'unit main;\nfn main(): int64 {\n'
           for ((i=0;i<n;i++)); do echo '  defer { PrintStr("d"); }'; done
           printf '  return 0;\n}\n'; } > "$TMPDIR/g.lyx"
         if ( ulimit -v 4000000; timeout 60 ./lyxc "$TMPDIR/g.lyx" -o "$TMPDIR/g" ); then
           out=$( ulimit -v 4000000; timeout 10 "$TMPDIR/g" ); echo "n=$n rc=$? gelaufen=${#out}"
         else echo "n=$n abgewiesen rc=$?"; fi
       done
5. **Kombinieren:** Grenze mit einem zweiten Merkmal (Modul, Generic,
   `defer`, Methode; Achsen in `tests/kombi/matrix.tsv`) und auf allen Zielen.
6. **Ohne belegte Erwartung** (weder `ebnf.md` noch Meldung im Quelltext):
   nur eine Spezifikationsfrage melden, keinen Fehler, keinen Test festschreiben.
7. **Laufzeit als Grenze:** über mehrere Verdopplungen messen, nicht ein Paar.

Funde der ersten Handsonden: #3492 (Nullbyte, offener Kommentar), #3493 (quadratische
Übersetzungszeit) und Funde unter dem Fahrplan #3503. Vor dem Melden den Stand am Server prüfen.
