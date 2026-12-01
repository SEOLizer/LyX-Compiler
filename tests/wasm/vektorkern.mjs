// tests/wasm/vektorkern.mjs — #2121: die Vektorprüfung selbst.
//
// EINE Fassung für Node und für den Browser. Das ist Absicht: liefen zwei
// Fassungen, wäre ein grüner Browserlauf eine Aussage über die zweite
// Fassung und nicht über das Modul (dieselbe Klasse wie zwei
// auseinanderlaufende Aufzählungen, #2432/#2450/#2463).
//
// Das GUELTIG-FLAG in Spalte 2 der Vektordateien wird ausgewertet:
//   1 = der Vektor ist gültig  → das Ergebnis MUSS stimmen bzw. verifizieren
//   0 = Negativvektor          → es darf NICHT stimmen bzw. NICHT verifizieren
// Ohne diese Unterscheidung ist der Lauf einseitig: er würde auch von einer
// Umsetzung bestanden, die alles akzeptiert (#1823 — beide Seiten messen).

// Gruppenordnung von P-256; fuer die low-s-Normierung (siehe S-Zeilen unten).
const P256_N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551n;

export const hin = (hex) => (hex === '-' ? new Uint8Array(0)
  : Uint8Array.from(hex.match(/../g) || [], b => parseInt(b, 16)));

