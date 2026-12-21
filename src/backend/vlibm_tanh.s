// #2901 Stufe 3: gepackter Schnellweg fuer tanh (2 Bahnen, SSE2) fuer std/vlibm.lyx.
// Dieselbe Rechnung wie MxTanh in std/mathx.lyx (mit MxExpm1 dort, das exp und log
// aus std/libm.lyx ruft): t = 2|x|, u = exp(t) (Rumpf wie vlibm_exp.s), log(u) (Rumpf
// wie vlibm_log.s), e = t > 1 ? u - 1 : (u - 1) * (t / log u), r = e / (e + 2), Vorzeichen
// von x. Gleiche Reihenfolge, kein FMA, die drei muessen bitgleich bleiben
// (tests/vlibm_2901_test.sh). Gerechnet wird nur fuer 1e-8 <= |x| <= 20; alles andere
// (NaN, Inf, kleiner, 0, groesser) haelt vor dem Paar an und rechnet die skalare Fassung.
// ABI: rdi = ein, rsi = aus, rdx = n; rax = Zahl der gerechneten Elemente (gerade).
// Nur rax, r8, xmm0..xmm7 und 32 Byte Stapel (u wird dort gehalten). Kein ret.
// Nach jeder Aenderung: bash tools/gen_vlibm_kern.sh
.intel_syntax noprefix
    sub rsp, 32
    xor eax, eax
L_top:
    lea r8, [rax+2]
    cmp r8, rdx
    jg L_done
    movupd xmm0, [rdi+rax*8]
    movapd xmm2, xmm0
    movupd xmm7, [rip+K_abs]
    andpd xmm2, xmm7
    movupd xmm6, [rip+K_tlo]
    cmplepd xmm6, xmm2
    movupd xmm5, [rip+K_thi]
    movapd xmm3, xmm2
    cmplepd xmm3, xmm5
    andpd xmm6, xmm3
    movmskpd r8d, xmm6
    cmp r8d, 3
    jne L_done
    movapd xmm0, xmm2
    addpd xmm0, xmm0
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_invln2]
    mulpd xmm1, xmm7
    movapd xmm2, xmm1
    xorpd xmm3, xmm3
    cmpltpd xmm2, xmm3
    movupd xmm7, [rip+K_sign]
    andpd xmm2, xmm7
    movupd xmm7, [rip+K_half]
    xorpd xmm2, xmm7
    addpd xmm1, xmm2
    cvttpd2dq xmm3, xmm1
    cvtdq2pd xmm1, xmm3
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_ln2hi]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movupd xmm7, [rip+K_ln2lo]
    mulpd xmm1, xmm7
    movapd xmm2, xmm0
    subpd xmm2, xmm1
    movapd xmm4, xmm2
    mulpd xmm4, xmm2
    movupd xmm5, [rip+K_P5]
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_P4]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_P3]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_P2]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movupd xmm7, [rip+K_P1]
    addpd xmm5, xmm7
    mulpd xmm5, xmm4
    movapd xmm6, xmm2
    subpd xmm6, xmm5
    mulpd xmm2, xmm6
    movupd xmm7, [rip+K_two]
    subpd xmm7, xmm6
    divpd xmm2, xmm7
    subpd xmm1, xmm2
    subpd xmm1, xmm0
    movupd xmm5, [rip+K_one]
    subpd xmm5, xmm1
    movupd xmm7, [rip+K_i1023]
    paddd xmm3, xmm7
    xorpd xmm4, xmm4
    punpckldq xmm3, xmm4
    psllq xmm3, 52
    mulpd xmm5, xmm3
    movupd [rsp], xmm5
    movapd xmm0, xmm5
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
    movupd xmm0, [rdi+rax*8]
    movupd xmm7, [rip+K_abs]
    andpd xmm0, xmm7
    addpd xmm0, xmm0
    movapd xmm2, xmm0
    divpd xmm2, xmm1
    movupd xmm3, [rsp]
    movupd xmm7, [rip+K_one]
    subpd xmm3, xmm7
    mulpd xmm2, xmm3
    cmpltpd xmm7, xmm0
    andpd xmm3, xmm7
    andnpd xmm7, xmm2
    orpd xmm3, xmm7
    movapd xmm4, xmm3
    movupd xmm7, [rip+K_two]
    addpd xmm4, xmm7
    divpd xmm3, xmm4
    movupd xmm0, [rdi+rax*8]
    movupd xmm7, [rip+K_sign]
    andpd xmm0, xmm7
    orpd xmm3, xmm0
    movupd [rsi+rax*8], xmm3
    add rax, 2
    jmp L_top
L_done:
    add rsp, 32
    jmp L_end
K_tlo: .quad 0x3e45798ee2308c3a, 0x3e45798ee2308c3a
K_thi: .quad 0x4034000000000000, 0x4034000000000000
K_abs: .quad 0x7fffffffffffffff, 0x7fffffffffffffff
K_tiny_exp: .quad 0x3cb0000000000000, 0x3cb0000000000000
K_lim: .quad 0x4086200000000000, 0x4086200000000000
K_invln2: .quad 0x3ff71547652b82fe, 0x3ff71547652b82fe
K_sign: .quad 0x8000000000000000, 0x8000000000000000
K_half: .quad 0x3fe0000000000000, 0x3fe0000000000000
K_ln2hi: .quad 0x3fe62e42fee00000, 0x3fe62e42fee00000
K_ln2lo: .quad 0x3dea39ef35793c76, 0x3dea39ef35793c76
K_P5: .quad 0x3e66376972bea4d0, 0x3e66376972bea4d0
K_P4: .quad 0xbebbbd41c5d26bf1, 0xbebbbd41c5d26bf1
K_P3: .quad 0x3f11566aaf25de2c, 0x3f11566aaf25de2c
K_P2: .quad 0xbf66c16c16bebd93, 0xbf66c16c16bebd93
K_P1: .quad 0x3fc555555555553e, 0x3fc555555555553e
K_two: .quad 0x4000000000000000, 0x4000000000000000
K_one: .quad 0x3ff0000000000000, 0x3ff0000000000000
K_i1023: .quad 0x3ff000003ff, 0x3ff000003ff
K_inf: .quad 0x7ff0000000000000, 0x7ff0000000000000
K_mant: .quad 0x000fffffffffffff, 0x000fffffffffffff
K_sqrt2h: .quad 0x3fe6a09e667f3bcd, 0x3fe6a09e667f3bcd
K_Lg1: .quad 0x3fe5555555555593, 0x3fe5555555555593
K_Lg2: .quad 0x3fd999999997fa04, 0x3fd999999997fa04
K_Lg3: .quad 0x3fd2492494229359, 0x3fd2492494229359
K_Lg4: .quad 0x3fcc71c51d8e78af, 0x3fcc71c51d8e78af
K_Lg5: .quad 0x3fc7466496cb03de, 0x3fc7466496cb03de
K_Lg6: .quad 0x3fc39a09d078c69f, 0x3fc39a09d078c69f
K_Lg7: .quad 0x3fc2f112df3e5244, 0x3fc2f112df3e5244
K_k1022: .quad 0x408ff00000000000, 0x408ff00000000000
L_end:
