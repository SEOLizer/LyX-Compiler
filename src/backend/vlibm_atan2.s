// #2901 Stufe 3: gepackter Schnellweg fuer atan2 (2 Bahnen, SSE2) fuer std/vlibm.lyx.
// ERZEUGT aus der Rechenfolge von lmAtan2/lmAtan in std/libm.lyx (gleiche Reihenfolge,
// kein FMA, die beiden muessen bitgleich bleiben, tests/vlibm_2901_stufe3_test.sh):
// a = |y| / |x|, Bereichswahl id -1..3 ueber Masken statt Sprung (Zaehler/Nenner und
// atanHi/atanLo je Lane gewaehlt), Polynom s1/s2, dann pi - t bei x < 0 und mal -1 bei y < 0.
// Gerechnet wird nur, wenn BEIDE Lanes 0 < |y|,|x| < Inf und |y|/|x| <= 2^66 erfuellen
// (NaN, 0, Inf, riesiges Verhaeltnis halten vor dem Paar an; dieses Paar rechnet lmAtan2).
// ABI (vier Argumente): rdi = y-Feld, rsi = x-Feld, rdx = aus, rcx = n;
// rax = Zahl der gerechneten Elemente (gerade). Nur rax, r8, xmm0..xmm7 und 128 Byte Stapel.
// Kein ret: der Block laeuft ins Ende. Nach jeder Aenderung: bash tools/gen_vlibm_kern.sh
.intel_syntax noprefix
    sub rsp, 128
    xor eax, eax
