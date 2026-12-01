// tests/wasm/vektoren.mjs — #2121: Node-Wirt für die Vektorprüfung.
//
//   node tests/wasm/vektoren.mjs <modul.wasm> <vektorverzeichnis> [grenze]
//
// Die Prüfung selbst steht in vektorkern.mjs und ist dieselbe wie im
// Browser; hier stehen nur Dateizugriff und die drei Importe.

import fs from 'fs';
import path from 'path';
import { pruefeAlle } from './vektorkern.mjs';

const [modulDatei, vektorDir, grenzeArg] = process.argv.slice(2);
if (!modulDatei || !vektorDir) {
  console.error("Aufruf: node vektoren.mjs <modul.wasm> <vektorverzeichnis> [grenze]");
  process.exit(2);
}
const grenze = grenzeArg ? parseInt(grenzeArg, 10) : 0;

const bytes = fs.readFileSync(modulDatei);
if (!WebAssembly.validate(bytes)) { console.error("UNGUELTIGES MODUL"); process.exit(3); }

let speicher;
const dec = new TextDecoder();
const env = {
  write: (fd, ptr, len) => {
    const t = dec.decode(new Uint8Array(speicher.buffer, ptr, len));
    if (fd === 2) process.stderr.write(t); else process.stdout.write(t);
  },
  random: (ptr, len) => { globalThis.crypto.getRandomValues(new Uint8Array(speicher.buffer, ptr, len)); return len; },
  exit: (code) => { throw new Error("Modul beendet mit " + code); },
};
const inst = new WebAssembly.Instance(new WebAssembly.Module(bytes), { env });
speicher = inst.exports.memory;

const lies = (datei) => {
  const p = path.join(vektorDir, datei);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : null;
};

const r = pruefeAlle(inst.exports, () => speicher, lies, grenze);
for (const [d, n] of Object.entries(r.je)) console.log(`${d}: ${n} Zeilen`);
for (const m of r.meldungen) console.log("FEHLER " + m);
console.log(`Ergebnis: ${r.ok} Pruefungen richtig, ${r.fehl} falsch, ${r.unb} unbekannte Zeilen`);
process.exit(r.fehl === 0 && r.unb === 0 ? 0 : 1);
