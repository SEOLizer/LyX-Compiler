"""Unabhaengige Orakel der Faelle. Kein Aufruf des Compilers, keine Schleife ueber Runden."""
M = 1 << 32
A, C = 1664525, 1013904223


def affine_pow(rounds):
    """(a, c) mit x_r = a*x + c (mod 2^32) nach `rounds` Runden, durch wiederholtes Quadrieren."""
    ra, rc = 1, 0                  # Identitaet
    ba, bc = A, C
    while rounds:
        if rounds & 1:             # r := b nach r
            ra, rc = (ba * ra) % M, (ba * rc + bc) % M
        ba, bc = (ba * ba) % M, (ba * bc + bc) % M
        rounds >>= 1
    return ra, rc


def affine_u32_v1(length, rounds):
    """Erwartete Ausgabe von arr_u32 als Liste der Elemente."""
    a, c = affine_pow(rounds)
    return [(a * ((i * 2654435761) % M) + c) % M for i in range(length)]


ORACLES = {"affine-u32-v1": affine_u32_v1}
