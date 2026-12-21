// #2901 Stufe 3: gepackter Schnellweg fuer log (2 Bahnen, SSE2) fuer std/vlibm.lyx.
// Dieselbe Rechnung wie lmLog in std/libm.lyx -- gleiche Reihenfolge, kein FMA, die
// beiden muessen bitgleich bleiben (tests/vlibm_2901_test.sh). Frexp/Ldexp werden fuer
// NORMALE positive x ueber die Bits gerechnet (exakt, wie lmFrexpExp/lmLdexp dort);
// alles andere (NaN, <= 0, Inf, subnormal) haelt vor dem Paar an.
// ABI: rdi = ein, rsi = aus, rdx = n; rax = Zahl der gerechneten Elemente (gerade).
// Nur rax, r8, xmm0..xmm7. Kein ret: der Block laeuft ins Ende.
// Nach jeder Aenderung: bash tools/gen_vlibm_kern.sh
.intel_syntax noprefix
    xor eax, eax
L_top:
    lea r8, [rax+2]
    cmp r8, rdx
    jg L_done
    movupd xmm0, [rdi+rax*8]
    movupd xmm6, [rip+K_minnorm]
    cmplepd xmm6, xmm0
    movapd xmm2, xmm0
    movupd xmm5, [rip+K_inf]
    cmpltpd xmm2, xmm5
    andpd xmm6, xmm2
    movmskpd r8d, xmm6
    cmp r8d, 3
    jne L_done
    movapd xmm1, xmm0
    psrlq xmm1, 52
    pshufd xmm1, xmm1, 8
    cvtdq2pd xmm1, xmm1
    movupd xmm7, [rip+K_k1022]
    subpd xmm1, xmm7
    movupd xmm7, [rip+K_mant]
    andpd xmm0, xmm7
    movupd xmm7, [rip+K_half]
    orpd xmm0, xmm7
    movapd xmm2, xmm0
    movupd xmm7, [rip+K_sqrt2h]
    cmpltpd xmm2, xmm7
    movapd xmm3, xmm0
    andpd xmm3, xmm2
    addpd xmm0, xmm3
    movupd xmm7, [rip+K_one]
    andpd xmm2, xmm7
    subpd xmm1, xmm2
    subpd xmm0, xmm7
    movapd xmm2, xmm0
    movupd xmm3, [rip+K_two]
    addpd xmm3, xmm0
    divpd xmm2, xmm3
    movapd xmm3, xmm2
    mulpd xmm3, xmm2
    movapd xmm4, xmm3
    mulpd xmm4, xmm3
    movupd xmm5, [rip+K_Lg6]
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_Lg4]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_Lg2]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movupd xmm6, [rip+K_Lg7]
    mulpd xmm6, xmm4
    movupd xmm7, [rip+K_Lg5]
    addpd xmm6, xmm7
    mulpd xmm6, xmm4
    movupd xmm7, [rip+K_Lg3]
    addpd xmm6, xmm7
    mulpd xmm6, xmm4
    movupd xmm7, [rip+K_Lg1]
    addpd xmm6, xmm7
    mulpd xmm6, xmm3
    addpd xmm5, xmm6
    movapd xmm6, xmm0
    movupd xmm7, [rip+K_half]
    mulpd xmm6, xmm7
    mulpd xmm6, xmm0
    addpd xmm5, xmm6
    mulpd xmm5, xmm2
    movapd xmm7, xmm1
    movupd xmm3, [rip+K_ln2lo]
    mulpd xmm7, xmm3
    addpd xmm5, xmm7
    subpd xmm6, xmm5
    subpd xmm6, xmm0
    movupd xmm3, [rip+K_ln2hi]
    mulpd xmm1, xmm3
    subpd xmm1, xmm6
    movupd [rsi+rax*8], xmm1
    add rax, 2
    jmp L_top
L_done:
    jmp L_end
K_minnorm: .quad 0x0010000000000000, 0x0010000000000000
K_inf: .quad 0x7ff0000000000000, 0x7ff0000000000000
K_mant: .quad 0x000fffffffffffff, 0x000fffffffffffff
K_sqrt2h: .quad 0x3fe6a09e667f3bcd, 0x3fe6a09e667f3bcd
K_ln2hi: .quad 0x3fe62e42fee00000, 0x3fe62e42fee00000
K_ln2lo: .quad 0x3dea39ef35793c76, 0x3dea39ef35793c76
K_Lg1: .quad 0x3fe5555555555593, 0x3fe5555555555593
K_Lg2: .quad 0x3fd999999997fa04, 0x3fd999999997fa04
K_Lg3: .quad 0x3fd2492494229359, 0x3fd2492494229359
K_Lg4: .quad 0x3fcc71c51d8e78af, 0x3fcc71c51d8e78af
K_Lg5: .quad 0x3fc7466496cb03de, 0x3fc7466496cb03de
K_Lg6: .quad 0x3fc39a09d078c69f, 0x3fc39a09d078c69f
K_Lg7: .quad 0x3fc2f112df3e5244, 0x3fc2f112df3e5244
K_half: .quad 0x3fe0000000000000, 0x3fe0000000000000
K_one: .quad 0x3ff0000000000000, 0x3ff0000000000000
K_two: .quad 0x4000000000000000, 0x4000000000000000
K_k1022: .quad 0x408ff00000000000, 0x408ff00000000000
L_end:
