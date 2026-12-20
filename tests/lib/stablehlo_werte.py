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


# ---- #2806 ------------------------------------------------------------------
def gr(sig, rumpf):
    return "pub fn main(%s {\n%s\n}\n" % (sig, rumpf)


T23 = "Tensor[2,3,f32]"
x = np.array([[1, -2, 3], [4, 5, -6]], np.float32)
y = np.array([[1, 2, -3], [7, 5, -8]], np.float32)
for name, op, fn in [("eq", "==", np.equal), ("ne", "!=", np.not_equal), ("lt", "<", np.less),
                     ("le", "<=", np.less_equal), ("gt", ">", np.greater), ("ge", ">=", np.greater_equal)]:
    fall("vergleich_" + name, gr("a: %s, b: %s): Tensor[2,3,i1]" % (T23, T23), "return a %s b;" % op),
         [x, y], fn(x, y))
fall("select_logik", gr("a: %s, b: %s): %s" % (T23, T23, T23), """
  var m := And(a > 0.0, Not(a >= b));
  var n := Or(m, a == -6.0);
  var c := Select(n, a, b);
  return Select(c > 4.0, 4.0, c);"""),
     [x, y], np.minimum(np.where(((x > 0) & ~(x >= y)) | (x == -6), x, y), 4).astype(np.float32))

t = f32(3, 4)
fall("slice", gr("a: Tensor[3,4,f32]): Tensor[2,2,f32]", "return Slice(a, [1,0], [3,4], [1,2]);"),
     [t], t[1:3, 0:4:2])
fall("concat", gr("a: %s, b: Tensor[2,2,f32]): Tensor[2,8,f32]" % T23, "return Concat(a, b, a, 1);"),
     [x, f32(2, 2)], np.concatenate([x, f32(2, 2), x], 1))
fall("pad", gr("a: %s): Tensor[4,7,f32]" % T23, "return Pad(a, -1.5, [1,0], [0,2], [1,1]);"),
     [x], np.array([[-1.5] * 7, [1, -1.5, -2, -1.5, 3, -1.5, -1.5], [-1.5] * 7,
                    [4, -1.5, 5, -1.5, -6, -1.5, -1.5]], np.float32))
fall("iota", gr("a: %s): Tensor[2,3,i32]" % T23, "return ConvertI32(a) * 0 + Iota([2,3], 1);"),
     [x], np.array([[0, 1, 2], [0, 1, 2]], np.int32))
erw = t.copy()
erw[1:3, 2:4] = [[70, 71], [72, 73]]
fall("dynamic_update_slice",
     gr("a: Tensor[3,4,f32], u: Tensor[2,2,f32]): Tensor[3,4,f32]", "return DynamicUpdateSlice(a, u, [1,2]);"),
     [t, f32(2, 2, start=70)], erw)

p, q = f32(2, 3, 4), f32(2, 4, 5, start=-7)
fall("stapel_dot", gr("a: Tensor[2,3,4,f32], b: Tensor[2,4,5,f32]): Tensor[2,3,5,f32]", "return Dot(a, b);"),
     [p, q], np.matmul(p, q))


