// examples/wasm/wirt.mjs — #2121: der ganze Wirt fuer ein Lyx-wasm32-Modul.
//
//   node examples/wasm/wirt.mjs sha256.wasm
//
// Drei Importe, ein Export-Aufruf. Mehr braucht ein Lyx-Modul nicht: kein
// WASI, keine Laufzeitbibliothek, kein Emscripten-Vorbau.

import fs from 'fs';

const datei = process.argv[2];
if (!datei) {
  console.error("Aufruf: node wirt.mjs <modul.wasm> [funktion] [argumente...]");
  process.exit(2);
}

const bytes = fs.readFileSync(datei);
if (!WebAssembly.validate(bytes)) {
  console.error("Kein gueltiges wasm-Modul: " + datei);
  process.exit(3);
}

let speicher;
const dec = new TextDecoder();

class ModulEnde extends Error {
  constructor(code) { super("Exit " + code); this.code = code; }
}

const env = {
  // fd 1 = stdout, 2 = stderr. Im Browser steht hier console.log/console.error.
  write: (fd, ptr, len) => {
    const text = dec.decode(new Uint8Array(speicher.buffer, ptr, len));
    if (fd === 2) process.stderr.write(text); else process.stdout.write(text);
  },
  // Die Quelle von std.crypto.rand. getRandomValues fuellt hoechstens 65536
  // Byte je Aufruf, deshalb in Stuecken.
  random: (ptr, len) => {
    const ziel = new Uint8Array(speicher.buffer, ptr, len);
    for (let off = 0; off < len; off += 65536) {
      globalThis.crypto.getRandomValues(ziel.subarray(off, Math.min(off + 65536, len)));
    }
    return len;
  },
  exit: (code) => { throw new ModulEnde(code); },
};

const instanz = new WebAssembly.Instance(new WebAssembly.Module(bytes), { env });
speicher = instanz.exports.memory;

const name = process.argv[3] || "main";
const args = process.argv.slice(4).map(BigInt);

try {
  const wert = instanz.exports[name](...args);
  console.log(name + " -> " + wert);
  if (name === "main") process.exit(Number(BigInt(wert) & 0xFFn));
} catch (e) {
  if (e instanceof ModulEnde) process.exit(e.code & 0xFF);
  // Ein Trap des Moduls (Division durch Null, verletzte Zusicherung,
  // Kellerueberlauf, erschoepfter Speicher) kommt hier als RuntimeError an.
  console.error("Modul abgebrochen: " + e.message);
  process.exit(70);
}
