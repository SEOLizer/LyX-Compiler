# Dauerlauf-Nachweis fuer #2096 Kriterium 6 (#2614)

Kriterium 6 lautet: „Fuzzing von Record-Layer, Handshake-Parser und
X.509-Parser (mind. 24 h ohne Absturz)".

Erhoben wird er mit `tools/fuzz_tls_dauerlauf.sh`, abgekoppelt und nicht im
`test`-Ziel. Der Grund steht im Kopf des Werkzeugs: der Lauf haelt die
Maschine 24 h unter Last, und daneben misst nichts anderes verlaesslich —
`tests/tls13_tlsfuzzer_test.sh` fiel dabei auf 41 von 42 Gespraechen, und die
Konstantzeitmessung aus K7 muesste ihr Messfenster nachziehen.

## So wird er gefahren

```sh
setsid nohup tools/fuzz_tls_dauerlauf.sh 24 > /dev/null 2>&1 &
# Protokoll: work/tls/fuzz-dauerlauf.log
```

Das Skript liegt als DATEI vor und wird von dort gestartet. Das ist kein
Geschmack: `setsid nohup bash -c '<mehrzeiliger Text>'` bekam die
Zeilenumbrueche nicht durch, `ende` wurde nie gesetzt, und der Lauf lief ohne
Zeitlimit weiter, bis er von Hand abgebrochen wurde.

## Werkzeug nachgemessen (2026-11-27, lyxc 1.2.51C, i5-8250U)

Vor dem langen Lauf wurde das Werkzeug selbst gefahren — ein Dauerlaufskript,
das niemand einmal ganz durchlaufen liess, prueft man sonst erst am Fund:

| Probe | Ergebnis |
|---|---|
| `DAUER_SEKUNDEN=60 FAELLE_JE_LAUF=20000` | 65 Saaten, **3 900 000 Faelle**, rc=0 durchgehend, `fertig-ohne-handschlag=0`, `ueberlebt=1` je Lauf |
| Abbruch bei `rc != 0` (Stub mit Exit 139) | bricht bei Saat 1 ab, nennt die Saat und das Nachstellrezept, Exitcode 1 |
| Abbruch bei `fertig-ohne-handschlag != 0` **trotz** `rc=0` (Stub) | bricht bei Saat 1 ab, Exitcode 1 |

Die dritte Zeile ist die wichtige: ein Lauf, der zurueckkehrt, aber eine
Verbindung FERTIG gemeldet hat, ohne dass ein Handschlag lief, waere mit einer
Pruefung nur auf `rc` durchgefallen — und das ist genau die Eigenschaft, die
Kriterium 6 meint. Beide Zweige sind deshalb ueber `FUZZ_BIN` pruefbar
gemacht und gemessen.

## Stand des 24-Stunden-Laufs

**Gelaufen und belegt.** Protokoll: `work/tls/fuzz-dauerlauf.log` (568 KB,
5262 Zeilen Einzelbefunde, eine je Saat).

| | |
|---|---|
| Start | 2026-11-27T17:39:02+01:00 |
| Ende | 2026-11-28T17:39:02+01:00 |
| Dauer | **exakt 24 h** |
| Compiler | lyxc 1.2.51C |
| Maschine | Linux 7.0.0-44-generic x86_64, 8 Kerne (i5-8250U) |
| Saaten | 5262 (Folge 1…5262 lueckenlos) |
| Faelle | **7 893 000 000** |
| `rc != 0` | **0** |
| `fertig-ohne-handschlag != 0` | **0** |
| `ueberlebt != 1` | **0** |

Damit ist Abnahmekriterium 6 aus #2096 belegt: 24 h ohne Absturz, und keine
Verbindung galt als fertig, ohne dass ein Handschlag lief. Die Zahl der Faelle
liegt beim 47-fachen des vorigen Stands (165 Mio).

Jede Saat steht im Protokoll; ein Fund waere damit genau nachstellbar
gewesen:

```sh
./lyxc --std-path=. tools/fuzz_tls.lyx -o /tmp/fuzz_tls
/tmp/fuzz_tls alle 500000 <saat> <zert.pem>
```

Was dieser Lauf NICHT sagt: er belegt die Eigenschaft fuer den Stand 1.2.51C
und fuer diese Saatfolge, nicht fuer jeden kuenftigen. `tests/tls_fuzz_test.sh`
haelt die Eigenschaft im `test`-Ziel mit wenigen Tausend Faellen am Leben; der
lange Lauf ist der Beleg zum Kriterium, nicht der Dauerwaechter.