L_top:
    lea r8, [rax+2]
    cmp r8, rcx
    jg L_done
    // Pruefung: 0 < |y| < Inf, 0 < |x| < Inf, |y|/|x| <= 2^66 (sonst haelt der Kern vor dem Paar an)
    movupd xmm0, [rdi+rax*8]
    movupd xmm7, [rip+K_abs]
    andpd xmm0, xmm7
    movupd xmm1, [rsi+rax*8]
    andpd xmm1, xmm7
    xorpd xmm2, xmm2
    cmpltpd xmm2, xmm0
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_inf]
    cmpltpd xmm3, xmm7
    andpd xmm2, xmm3
    xorpd xmm3, xmm3
    cmpltpd xmm3, xmm1
    andpd xmm2, xmm3
    movapd xmm3, xmm1
    cmpltpd xmm3, xmm7
    andpd xmm2, xmm3
    divpd xmm0, xmm1
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_lim66]
    cmplepd xmm3, xmm7
    andpd xmm2, xmm3
    movmskpd r8d, xmm2
    cmp r8d, 3
    jne L_done
    movupd [rsp+0], xmm0
    // Masken c1..c4: a >= 0.4375 / 0.6875 / 1.1875 / 2.4375 (id = -1, 0, 1, 2, 3 wie lmAtan)
    movupd xmm7, [rip+K_t1]
    cmplepd xmm7, xmm0
    movupd [rsp+16], xmm7
    movupd xmm7, [rip+K_t2]
    cmplepd xmm7, xmm0
    movupd [rsp+32], xmm7
    movupd xmm7, [rip+K_t3]
    cmplepd xmm7, xmm0
    movupd [rsp+48], xmm7
    movupd xmm7, [rip+K_t4]
    cmplepd xmm7, xmm0
    movupd [rsp+64], xmm7
    // Zaehler xmm4 und Nenner xmm5 von r (id -1: a / 1)
    movapd xmm4, xmm0
    movupd xmm5, [rip+K_one]
    movupd xmm6, [rsp+16]
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_two]
    mulpd xmm1, xmm7
    movupd xmm7, [rip+K_one]
    subpd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm4
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm4, xmm1
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_two]
    addpd xmm7, xmm1
    movapd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm5
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm5, xmm1
    movupd xmm6, [rsp+32]
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_one]
    subpd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm4
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm4, xmm1
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_one]
    addpd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm5
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm5, xmm1
    movupd xmm6, [rsp+48]
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_onehalf]
    subpd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm4
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm4, xmm1
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_onehalf]
    mulpd xmm1, xmm7
    movupd xmm7, [rip+K_one]
    addpd xmm7, xmm1
    movapd xmm1, xmm7
    movapd xmm3, xmm6
    andnpd xmm3, xmm5
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm5, xmm1
    movupd xmm6, [rsp+64]
    movupd xmm1, [rip+K_m1]
    movapd xmm3, xmm6
    andnpd xmm3, xmm4
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm4, xmm1
    movapd xmm1, xmm0
    movapd xmm3, xmm6
    andnpd xmm3, xmm5
    andpd xmm1, xmm6
    orpd xmm1, xmm3
    movapd xmm5, xmm1
    movapd xmm0, xmm4
    divpd xmm0, xmm5
    movupd [rsp+80], xmm0
    // Polynom wie lmAtan: z = r*r, w = z*z; s1 (z), s2 (w)
    movapd xmm1, xmm0
    mulpd xmm1, xmm0
    movapd xmm2, xmm1
    mulpd xmm2, xmm1
    movupd xmm3, [rip+K_s1_0]
    mulpd xmm3, xmm2
    movupd xmm7, [rip+K_s1_1]
    addpd xmm3, xmm7
    mulpd xmm3, xmm2
    movupd xmm7, [rip+K_s1_2]
    addpd xmm3, xmm7
    mulpd xmm3, xmm2
    movupd xmm7, [rip+K_s1_3]
    addpd xmm3, xmm7
    mulpd xmm3, xmm2
    movupd xmm7, [rip+K_s1_4]
    addpd xmm3, xmm7
    mulpd xmm3, xmm2
    movupd xmm7, [rip+K_s1_5]
    addpd xmm3, xmm7
    mulpd xmm3, xmm1
    movupd xmm4, [rip+K_s2_0]
    mulpd xmm4, xmm2
    movupd xmm7, [rip+K_s2_1]
    addpd xmm4, xmm7
    mulpd xmm4, xmm2
    movupd xmm7, [rip+K_s2_2]
    addpd xmm4, xmm7
    mulpd xmm4, xmm2
    movupd xmm7, [rip+K_s2_3]
    addpd xmm4, xmm7
    mulpd xmm4, xmm2
    movupd xmm7, [rip+K_s2_4]
    addpd xmm4, xmm7
    mulpd xmm4, xmm2
    addpd xmm3, xmm4
    movupd xmm0, [rsp+80]
    mulpd xmm3, xmm0
    movapd xmm5, xmm0
    subpd xmm5, xmm3
    // id >= 0: q = hi - ((p - lo) - r); hi, lo je Lane nach Maske
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movupd xmm6, [rsp+16]
    movupd xmm4, [rip+K_hi0]
    movapd xmm7, xmm6
    andnpd xmm7, xmm1
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm1, xmm4
    movupd xmm4, [rip+K_lo0]
    movapd xmm7, xmm6
    andnpd xmm7, xmm2
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm2, xmm4
    movupd xmm6, [rsp+32]
    movupd xmm4, [rip+K_hi1]
    movapd xmm7, xmm6
    andnpd xmm7, xmm1
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm1, xmm4
    movupd xmm4, [rip+K_lo1]
    movapd xmm7, xmm6
    andnpd xmm7, xmm2
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm2, xmm4
    movupd xmm6, [rsp+48]
    movupd xmm4, [rip+K_hi2]
    movapd xmm7, xmm6
    andnpd xmm7, xmm1
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm1, xmm4
    movupd xmm4, [rip+K_lo2]
    movapd xmm7, xmm6
    andnpd xmm7, xmm2
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm2, xmm4
    movupd xmm6, [rsp+64]
    movupd xmm4, [rip+K_hi3]
    movapd xmm7, xmm6
    andnpd xmm7, xmm1
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm1, xmm4
    movupd xmm4, [rip+K_lo3]
    movapd xmm7, xmm6
    andnpd xmm7, xmm2
    andpd xmm4, xmm6
    orpd xmm4, xmm7
    movapd xmm2, xmm4
    movapd xmm4, xmm3
    subpd xmm4, xmm2
    subpd xmm4, xmm0
    subpd xmm1, xmm4
    movupd xmm6, [rsp+16]
    movapd xmm7, xmm6
    andnpd xmm7, xmm5
    andpd xmm1, xmm6
    orpd xmm1, xmm7
    movapd xmm5, xmm1
    // Quadrant: x < 0 -> pi - t; y < 0 -> mal -1 (_umk)
    movupd xmm1, [rsi+rax*8]
    xorpd xmm2, xmm2
    cmpltpd xmm1, xmm2
    movupd xmm4, [rip+K_pi]
    subpd xmm4, xmm5
    movapd xmm7, xmm1
    andnpd xmm7, xmm5
    andpd xmm4, xmm1
    orpd xmm4, xmm7
    movapd xmm5, xmm4
    movupd xmm1, [rdi+rax*8]
    movupd xmm7, [rip+K_sign]
    andpd xmm1, xmm7
    xorpd xmm5, xmm1
    movupd [rdx+rax*8], xmm5
    add rax, 2
    jmp L_top
