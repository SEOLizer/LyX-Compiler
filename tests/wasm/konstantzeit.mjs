// tests/wasm/konstantzeit.mjs — #2121 Punkt 4: dudect-artige Messung des
// Tag-Vergleichs IM wasm-Modul.
//
//   node tests/wasm/konstantzeit.mjs <modul.wasm> <klassenpaar> [wdh] [proben]
//
// klassenpaar:
//   gleich-erstes   gleiche Tags  vs  Unterschied im ERSTEN Byte
//   erstes-letztes  Unterschied im ersten  vs  im LETZTEN Byte
//   gleich-gleich   zweimal gleich  →  der RAUSCHBODEN dieser Maschine
//
// Ausgabe sind Zeilen "<klasse> <ns>" für tools/welch_t.py des Melders.
// Die beiden Klassen werden IM WECHSEL gemessen, nicht blockweise: eine Last,
// die mitten im Lauf einsetzt, träfe sonst nur eine Klasse und sähe wie ein
// Datenabhängigkeitsleck aus (so steht es auch in
// tests/crypto_konstantzeit_2096_test.sh).
//
// Der Vergleich läuft `wdh`-mal INNERHALB des Moduls, damit nicht der
// Aufrufweg des Wirts gemessen wird. `performance.now()` wird NICHT benutzt:
// im Browser ist es grob gerastert; hier zählt process.hrtime.bigint().

import fs from 'fs';

const [modulDatei, paar, wdhArg, probenArg, sonde] = process.argv.slice(2);
const wdh = BigInt(wdhArg || 200);
const proben = parseInt(probenArg || "4000", 10);
const LEN = 32n;

const bytes = fs.readFileSync(modulDatei);
let speicher;
const env = {
  write: () => {},
  random: (ptr, len) => { globalThis.crypto.getRandomValues(new Uint8Array(speicher.buffer, ptr, len)); return len; },
  exit: () => { throw new Error("exit"); },
};
const inst = new WebAssembly.Instance(new WebAssembly.Module(bytes), { env });
const X = inst.exports;
speicher = X.memory;

const a = Number(X.puffer(64n));
const b0 = Number(X.puffer(64n));   // gleich zu a
const b1 = Number(X.puffer(64n));   // Unterschied im ersten Byte
const b2 = Number(X.puffer(64n));   // Unterschied im letzten Byte

const basis = new Uint8Array(32);
globalThis.crypto.getRandomValues(basis);
new Uint8Array(speicher.buffer, a, 32).set(basis);
new Uint8Array(speicher.buffer, b0, 32).set(basis);
const v1 = basis.slice(); v1[0] ^= 0xFF;
new Uint8Array(speicher.buffer, b1, 32).set(v1);
const v2 = basis.slice(); v2[31] ^= 0xFF;
new Uint8Array(speicher.buffer, b2, 32).set(v2);

// sonde = "unsicher" misst den absichtlich früh ausspringenden Vergleich:
// die Gegenprobe, ohne die ein grünes Ergebnis nichts belegt.
const fn = (sonde === "unsicher") ? X.unsicherVergleich : X.ctVergleich;

const zeiger = { "gleich-erstes": [b0, b1], "erstes-letztes": [b1, b2], "gleich-gleich": [b0, b0] }[paar];
if (!zeiger) { console.error("unbekanntes Klassenpaar: " + paar); process.exit(2); }

// Warmlauf: die erste Ausführung ist Liftoff und der erste Aufruf misst den
// Übersetzer, nicht den Code (vgl. feedback: Einzelschuss misst den ersten
// Aufruf).
let senke = 0n;
for (let i = 0; i < 2000; i++) senke += X.ctVergleich(BigInt(a), BigInt(zeiger[0]), LEN, wdh);

const t = process.hrtime.bigint;
for (let i = 0; i < proben; i++) {
  const k = i & 1;
  const p = BigInt(zeiger[k]);
  const t0 = t();
  senke += fn(BigInt(a), p, LEN, wdh);
  const t1 = t();
  console.log(k + " " + (t1 - t0));
}
if (senke === 123456789n) console.error("unerreichbar");
