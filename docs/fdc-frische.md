# Frische und Herkunft von Messwerten (#3776)

`std.fdc_frische` prüft vor jeder Nutzung, ob ein Messwert noch gilt.
Den Wert liefern nur `FdcNutzen` und `FdcNutzenPaar`; beide verlangen den Zeitpunkt der Nutzung.

## Beispiel

```lyx
import std.fdc_frische;

fn lesen(): int64 {
  var u: int64 := FdcUhrNeu("sensor");
  var m: int64 := FdcMessNeu(21, "grad", u, 80, 1, "fuehler1", 7);
  var w: int64 := 0;
  if (FdcNutzen(m, "grad", 100, 100, 20, @w) != FDC_FR_OK) { return 0 - 1; }
  return w;
}
```

## Messwert

`FdcMessNeu(wert, einheit, uhr, erfasst, unsicherheit, herkunft, sequenz)` liefert 0, wenn die Zeit nicht in 0 .. 2^61 liegt.
Zeiten sind ganze Ticks der Uhr, zum Beispiel Millisekunden.
Grenzwerte nutzen dieselbe Einheit.

| Funktion | Wirkung auf die Erfassungszeit |
| --- | --- |
| `FdcMessKopie`, `FdcMessReparieren` | unverändert |
| `FdcMessAbleiten(a, b, …)` | älteste und jüngste Zeit beider Eingaben |
| `FdcMessUmrechnen(m, ziel, versatz, fehler)` | um `versatz` verschoben, um `fehler` verbreitert |
| `FdcMessVerwerfen` | Messwert ist ungültig |

## Bedingungen am Nutzungspunkt

Die Nutzung liegt zwischen `tFrueh` und `tSpaet`.
Die Erfassung von `a` liegt in `[a-, a+]`, die von `b` in `[b-, b+]`.

- `max(a+, b+) <= tFrueh`
- `tSpaet - min(a-, b-) <= maxAlter`
- `max(a+ - b-, b+ - a-) <= maxAbstand`

`tests/fdc_frische_3776_test.sh` beweist, dass `FdcFrisch` genau diese Bedingungen rechnet.
Der Beweis gilt für Zeiten in -2^61 .. 2^61.

| Ergebnis | Ursache | Reaktion der Anwendung |
| --- | --- | --- |
| `FDC_FR_OK` | alle Bedingungen erfüllt | Wert nutzen |
| `FDC_FR_E_ALT` | zu alt | neu erfassen |
| `FDC_FR_E_ZUKUNFT` | Erfassung nach der Nutzung möglich | ablehnen |
| `FDC_FR_E_ABSTAND` | Werte liegen zeitlich zu weit auseinander | ablehnen |
| `FDC_FR_E_UHR` | verschiedene Uhren ohne Umrechnung | ablehnen oder umrechnen |
| `FDC_FR_E_BASIS` | Zeitbasis verworfen | neu erfassen |
| `FDC_FR_E_EINHEIT`, `FDC_FR_E_UNGUELTIG`, `FDC_FR_E_BEREICH` | falsche Einheit, ungültiger Messwert, ungültige Zeitangabe | ablehnen |

## Zeitbasis

Jede Erfassung und jede Nutzung zählen als Ablesung der Uhr. `FdcUhrAblesen` meldet weitere Ablesungen.
Ist eine Ablesung kleiner als die vorige, verwirft die Unit die Zeitbasis.
Ein Rücksprung und ein Zählerumbruch sind nicht unterscheidbar.
Nach einem Neustart der Quelle rufen Sie `FdcUhrNeustart` auf.

## Grenzen

- Die Unit sieht die Nutzung nur beim Aufruf. Wartet die Anwendung danach, muss sie erneut fragen oder `tSpaet` passend wählen.
- Die Unit prüft nicht, ob ein Messwert richtig ist.
- Eine Uhr und ihre Messwerte sind nicht gegen gleichzeitige Zugriffe geschützt.
- Die Unit gibt Messwerte nicht frei.
- Geprüft auf x86-64, arm64 (qemu) und riscv (qemu) mit der Probe `tests/fdc_frische_3776_probe.lyx`.
  Der Beweis gilt für x86-64 Linux.
