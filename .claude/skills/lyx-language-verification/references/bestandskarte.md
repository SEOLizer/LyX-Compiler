# Bestandskarte

Kurztest: `bash <Datei>`, Sekunden. Lang: eigenes Ziel, nicht in `make`-Testläufen.

| Frage | Kurztest | lang / einzeln | Schalter | Gegenprobe |
|---|---|---|---|---|
| Regel aus ebnf.md belegt? (#3494) | `tests/spezkatalog_test.sh`, `tests/spezifikation_test.sh` | - | - | abgewiesener Fall hat angenommenen Gegenfall |
| Ziele gleich und richtig? (#3463) | `tests/differenz_test.sh tests/kombi/gen_con.lyx` | ohne Argument: `tests/differenz/` | `.expected .rc .stderr .flags` | Sollwert je Programm |
| Bestand zielgleich? (#3464) | `tests/differenz_bestand_test.sh <datei.lyx>` | `make test-differenz-lang` | `DIFF_FRIST`, `DIFF_JOBS`, `ZUFALL_ANZAHL` | - |
| Zufallsprogramme (#3465) | `tests/differenz_zufall_test.sh` | s. SKILL.md; `--erzeuge N`, `--verkleinere F` | `ZUFALL_VON`, `ZUFALL_ANZAHL` | Selbstprüfung des Erzeugers |
| Merkmale paarweise (#3497) | `tests/kombi_test.sh` | - | `KOMBI_JOBS`, `KOMBI_NUR=waechter` | `tests/kombi/bekannt/` muss rot sein |
| Grenzwerte je Typ/Operator (#3499) | `tests/grenzmatrix_test.sh` | `make test-grenzmatrix` | `DIFF_JOBS` | im Kurztest |
| kleine Wertebereiche vollständig (#3506) | `tests/erschoepfend_test.sh` | `make test-erschoepfend` | `ERSCHOEPF_FILTER=int8_add` | im Kurztest |
| metamorph (#3498) | `tests/emi_test.sh` | `make emi` | `EMI_SEEDS`, `EMI_JOBS` | `EMI_MUTATION=1` muss rot werden |
| ABI gegen C (#3505) | `tests/abi_matrix_test.sh` | `make abi-matrix` | `ABI_MATRIX="-z x86 -n 100 -s 7"` | `ABI_GEGENPROBE=tausch` |
| Lexer/Parser-Fuzzing (#3496) | `tests/fuzz_parser_3496_test.sh` | `make fuzz-parser` | `FUZZ_N`, `FUZZ_START` | im Kurztest |
| stdlib gegen Python (#3501) | `tests/lyx_units_fuzz_test.sh` | `make fuzz-std` | `FUZZ_SAATEN` | Referenz in Python |
| merken die Tests Compilerfehler? (#3504) | `tests/mutation_werkzeug_3504_test.sh` | `make mutation` | `MUT_ARGS="-l <datei> -f <fn> -n 2 -j 2"` | im Kurztest |
| Verhalten gegen Vorstand (#3500) | `tests/versionsvergleich_test.sh` | `make test-versionsvergleich` | `VV_LANG=0` kurz, `VORSTAND=<commit>` | im Kurztest |
| Speicher/Deskriptoren wachsen? (#3509) | `tests/ressourcen_test.sh` | `make test-ressourcen` | `RES_N`, `RES_ZIELE`, `RES_TOLERANZ` | im Kurztest |
| Operationsfolgen gegen Modell (#3507) | `tests/zustand_test.sh` | `make test-zustand`, `make test-zustand-mutation` | `SAATEN` | `tools/zustand_mutation.sh` |
| Fund kürzen (#3495) | - | `tools/verkleinern.sh` | `-m -p -s -e -o -t -v` | - |

`make mutation` und `make test-zustand-mutation` bauen Compiler-Kopien:
höchstens 2 Arbeiter, vorher Plattenplatz prüfen.