L_done:
    add rsp, 128
    jmp L_end
K_abs: .quad 0x7fffffffffffffff, 0x7fffffffffffffff
K_inf: .quad 0x7ff0000000000000, 0x7ff0000000000000
K_lim66: .quad 0x4410000000000000, 0x4410000000000000
K_t1: .quad 0x3fdc000000000000, 0x3fdc000000000000
K_t2: .quad 0x3fe6000000000000, 0x3fe6000000000000
K_t3: .quad 0x3ff3000000000000, 0x3ff3000000000000
K_t4: .quad 0x4003800000000000, 0x4003800000000000
K_one: .quad 0x3ff0000000000000, 0x3ff0000000000000
K_two: .quad 0x4000000000000000, 0x4000000000000000
K_onehalf: .quad 0x3ff8000000000000, 0x3ff8000000000000
K_m1: .quad 0xbff0000000000000, 0xbff0000000000000
K_s1_0: .quad 0x3f90ad3ae322da11, 0x3f90ad3ae322da11
K_s1_1: .quad 0x3fa97b4b24760deb, 0x3fa97b4b24760deb
K_s1_2: .quad 0x3fb10d66a0d03d51, 0x3fb10d66a0d03d51
K_s1_3: .quad 0x3fb745cdc54c206e, 0x3fb745cdc54c206e
K_s1_4: .quad 0x3fc24924920083ff, 0x3fc24924920083ff
K_s1_5: .quad 0x3fd555555555550d, 0x3fd555555555550d
K_s2_0: .quad 0xbfa2b4442c6a6c2f, 0xbfa2b4442c6a6c2f
K_s2_1: .quad 0xbfadde2d52defd9a, 0xbfadde2d52defd9a
K_s2_2: .quad 0xbfb3b0f2af749a6d, 0xbfb3b0f2af749a6d
K_s2_3: .quad 0xbfbc71c6fe231671, 0xbfbc71c6fe231671
K_s2_4: .quad 0xbfc999999998ebc4, 0xbfc999999998ebc4
K_hi0: .quad 0x3fddac670561bb4f, 0x3fddac670561bb4f
K_lo0: .quad 0x3c7a2b7f222f65e2, 0x3c7a2b7f222f65e2
K_hi1: .quad 0x3fe921fb54442d18, 0x3fe921fb54442d18
K_lo1: .quad 0x3c81a62633145c07, 0x3c81a62633145c07
K_hi2: .quad 0x3fef730bd281f69b, 0x3fef730bd281f69b
K_lo2: .quad 0x3c7007887af0cbbd, 0x3c7007887af0cbbd
K_hi3: .quad 0x3ff921fb54442d18, 0x3ff921fb54442d18
K_lo3: .quad 0x3c91a62633145c07, 0x3c91a62633145c07
K_pi: .quad 0x400921fb54442d18, 0x400921fb54442d18
K_sign: .quad 0x8000000000000000, 0x8000000000000000
L_end:
