"""Auswertung gepaarter Messungen (Benchmark-Konzept 1.0, Abschnitt 8).

Liest nur Zahlen, kennt keine Dateien: gleiche Eingabe, gleiche Entscheidung.
STATS_VERSION erhoeht sich bei jeder Aenderung der Rechenvorschrift.
"""
from math import comb

STATS_VERSION = "1"


def median(xs):
    s = sorted(xs)
    n = len(s)
    if n == 0:
        raise ValueError("leere Reihe")
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2


def mad(xs):
    m = median(xs)
    return median([abs(x - m) for x in xs])


def interval_k(n, alpha):
    """Groesstes k>=1 mit 2*sum_{j<k} C(n,j)/2^n <= alpha; None wenn keins."""
    best = None
    cum = 0
    for k in range(1, n // 2 + 1):
        cum += comb(n, k - 1)
        if 2 * cum / 2 ** n <= alpha:
            best = k
        else:
            break
    return best


def interval(ratios, alpha):
    """Verteilungsfreies Intervall [x_k, x_(n-k+1)] fuer den Median, oder None."""
    n = len(ratios)
    k = interval_k(n, alpha)
    if k is None:
        return None
    s = sorted(ratios)
    return s[k - 1], s[n - k]


def decide(ratios, delta, m=1, exploratory=False):
    """Entscheidungstabelle 8.3 fuer gueltige Paare. ratios[i] = B_i / A_i (Kosten)."""
    r = median(ratios)
    ci = interval(ratios, 0.05 / m)
    out = {"n": len(ratios), "R": r, "change_pct": 100 * (r - 1), "mad": mad(ratios),
           "alpha": 0.05 / m, "delta": delta, "L": None, "U": None}
    if ci is None:
        out["status"] = "EXPLORATORY" if exploratory else "INCONCLUSIVE"
        return out
    lo, hi = ci
    out["L"], out["U"] = lo, hi
    if exploratory:
        out["status"] = "EXPLORATORY"
    elif lo > 1 + delta:
        out["status"] = "REGRESSION"
    elif hi < 1 - delta:
        out["status"] = "IMPROVEMENT"
    elif lo >= 1 - delta and hi <= 1 + delta:
        out["status"] = "EQUIVALENT"
    else:
        out["status"] = "INCONCLUSIVE"
    return out
