"""Selbsttests des Messdienstes (Konzept Abschnitt 11, Mindesttests). Ohne Compiler lauffaehig."""
import json, random, tempfile, unittest
from pathlib import Path

from bench import oracle, runner as R, stats


class Statistik(unittest.TestCase):
    def test_positionen_aus_dem_konzept(self):
        self.assertEqual(stats.interval_k(20, 0.05), 6)       # Positionen 6 und 15
        self.assertEqual(stats.interval_k(20, 0.01), 4)       # fuenf Fragen: Positionen 4 und 17
        self.assertIsNone(stats.interval_k(5, 0.05))          # 2/32 > 0,05: offen
        self.assertEqual(stats.interval_k(6, 0.05), 1)
        self.assertEqual(stats.interval(list(range(1, 21)), 0.05), (6, 15))

    def test_regression_und_verbesserung_synthetisch(self):
        rng = random.Random(7)
        mehr = [1.10 * (1 + rng.uniform(-.005, .005)) for _ in range(20)]
        weniger = [0.90 * (1 + rng.uniform(-.005, .005)) for _ in range(20)]
        self.assertEqual(stats.decide(mehr, 0.03)["status"], "REGRESSION")
        self.assertEqual(stats.decide(weniger, 0.03)["status"], "IMPROVEMENT")

    def test_gleichwertig_und_offen(self):
        self.assertEqual(stats.decide([0.99 + i * .001 for i in range(20)], 0.03)["status"], "EQUIVALENT")
        self.assertEqual(stats.decide([0.90 + i * .01 for i in range(20)], 0.03)["status"], "INCONCLUSIVE")

    def test_schnelllauf_gibt_nie_freigabe(self):
        self.assertEqual(stats.decide([1.5] * 20, 0.03, exploratory=True)["status"], "EXPLORATORY")

    def test_deterministisch(self):
        x = [1.0, 1.2, 0.9, 1.1, 1.05, 0.97, 1.02, 1.3]
        self.assertEqual(stats.decide(x, 0.03), stats.decide(list(x), 0.03))


class Orakel(unittest.TestCase):
    def test_gegen_schleife(self):
        for rounds in (1, 2, 5, 1000):
            exp = []
            for i in range(9):
                x = (i * 2654435761) % 2 ** 32
                for _ in range(rounds):
                    x = (1664525 * x + 1013904223) % 2 ** 32
                exp.append(x)
            self.assertEqual(oracle.affine_u32_v1(9, rounds), exp)


class Pruefung(unittest.TestCase):
    exp = ["5", "6", "7"]

    def out(self, vals, ns=100, el=3):
        return f"kernel_ns={ns}\nelements={el}\n" + "\n".join(vals) + "\n"

    def test_gut(self):
        self.assertEqual(R.check_output(self.out(self.exp), self.exp, 3), 100)

    def test_letztes_element_falsch(self):
        with self.assertRaisesRegex(R.Invalid, "Element 2: erhalten 8, erwartet 7"):
            R.check_output(self.out(["5", "6", "8"]), self.exp, 3)

    def test_nenner_dauer_laenge(self):
        for bad in (self.out(self.exp, el=4), self.out(self.exp, ns=0), self.out(self.exp[:2])):
            with self.assertRaises(R.Invalid):
                R.check_output(bad, self.exp, 3)


class Plan(unittest.TestCase):
    def test_ab_ba_gleich_viele(self):
        for n in (6, 10, 20, 7):
            o = R.schedule(n, 42)
            self.assertLessEqual(abs(o.count("AB") - o.count("BA")), 1)
            self.assertEqual(o, R.schedule(n, 42))


class Integritaet(unittest.TestCase):
    def mk(self):
        d = Path(tempfile.mkdtemp())
        (d / "samples.jsonl").write_text('{"a":1}\n')
        (d / "plan.json").write_text("{}\n")
        R.seal(d)
        return d

    def test_ok_und_manipulation(self):
        d = self.mk()
        self.assertEqual(R.verify(d), [])
        (d / "samples.jsonl").write_text('{"a":2}\n')
        self.assertTrue(any("samples.jsonl" in e for e in R.verify(d)))

    def test_ohne_complete_nie_gruen(self):
        d = self.mk()
        (d / "COMPLETE").unlink()
        self.assertTrue(R.verify(d))

    def test_summarize_unvollstaendig(self):
        plan = {"profile": "release", "pairs": 2, "delta": .03, "family_size_m": 1}
        mk = lambda v, p: {"variant": v, "pair": p, "phase": "measure", "raw_ns": 10, "elements": 1}
        s = R.summarize(plan, [mk("A", 0), mk("B", 0), mk("B", 1)])   # B ohne A
        self.assertEqual(s["status"], "INCOMPLETE")


if __name__ == "__main__":
    unittest.main()