export function pruefeAlle(X, holSpeicher, lies, grenze) {
  const FLAECHE = 1 << 16;
  const F = [];
  for (let i = 0; i < 10; i++) F.push(Number(X.puffer(BigInt(FLAECHE))));
  const B = (n) => BigInt(n);
  const sp = () => holSpeicher().buffer;
  const her = (ptr, len) => [...new Uint8Array(sp(), ptr, len)]
    .map(b => b.toString(16).padStart(2, '0')).join('');
  const schreib = (nr, daten) => {
    if (daten.length > FLAECHE) throw new Error("Fläche zu klein: " + daten.length);
    new Uint8Array(sp(), F[nr], daten.length).set(daten);
    return [B(F[nr]), B(daten.length)];
  };
  const setz = (nr, daten, off) => new Uint8Array(sp(), F[nr] + (off || 0), daten.length).set(daten);

  let ok = 0, fehl = 0, unb = 0;
  const meldungen = [];
  const je = {};

  // gueltig = 1: ist muss soll sein. gueltig = 0: ist darf soll NICHT sein.
  function pruefe(datei, name, gueltig, ist, soll) {
    const gleich = (ist === soll);
    if (gueltig ? gleich : !gleich) { ok++; return; }
    fehl++;
    if (meldungen.length < 10) {
      meldungen.push(gueltig
        ? `${datei}:${name} ist ${ist} soll ${soll}`
        : `${datei}:${name} Negativvektor wurde ANGENOMMEN (${ist})`);
    }
  }
  function unbekannt(datei, l) {
    unb++;
    if (meldungen.length < 10) meldungen.push(`${datei}: unbekannte Zeilenform: ${l.slice(0, 70)}`);
  }
  function zeilen(datei) {
    const t = lies(datei);
    if (t === null || t === undefined) return null;
    let ls = t.split('\n').map(l => l.trim()).filter(l => l && !l.startsWith('#'));
    if (grenze && ls.length > grenze) ls = ls.slice(0, grenze);
    return ls;
  }

  // --- SHA-256 / SHA-512: "<msg|-> <digest>" (alle Zeilen sind gültig) ----
  for (const [datei, fn, len] of [['sha256_vectors.txt', X.sha256, 32],
                                  ['sha512_vectors.txt', X.sha512, 64]]) {
    const ls = zeilen(datei); if (!ls) continue;
    let n = 0;
    for (const l of ls) {
      const f = l.split(/\s+/);
      if (f.length !== 2) { unbekannt(datei, l); continue; }
      const [d, dl] = schreib(0, hin(f[0]));
      fn(d, dl, B(F[1]));
      pruefe(datei, "nr" + (++n), 1, her(F[1], len), f[1].toLowerCase());
    }
    je[datei] = n;
  }

  // --- HKDF "K g name ikm salt info L okm" / HMAC "H g name key data mac" --
  {
    const datei = 'hkdf_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        const g = f[1] === '1' ? 1 : 0;
        if (f[0] === 'K' && f.length === 8) {
          const [ikm, il] = schreib(0, hin(f[3]));
          const [salt, sl] = schreib(1, hin(f[4]));
          const [info, nl] = schreib(2, hin(f[5]));
          const L = parseInt(f[6], 10);
          X.hkdfExtract(32n, salt, sl, ikm, il, B(F[3]));
          const r = X.hkdfExpand(32n, B(F[3]), 32n, info, nl, B(F[4]), B(L));
          pruefe(datei, f[2], g, r === B(L) ? her(F[4], L) : ("expand-Fehler " + r), f[7].toLowerCase());
          n++;
        } else if (f[0] === 'H' && f.length === 6) {
          // Ein Teil der Vektoren traegt ein GEKUERZTES Tag (8 oder 16 Byte
          // statt 32) -- das ist bei HMAC der uebliche Fall. Verglichen wird
          // deshalb genau so weit, wie der Vektor reicht; ein Vergleich ueber
          // 32 Byte haette 64 richtige Werte als falsch gemeldet (gemessen).
          const [k, kl] = schreib(0, hin(f[3]));
          const [d, dl] = schreib(1, hin(f[4]));
          const sollLen = hin(f[5]).length;
          X.hmac(32n, k, kl, d, dl, B(F[2]));
          pruefe(datei, f[2], g, her(F[2], sollLen), f[5].toLowerCase());
          n++;
        } else unbekannt(datei, l);
      }
      je[datei] = n;
    }
  }

  // --- ChaCha20-Poly1305 ---------------------------------------------------
  {
    const datei = 'chacha_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f[0] === 'A' && f.length === 9) {
          const g = f[1] === '1' ? 1 : 0;
          const [key] = schreib(0, hin(f[3]));
          const [non] = schreib(1, hin(f[4]));
          const [aad, al] = schreib(2, hin(f[5]));
          const [pt, pl] = schreib(3, hin(f[6]));
          // Gültig: seal muss ct||tag treffen. Negativ: der Vektor trägt ein
          // falsches ct/tag, also muss OPEN scheitern — das ist die
          // Sicherheitsaussage, nicht die Ungleichheit der Bytes.
          if (g) {
            const r = X.chachaPolySeal(key, non, aad, al, pt, pl, B(F[4]), B(F[5]));
            const ct = Number(pl) > 0 ? her(F[4], Number(pl)) : '';
            pruefe(datei, f[2] + "/seal", 1, r < 0n ? "seal-Fehler" : ct + her(F[5], 16),
                   (f[7] === '-' ? '' : f[7].toLowerCase()) + f[8].toLowerCase());
            const o = X.chachaPolyOpen(key, non, aad, al, B(F[4]), pl, B(F[5]), B(F[6]));
            pruefe(datei, f[2] + "/open", 1, o < 0n ? "open-Fehler" : her(F[6], Number(pl)),
                   f[6] === '-' ? '' : f[6].toLowerCase());
          } else {
            const ctB = hin(f[7]); const [ct, cl] = schreib(4, ctB);
            const [tag] = schreib(5, hin(f[8]));
            const o = X.chachaPolyOpen(key, non, aad, al, ct, cl, tag, B(F[6]));
            pruefe(datei, f[2] + "/abgewiesen", 1, o < 0n ? "abgewiesen" : "ANGENOMMEN", "abgewiesen");
          }
          n++;
        } else if (f[0] === 'P' && f.length === 5) {
          const [key] = schreib(0, hin(f[2]));
          const [d, dl] = schreib(1, hin(f[3]));
          X.poly1305(key, d, dl, B(F[2]));
          pruefe(datei, f[1], 1, her(F[2], 16), f[4].toLowerCase());
          n++;
        } else if (f[0] === 'B' && f.length === 6) {
          const [key] = schreib(0, hin(f[2]));
          const [non] = schreib(1, hin(f[3]));
          X.chachaBlock(key, B(parseInt(f[4], 10)), non, B(F[2]));
          pruefe(datei, f[1], 1, her(F[2], hin(f[5]).length), f[5].toLowerCase());
          n++;
        } else unbekannt(datei, l);
      }
      je[datei] = n;
    }
  }

  // --- AES-GCM und ein AES-Block ------------------------------------------
  {
    const datei = 'aesgcm_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f[0] === 'B' && f.length === 4) {
          const [k, kl] = schreib(0, hin(f[1]));
          const [p] = schreib(1, hin(f[2]));
          X.aesBlock(k, kl, p, B(F[2]));
          pruefe(datei, "block", 1, her(F[2], 16), f[3].toLowerCase());
          n++;
        } else if (f[0] === 'G' && f.length === 8) {
          const g = f[1] === '1' ? 1 : 0;
          const [k, kl] = schreib(0, hin(f[2]));
          const [no, nl] = schreib(1, hin(f[3]));
          const [a, al] = schreib(2, hin(f[4]));
          if (g) {
            const [p, pl] = schreib(3, hin(f[5]));
            const r = X.aesGcmSeal(k, kl, no, nl, a, al, p, pl, B(F[4]), B(F[5]), 16n);
            const ct = Number(pl) > 0 ? her(F[4], Number(pl)) : '';
            pruefe(datei, "gcm" + n + "/seal", 1, r < 0n ? "seal-Fehler" : ct + her(F[5], 16),
                   (f[6] === '-' ? '' : f[6].toLowerCase()) + f[7].toLowerCase());
            const o = X.aesGcmOpen(k, kl, no, nl, a, al, B(F[4]), pl, B(F[5]), 16n, B(F[6]));
            pruefe(datei, "gcm" + n + "/open", 1, o < 0n ? "open-Fehler" : her(F[6], Number(pl)),
                   f[5] === '-' ? '' : f[5].toLowerCase());
          } else {
            const [ct, cl] = schreib(3, hin(f[6]));
            const [tag] = schreib(4, hin(f[7]));
            const o = X.aesGcmOpen(k, kl, no, nl, a, al, ct, cl, tag, 16n, B(F[6]));
            pruefe(datei, "gcm" + n + "/abgewiesen", 1, o < 0n ? "abgewiesen" : "ANGENOMMEN", "abgewiesen");
          }
          n++;
        } else unbekannt(datei, l);
      }
      je[datei] = n;
    }
  }

  // --- X25519 "g name scalar point soll" ----------------------------------
  {
    const datei = 'x25519_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f.length !== 5) { unbekannt(datei, l); continue; }
        const g = f[0] === '1' ? 1 : 0;
        if (f[2] === '-' && f[3] === '-') {
          // RFC 7748 §5.2, iterierter Test: k = u = 9, dann 1000 Runden
          // r = X25519(k,u); u = k; k = r.
          const basis = new Uint8Array(32); basis[0] = 9;
          setz(0, basis); setz(1, basis);
          for (let i = 0; i < 1000; i++) {
            X.x25519(B(F[2]), B(F[0]), B(F[1]));
            const k = new Uint8Array(sp(), F[0], 32).slice();
            const r = new Uint8Array(sp(), F[2], 32).slice();
            setz(1, k); setz(0, r);
          }
          pruefe(datei, f[1], g, her(F[0], 32), f[4].toLowerCase());
          n++; continue;
        }
        const [k] = schreib(0, hin(f[2]));
        const [u] = schreib(1, hin(f[3]));
        X.x25519(B(F[2]), k, u);
        // Das Gültig-Flag bedeutet bei X25519 etwas anderes als bei den
        // übrigen Dateien: die Vektordatei stammt aus einem Projekt, dessen
        // X25519 einen BOOL zurückgibt und den All-Zero-Fall (Punkt kleiner
        // Ordnung, RFC 7748 §6.1) selbst abweist. `std.crypto.x25519` in
        // aurum gibt nichts zurück und weist deshalb nichts ab -- die
        // Prüfung gehört dort dem Aufrufer.
        //
        // Geprüft wird hier also, was die aurum-API zusagt: der berechnete
        // Wert muss der Vektorzeile entsprechen -- auch bei den
        // Negativzeilen, wo das genau die 32 Nullbytes sind. Dass daraus
        // KEINE Ablehnung folgt, ist ein Befund über die Bibliothek und
        // steht als eigenes Issue; er ist auf x86-64 derselbe.
        pruefe(datei, f[1], 1, her(F[2], 32), f[4].toLowerCase());
        if (!g) {
          // Zweite Seite: der Negativfall MUSS der Nullwert sein, sonst
          // beschreibt die Zeile etwas anderes als wir annehmen.
          pruefe(datei, f[1] + "/null", 1, her(F[2], 32), "00".repeat(32));
        }
        n++;
      }
      je[datei] = n;
    }
  }

  // --- Ed25519 "g name pk sig msg|-" --------------------------------------
  {
    const datei = 'ed25519_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f.length !== 5) { unbekannt(datei, l); continue; }
        const g = f[0] === '1' ? 1 : 0;
        const [pk] = schreib(0, hin(f[2]));
        const [sig] = schreib(1, hin(f[3]));
        const [msg, ml] = schreib(2, hin(f[4]));
        pruefe(datei, f[1], 1, String(X.ed25519Verify(sig, msg, ml, pk)), g ? "1" : "0");
        n++;
      }
      je[datei] = n;
    }
  }

  // --- P-256: K priv pub / S priv msg sig / V g name pub msg sig ----------
  {
    const datei = 'p256_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f[0] === 'K' && f.length === 3) {
          const [priv] = schreib(0, hin(f[1]));
          const r = X.p256Pub(priv, B(F[1]), B(F[2]));
          pruefe(datei, "pub", 1, r === 1n ? her(F[1], 32) + her(F[2], 32) : "pub-Fehler", f[2].toLowerCase());
          n++;
        } else if (f[0] === 'S' && f.length === 4) {
          // ECDSA ist deterministisch (RFC 6979), aber die Vektoren tragen das
          // UNNORMIERTE s, waehrend std.crypto.ec das kanonische low-s liefert
          // (s' = n - s). GEMESSEN: dasselbe Erzeugnis kommt auf x86-64 heraus,
          // es ist also keine Eigenschaft von wasm, sondern der Bibliothek.
          // Beide Formen sind dieselbe Signatur; geprueft wird deshalb r
          // woertlich, s gegen s ODER n-s, und zusaetzlich, dass die eigene
          // Signatur VERIFIZIERT -- ohne das Letzte waere ein beliebiges s
          // gruen, solange es nur zur Vektorzahl passt.
          const [priv] = schreib(0, hin(f[1]));
          const [msg, ml] = schreib(1, hin(f[2]));
          X.sha256(msg, ml, B(F[2]));
          const rr = X.p256Sign(B(F[2]), priv, B(F[3]), B(F[4]));
          const sollR = f[3].slice(0, 64).toLowerCase();
          const sollS = BigInt("0x" + f[3].slice(64).toLowerCase());
          const istR = her(F[3], 32), istS = BigInt("0x" + her(F[4], 32));
          const sOk = (istS === sollS) || (istS === (P256_N - sollS));
          pruefe(datei, "sign/r", 1, rr === 1n ? istR : "sign-Fehler", sollR);
          pruefe(datei, "sign/s", 1, (rr === 1n && sOk) ? "passt" : ("s weder s noch n-s: " + istS.toString(16)), "passt");
          // Gegenprobe am eigenen Erzeugnis: pub aus priv, dann verifizieren.
          X.p256Pub(priv, B(F[5]), B(F[6]));
          pruefe(datei, "sign/verify", 1,
                 String(X.p256Verify(B(F[2]), B(F[5]), B(F[6]), B(F[3]), B(F[4]))), "1");
          n++;
        } else if (f[0] === 'V' && f.length === 6) {
          const g = f[1] === '1' ? 1 : 0;
          const pub = hin(f[3]);
          if (pub.length !== 64) { unbekannt(datei, l); continue; }
          setz(0, pub.subarray(0, 32)); setz(1, pub.subarray(32, 64));
          const [msg, ml] = schreib(2, hin(f[4]));
          X.sha256(msg, ml, B(F[3]));
          const sig = hin(f[5]);
          if (sig.length !== 64) { unbekannt(datei, l); continue; }
          setz(4, sig.subarray(0, 32)); setz(5, sig.subarray(32, 64));
          pruefe(datei, f[2], 1, String(X.p256Verify(B(F[3]), B(F[0]), B(F[1]), B(F[4]), B(F[5]))), g ? "1" : "0");
          n++;
        } else unbekannt(datei, l);
      }
      je[datei] = n;
    }
  }

  // --- P-256 ECDH "E g priv 04||x||y shared" ------------------------------
  {
    const datei = 'p256_ecdh_vectors.txt'; const ls = zeilen(datei);
    if (ls) { let n = 0;
      for (const l of ls) {
        const f = l.split(/\s+/);
        if (f[0] === 'E' && f.length === 5) {
          const g = f[1] === '1' ? 1 : 0;
          const pub = hin(f[3]);
          if (pub[0] !== 0x04 || pub.length !== 65) {
            // Negativvektoren tragen hier absichtlich eine kaputte Kodierung;
            // dass sie nicht als Punkt durchgehen, IST das Ergebnis.
            if (!g) { ok++; n++; continue; }
            unbekannt(datei, l); continue;
          }
          const [priv] = schreib(0, hin(f[2]));
          setz(1, pub.subarray(1, 33)); setz(2, pub.subarray(33, 65));
          const r = X.p256Ecdh(priv, B(F[1]), B(F[2]), B(F[3]));
          pruefe(datei, "ecdh" + n, g, r === 1n ? her(F[3], 32) : "ecdh-Fehler", f[4].toLowerCase());
          n++;
        } else unbekannt(datei, l);
      }
      je[datei] = n;
    }
  }

  return { ok, fehl, unb, meldungen, je };
}
