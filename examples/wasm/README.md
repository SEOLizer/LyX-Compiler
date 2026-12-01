# wasm32: Lyx im Browser (#2121)

`lyxc --target=wasm32` erzeugt ein freistehendes WebAssembly-Modul. Kein WASI,
kein Emscripten, keine JavaScript-Zweitfassung der Kryptografie: derselbe
Lyx-Quelltext, der auf dem Server laeuft, laeuft auch im Browser-Client.

```sh
./lyxc --target=wasm32 --std-path=. examples/wasm/sha256_modul.lyx -o sha256.wasm
node examples/wasm/wirt.mjs sha256.wasm
```

## Der Vertrag zwischen Modul und Wirt

Das Modul **importiert** genau drei Funktionen, alle aus `env`:

| Import | Signatur | wofuer |
|---|---|---|
| `env.write`  | `(fd: i32, ptr: i32, len: i32) -> ()`  | `Print*`, `EPrint*` |
| `env.random` | `(ptr: i32, len: i32) -> i32`          | `sys_getrandom`, also `std.crypto.rand` |
| `env.exit`   | `(code: i32) -> ()`                    | `Exit`, `panic` |

Es **exportiert** `memory` und jede Funktion des Moduls unter ihrem Lyx-Namen.
Jede Funktion hat die Signatur `(i64, …) -> i64` — in JavaScript also `BigInt`
rein und `BigInt` raus. Heissen zwei Lyx-Funktionen gleich (Ueberladung), traegt
die erste den Namen und jede weitere `name$<nummer>`.

`memory` ist der ganze Zustand des Moduls: Zeiger, die eine Lyx-Funktion
zurueckgibt, sind Versaetze in dieses `ArrayBuffer`.

## Speicherkarte

```
0      .. 255    unbenutzt
256    .. 511    Kratzbereich des Compilers
512    .. 519    Zustand von Random/RandomSeed
1024   ..        Modulvariablen, dann die Zeichenkettenliterale
danach           Keller (1 MiB), waechst nach unten
danach           Haufen (Bump), waechst nach oben; `memory.grow` holt Seiten
```

`alloc` nimmt immer frischen, genullten Speicher; `free` ist ein No-op, wie bei
der Arena in `src/std/alloc.lyx`. Ein Modul, das dauerhaft laeuft und in einer
Schleife allokiert, waechst also — fuer eine Edge-Function je Anfrage (eine
Instanz, ein Lauf) ist das genau richtig, fuer einen langlebigen Dienst nicht.

## Was auf diesem Ziel nicht geht

Dateien, Sockel, Prozesse, Signale, Threads, FFI (`extern`), `asm{}`, SIMD,
Maps/Sets, Ausnahmen und die Gleitkomma-Textausgabe (`PrintFloat`,
`FloatToStr`). Jeder dieser Faelle scheitert beim **Uebersetzen** mit Opcode
bzw. Builtin-Nummer in der Meldung — nie im Browser und nie still.

## Im Browser statt in Node

`examples/wasm/seite.html` ist dieselbe Instanziierung mit
`crypto.getRandomValues` fuer `env.random` und `console.log` fuer `env.write`.
