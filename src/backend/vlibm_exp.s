// #2901: gepackte (2 Bahnen, SSE2) Schnellwege der Blockfunktionen in std/vlibm.lyx.
// Dieselbe Rechnung wie lmSin/lmCos/lmExp in std/libm.lyx -- gleiche Reihenfolge,
// kein FMA, die beiden muessen bitgleich bleiben (tests/vlibm_2901_test.sh).
// ABI: rdi = ein, rsi = aus, rdx = n, ecx = op (trig: 0 sin, 1 cos);
// rax = Zahl der gerechneten Elemente (gerade; haelt vor dem ersten Paar mit
// einem Sonderfall). Nur rax, r8, xmm0..xmm7. Kein ret: der Block laeuft ins Ende.
// Nach jeder Aenderung: bash tools/gen_vlibm_kern.sh
.intel_syntax noprefix
    xor eax, eax
L_top:
    lea r8, [rax+2]
    cmp r8, rdx
    jg L_done
    movupd xmm0, [rdi+rax*8]
    movapd xmm2, xmm0
    movupd xmm7, [rip+K_abs]
    andpd xmm2, xmm7
    movupd xmm6, [rip+K_tiny_exp]
    cmplepd xmm6, xmm2
    movupd xmm5, [rip+K_lim]
    cmplepd xmm2, xmm5
    andpd xmm6, xmm2
    movmskpd r8d, xmm6
    cmp r8d, 3
    jne L_done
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
    movupd [rsi+rax*8], xmm5
    add rax, 2
    jmp L_top
L_done:
    jmp L_end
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
L_end:
