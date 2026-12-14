#!/usr/bin/env python3
"""Externe Syntaxabnahme fuer erzeugten StableHLO-Text (#2808).

WARUM ES DIESES SCRIPT GIBT, NEBEN tests/lib/mlir_pruefen.py

`mlir_pruefen.py` ist eine zweite, unabhaengige Umsetzung der FORMRECHNUNG:
es liest die Typen aus dem Text und rechnet jede Ergebnisform selbst nach.
Was es nicht kann, ist die Frage, ob ein echter MLIR/StableHLO-Leser den Text
annimmt -- Attributschreibweisen (`array<i64: ...>`, `#stablehlo<precision
DEFAULT>`, `dense<...>`), die generische Operationsform und die `func.func`-
Huelle stammen aus der Spezifikation, nicht aus einem Parserlauf. Ein falsch
geschriebenes Attribut waere dort gruen.

Dieses Script legt den Text deshalb dem Parser und dem Verifier des echten
Dialekts vor. Der Leser kommt aus dem Binaerpaket `jaxlib`
(`jaxlib/mlir/_mlir_libs/_stablehlo.so`) -- kein Bau aus Quellen, kein Bazel,
kein LLVM-Fremdbaum. Fehlt das Paket, meldet das Script SKIP (rc=2) mit Grund;
der Aufrufer darf daraus kein Gruen machen.

GEMESSEN WIRD NICHT NUR DIE ANNAHME. Vor der ersten Datei prueft das Script
seine eigenen Zaehne: fuenf verfaelschte Module (falsche Ergebnisform,
unbekannter Enum-Wert, doppelt definierter SSA-Wert, falsche
broadcast_dimensions, falsche Kontraktionsachse) MUESSEN abgewiesen werden.
Ein Abnahmewerkzeug, das alles annimmt, meldet sonst gruen, ohne etwas zu
pruefen -- dieselbe Klasse wie jeder Invariantentest.

Aufruf:  stablehlo_abnahme.py <datei.mlir> [...]
rc = 0  alle angenommen und verifiziert
rc = 1  mindestens eine abgelehnt, oder die Selbstpruefung hat keine Zaehne
rc = 2  kein Leser vorhanden (SKIP, mit Grund auf stdout)
"""
import sys

GRUND_FEHLT = (
    "SKIP: kein MLIR/StableHLO-Leser -- `pip install jaxlib` (Binaerpaket, "
    "bringt jaxlib/mlir/_mlir_libs/_stablehlo.so mit). Ohne ihn ist die "
    "Syntax nur gegen die Spezifikation gelesen, nicht gegen einen Parser."
)

try:
    from jaxlib.mlir import ir
    from jaxlib.mlir.dialects import chlo, stablehlo
    from jaxlib.mlir._mlir_libs import _jax_mlir_ext
except Exception as e:  # noqa: BLE001 -- jede Importursache heisst hier dasselbe
    print(GRUND_FEHLT)
    print(f"  (Import schlug fehl: {e})")
    sys.exit(2)


def kontext():
    """Kontext mit stablehlo UND den Oberdialekten (func, builtin, ...).

    Ohne `register_dialects` fehlt `func`, und JEDE Datei wird mit
    "Dialect `func' not found" abgewiesen -- ein Werkzeugfehler, der wie ein
    Befund am Erzeugnis aussieht. Genau das ist beim Vorbereiten von #2808
    zuerst passiert.
    """
    ctx = ir.Context()
    stablehlo.register_dialect(ctx)
    chlo.register_dialect(ctx)
    reg = ir.DialectRegistry()
    _jax_mlir_ext.register_dialects(reg)
    ctx.append_dialect_registry(reg)
    ctx.load_all_available_dialects()
    ctx.allow_unregistered_dialects = False
    return ctx


def lesen(text):
    """(True, "") wenn Parser UND Verifier den Text annehmen, sonst (False, Meldung)."""
    with kontext():
        try:
            m = ir.Module.parse(text)
        except Exception as e:  # noqa: BLE001
            return False, str(e)
        try:
            m.operation.verify()
        except Exception as e:  # noqa: BLE001
            return False, str(e)
        return True, ""


# Ein Modul in der Gestalt, die das Ziel erzeugt. Dient nur der Selbstpruefung;
# die echten Module kommen als Argumente.
GUT = """module @lyx {
  func.func @main(%arg0: tensor<8x128xf32>, %arg1: tensor<128x64xf32>, %arg2: tensor<64xf32>) -> tensor<8x64xf32> {
    %0 = "stablehlo.dot_general"(%arg0, %arg1) {dot_dimension_numbers = #stablehlo.dot<lhs_contracting_dimensions = [1], rhs_contracting_dimensions = [0]>, precision_config = [#stablehlo<precision DEFAULT>, #stablehlo<precision DEFAULT>]} : (tensor<8x128xf32>, tensor<128x64xf32>) -> tensor<8x64xf32>
    %1 = "stablehlo.broadcast_in_dim"(%arg2) {broadcast_dimensions = array<i64: 1>} : (tensor<64xf32>) -> tensor<8x64xf32>
    %2 = "stablehlo.add"(%0, %1) : (tensor<8x64xf32>, tensor<8x64xf32>) -> tensor<8x64xf32>
    "func.return"(%2) : (tensor<8x64xf32>) -> ()
  }
}
"""

# (Name, alt, neu) -- jede Verfaelschung trifft GENAU EINEN Posten.
ZAEHNE = [
    ("falsche Ergebnisbreite", "-> tensor<8x64xf32> {", "-> tensor<8x65xf32> {"),
    ("unbekannter Enum-Wert", "precision DEFAULT", "precision DEFAULTS"),
    ("SSA-Wert doppelt definiert", '%2 = "stablehlo.add"', '%1 = "stablehlo.add"'),
    ("falsche broadcast_dimensions", "array<i64: 1>", "array<i64: 0>"),
    ("falsche Kontraktionsachse", "lhs_contracting_dimensions = [1]",
     "lhs_contracting_dimensions = [0]"),
]


def selbstpruefung():
    """Der Leser muss das gute Modul annehmen und jede Verfaelschung abweisen."""
    fehler = 0
    ok, meldung = lesen(GUT)
    if not ok:
        print("FAIL Selbstpruefung: der Leser weist schon das gute Modul ab:")
        print(meldung)
        return 1
    print("PASS Selbstpruefung: Referenzmodul angenommen und verifiziert")
    for name, alt, neu in ZAEHNE:
        if alt not in GUT:
            print(f"FAIL Selbstpruefung: Verfaelschung '{name}' greift nicht "
                  f"-- '{alt}' steht nicht im Referenzmodul")
            fehler += 1
            continue
        ok, _ = lesen(GUT.replace(alt, neu, 1))
        if ok:
            print(f"FAIL Selbstpruefung: '{name}' wurde ANGENOMMEN "
                  f"-- der Leser hat an dieser Stelle keine Zaehne")
            fehler += 1
        else:
            print(f"PASS Selbstpruefung: '{name}' wird abgewiesen")
    return 1 if fehler else 0


def main(pfade):
    if selbstpruefung() != 0:
        return 1
    if not pfade:
        print("FAIL: keine Datei uebergeben -- eine bestandene Selbstpruefung "
              "allein belegt nichts ueber das Erzeugnis")
        return 1
    fehler = 0
    for p in pfade:
        with open(p, encoding="utf-8") as f:
            text = f.read()
        ok, meldung = lesen(text)
        if ok:
            print(f"PASS externer Leser: {p} angenommen und verifiziert")
        else:
            print(f"FAIL externer Leser: {p} abgelehnt:")
            print(meldung)
            fehler += 1
    return 1 if fehler else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
