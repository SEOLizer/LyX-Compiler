#!/usr/bin/env python3
"""WERTE statt Formen (#2805, #2806): Graph uebersetzen, auf der XLA-CPU aus
jaxlib AUSFUEHREN und gegen eine numpy-Rechnung halten.

Weder Formpruefer noch Verifier sehen vertauschte Argumente, eine falsche
Vergleichsrichtung oder einen verschobenen Ausschnitt -- erst der Wert.

Aufruf:  stablehlo_werte.py <lyxc> <std-path> <arbeitsverzeichnis>
rc = 0 alle Faelle stimmen, 1 Abweichung, 2 SKIP (kein jaxlib).
Die Puffer-Uebergabe benutzt eine interne Schnittstelle (batched_device_put)
und ist an jaxlib==0.12.1 (requirements-ci.txt) gebunden.
"""
import os
import subprocess
import sys
import types

try:
    import numpy as np
    from jaxlib import _jax, xla_client
except Exception as e:  # noqa: BLE001
    print("SKIP: kein jaxlib (%s) -- ohne Ausfuehrung kein Wertnachweis" % e)
    sys.exit(2)

FAELLE = []   # (Name, Lyx-Quelle, Eingaben, erwartete Ausgabe)


def fall(name, quelle, eingaben, erwartet):
    FAELLE.append((name, quelle, eingaben, erwartet))


def f32(*form, start=1, schritt=1):
    n = int(np.prod(form))
    return (np.arange(n, dtype=np.float32) * schritt + start).reshape(form)


# ---- #2805: Aufrufe ----------------------------------------------------------
a, b = f32(2, 3), f32(2, 3, start=10, schritt=3)
# diff ist nicht kommutativ (Argumentreihenfolge), wird zweimal und ueber eine
# Zwischenstufe gerufen (Rautenform im Aufrufgraphen).
fall("aufrufe", """
pub fn main(a: Tensor[2,3,f32], b: Tensor[2,3,f32]): Tensor[2,3,f32] {
  var x := diff(b, a);
  var y := stufe(x, a);
  return diff(y, x);
}
pub fn stufe(p: Tensor[2,3,f32], q: Tensor[2,3,f32]): Tensor[2,3,f32] { return diff(p, q) * 5.0; }
pub fn diff(p: Tensor[2,3,f32], q: Tensor[2,3,f32]): Tensor[2,3,f32] { return p - q; }
""", [a, b], (((b - a) - a) * 5) - (b - a))


def ausfuehren(pfad, eingaben):
    client = xla_client.make_cpu_client()
    dev = client.local_devices()[0]
    devs = xla_client.DeviceList((dev,))
    exe = client.compile_and_load(open(pfad).read(), devs, xla_client.CompileOptions())
    sh = _jax.SingleDeviceSharding(dev)
    puffer = [_jax.batched_device_put(
        types.SimpleNamespace(dtype=x.dtype, shape=x.shape, weak_type=False),
        sh, [x], devs, enable_x64=True) for x in eingaben]
    r = exe.execute_sharded(puffer).disassemble_into_single_device_arrays()
    return np.asarray(r[0][0])


def main(lyxc, std, arbeit):
    fehler = 0
    for name, quelle, eingaben, erwartet in FAELLE:
        src = os.path.join(arbeit, "w_%s.lyx" % name)
        out = os.path.join(arbeit, "w_%s.mlir" % name)
        with open(src, "w") as f:
            f.write(quelle)
        r = subprocess.run([lyxc, "--std-path=" + std, "--target=stablehlo", src, "-o", out],
                           capture_output=True, text=True)
        if r.returncode != 0:
            print("FAIL Werte %s: uebersetzt nicht: %s%s" % (name, r.stdout, r.stderr))
            fehler += 1
            continue
        pruef = os.path.join(os.path.dirname(os.path.abspath(__file__)), "mlir_pruefen.py")
        p = subprocess.run([sys.executable, "-I", pruef, out], capture_output=True, text=True)
        if p.returncode != 0:
            print("FAIL Werte %s: Formpruefer lehnt ab: %s" % (name, p.stdout))
            fehler += 1
        try:
            ist = ausfuehren(out, eingaben)
        except Exception as e:  # noqa: BLE001
            print("FAIL Werte %s: XLA lehnt ab: %s" % (name, str(e)[:600]))
            fehler += 1
            continue
        erw = np.asarray(erwartet)
        gleich = ist.shape == erw.shape and ist.dtype == erw.dtype and np.allclose(
            ist.astype(np.float64), erw.astype(np.float64), rtol=1e-5, atol=1e-6, equal_nan=True)
        if gleich:
            print("PASS Werte %s" % name)
        else:
            print("FAIL Werte %s: erwartet %s %r, gerechnet %s %r"
                  % (name, erw.dtype, erw.tolist(), ist.dtype, ist.tolist()))
            fehler += 1
    return 1 if fehler else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:4]))
