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
Das Modul führt die Initialisierer beim ersten Aufruf einer Funktion aus.
Der erste Aufruf kann `main` oder ein anderer Export sein.
Sie müssen keine Reihenfolge einhalten.

Die Instanziierung führt keine Initialisierer aus. Ein Initialisierer kann
deshalb `write` und `random` nutzen, weil der Wirt dann `exports.memory` hat.

Nachweis: `tests/wasm32_modinit_3848_test.sh`.
