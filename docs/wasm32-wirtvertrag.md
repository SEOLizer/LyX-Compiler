# wasm32: Wirtvertrag

Dieses Dokument beschreibt, was ein JavaScript-Wirt für ein Modul aus
`lyxc --target=wasm32` bereitstellen muss und wann die Anfangswerte der
Modulvariablen entstehen.

## Importe (Modul `env`)

| Name | Signatur (wasm) | Aufgabe |
|---|---|---|
| `write` | `(fd: i32, ptr: i32, len: i32)` | `len` Bytes ab `ptr` ausgeben |
| `random` | `(ptr: i32, len: i32) -> i32` | `len` Zufallsbytes ab `ptr` schreiben |
| `exit` | `(code: i32)` | Programm beenden |

## Exporte

`memory` und jede Funktion unter ihrem Namen. Parameter und Ergebnis sind `i64`.
Eine zweite Funktion gleichen Namens heißt `name$<nummer>`.

## Anfangswerte

Die Anfangswerte, die erst zur Laufzeit entstehen, laufen genau einmal.

- **Modul mit `main`:** `main` führt die Initialisierer am Anfang selbst aus.
  Rufen Sie `main` auf, bevor Sie andere Exporte nutzen. Vor `main` sind diese
  Modulvariablen und Konstantenfelder nicht initialisiert.
- **Modul ohne `main`:** Die wasm-Startfunktion führt die Initialisierer bei
  `new WebAssembly.Instance` aus. Die Exporte sind danach sofort nutzbar.
  In diesem Zeitpunkt hat der Wirt `exports.memory` noch nicht. Ein
  Initialisierer, der `write` oder `random` aufruft, ist deshalb in einem Modul
  ohne `main` nicht nutzbar.

Nachweis: `tests/wasm32_modinit_3848_test.sh`.