def conv(x, k, schritt=1, rand=((0, 0), (0, 0)), kd=1, ed=1, gruppen=1):
    """Vierfachschleife nach Definition -- unabhaengig von XLA."""
    N, C, H, W = x.shape
    O, I, h, w = k.shape
    gross = np.zeros((N, C, (H - 1) * ed + 1, (W - 1) * ed + 1))
    gross[:, :, ::ed, ::ed] = x
    gross = np.pad(gross, ((0, 0), (0, 0)) + tuple(rand))
    fh, fw = (h - 1) * kd + 1, (w - 1) * kd + 1
    out = np.zeros((N, O, (gross.shape[2] - fh) // schritt + 1, (gross.shape[3] - fw) // schritt + 1))
    for o in range(O):
        g = o // (O // gruppen)
        for i in range(out.shape[2]):
            for j in range(out.shape[3]):
                ausschnitt = gross[:, g * I:(g + 1) * I, i * schritt:i * schritt + fh:kd, j * schritt:j * schritt + fw:kd]
                out[:, o, i, j] = (ausschnitt * k[o]).sum((1, 2, 3))
    return out.astype(np.float32)


ci = f32(1, 2, 5, 6)
ck1 = f32(4, 1, 2, 2, start=-5)
for name, args, form, kw in [
        ("faltung_schlicht", "", "1,4,4,5", {"gruppen": 1}),
        ("faltung_schritt_rand", ", [2,2], [1,0,2,1]", None, {"schritt": 2, "rand": ((1, 0), (2, 1))}),
        ("faltung_kerndehnung", ", [1,1], [0,0,0,0], [2,2]", None, {"kd": 2}),
        ("faltung_eingabedehnung", ", [1,1], [0,0,0,0], [1,1], [2,2]", None, {"ed": 2}),
        ("faltung_gruppen", ", [1,1], [0,0,0,0], [1,1], [1,1], 2", None, {"gruppen": 2})]:
    g = kw.get("gruppen", 1)
    k = ck1 if name == "faltung_gruppen" else f32(4, 2, 2, 2, start=-9)
    e = conv(ci, k, **kw)
    fall(name, gr("a: Tensor[1,2,5,6,f32], k: Tensor[%s,f32]): Tensor[%s,f32]"
                  % (",".join(map(str, k.shape)), ",".join(map(str, e.shape))), "return Conv(a, k%s);" % args),
         [ci, k], e)

c = np.array([[[3, -1, 2], [0, 9, 9]], [[-5, -4, -6], [8, 1, 8]]], np.float32)
sig = "a: Tensor[2,2,3,f32]): "
for name, fn, red in [("sum", "ReduceSum", np.sum), ("max", "ReduceMax", np.max),
                      ("min", "ReduceMin", np.min), ("prod", "ReduceProd", np.prod)]:
    fall("reduce_" + name, gr(sig + "Tensor[2,f32]", "return %s(a, [0,2]);" % fn), [c], red(c, (0, 2)))
fall("reduce_skalar_zurueck", gr(sig + "Tensor[2,2,3,f32]", "return a - Broadcast(ReduceMax(a, [0,1,2]), [2,2,3]);"),
     [c], c - c.max())
inf = np.full((2, 3), -np.inf, np.float32)
fall("reduce_max_minus_unendlich", gr("a: %s): Tensor[2,f32]" % T23, "return ReduceMax(a, 1);"),
     [inf], inf.max(1))
fall("argmax", gr(sig + "Tensor[2,2,i32]", "return ArgMax(a, 2);"), [c], c.argmax(2).astype(np.int32))
fall("argmax_mitte", gr(sig + "Tensor[2,3,i32]", "return ArgMax(a, 1);"), [c], c.argmax(1).astype(np.int32))
mn = np.array([[1, np.nan, 5], [-np.inf, -np.inf, -np.inf]], np.float32)
fall("argmax_nan_unendlich", gr("a: %s): Tensor[2,i32]" % T23, "return ArgMax(a, 1);"),
     [mn], mn.argmax(1).astype(np.int32))
fall("expm1", gr("a: %s): %s" % (T23, T23), "return Expm1(a * 0.5);"), [x], np.expm1(x * np.float32(0.5)))
fall("log1p", gr("a: %s): %s" % (T23, T23), "return Log1p(Abs(a));"), [x], np.log1p(np.abs(x)))
for name, dt in [("f16", np.float16), ("f64", np.float64), ("u8", np.uint8), ("u16", np.uint16), ("u32", np.uint32)]:
    a = np.array([1, 7, 200], dt)
    b = np.array([3, 2, 100], dt)
    fall("typ_" + name, gr("a: Tensor[3,%s], b: Tensor[3,%s]): Tensor[3,%s]" % (name, name, name),
                           "return Maximum(a, b) * 1 + Broadcast(ReduceMin(b, 0), [3]);"),
         [a, b], (np.maximum(a, b) + b.min()).astype(dt))
a = np.array([0, 2, -3], np.float32)
fall("convert", gr("a: Tensor[3,f32]): Tensor[3,i32]",
                   "return ConvertI32(ConvertI1(a)) + ConvertI32(ConvertU8(ConvertF64(ConvertF16(ConvertU16(ConvertU32(Abs(a)))))));"),
     [a], (a != 0).astype(np.int32) + np.abs(a).astype(np.int32))


# Softmax ueber die LETZTE Achse aus den Bausteinen.
s_in = np.array([[1, 2, 3], [1000, 1001, 999]], np.float32)
s_e = np.exp(s_in - s_in.max(1, keepdims=True))
fall("softmax_bausteine", gr("a: %s): %s" % (T23, T23), """
  var e := Exponential(a - Broadcast(Reshape(ReduceMax(a, 1), [2,1]), [2,3]));
  return e / Broadcast(Reshape(ReduceSum(e, 1), [2,1]), [2,3]);"""),
     [s_in], s_e / s_e.sum(1, keepdims=True))

# Die Anfangswerte JEDES Elementtyps: ist die Achse voll vom kleinsten (bzw.
# groessten) Wert des Typs, muss genau er herauskommen. Ein falscher
# Anfangswert (-FLT_MAX statt -inf, vertippte Bitmaske) faellt nur hier auf.
try:
    from ml_dtypes import bfloat16
except ImportError:
    bfloat16 = None
for name, dt in [("bf16", bfloat16), ("f16", np.float16), ("f32", np.float32), ("f64", np.float64),
                 ("i8", np.int8), ("i32", np.int32), ("u8", np.uint8), ("u16", np.uint16), ("u32", np.uint32)]:
    if dt is None:
        continue
    if name in ("bf16", "f16", "f32", "f64"):
        unten, oben = -np.inf, np.inf
    else:
        unten, oben = np.iinfo(dt).min, np.iinfo(dt).max
    for op, wert in [("ReduceMax", unten), ("ReduceMin", oben)]:
        fall("anfangswert_%s_%s" % (op, name), gr("a: Tensor[3,%s]): Tensor[3,%s]" % (name, name),
             "return Broadcast(%s(a, 0), [3]);" % op),
             [np.full(3, wert, dt)], np.full(3, wert, dt))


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
    # _single_device_array_..: np.asarray allein liefert bei bfloat16 ein
    # Objektfeld statt der Zahlen.
    return r[0][0]._single_device_array_to_np_array_did_copy()[0]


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
