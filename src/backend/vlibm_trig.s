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
    movupd xmm6, [rip+K_tiny_trig]
    cmplepd xmm6, xmm2
    movupd xmm5, [rip+K_big]
    cmpltpd xmm2, xmm5
    andpd xmm6, xmm2
    movmskpd r8d, xmm6
    cmp r8d, 3
    jne L_done
    movapd xmm1, xmm0
    movupd xmm7, [rip+K_two_over_pi]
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
    movupd xmm7, [rip+K_p1]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_p2]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_p3]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_p4]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_p5]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm2, xmm1
    movupd xmm7, [rip+K_p6]
    mulpd xmm2, xmm7
    subpd xmm0, xmm2
    movapd xmm1, xmm0
    mulpd xmm1, xmm0
    movupd xmm4, [rip+K_S6]
    mulpd xmm4, xmm1
    movupd xmm7, [rip+K_S5]
    addpd xmm4, xmm7
    mulpd xmm4, xmm1
    movupd xmm7, [rip+K_S4]
    addpd xmm4, xmm7
    mulpd xmm4, xmm1
    movupd xmm7, [rip+K_S3]
    addpd xmm4, xmm7
    mulpd xmm4, xmm1
    movupd xmm7, [rip+K_S2]
    addpd xmm4, xmm7
    mulpd xmm4, xmm1
    movupd xmm7, [rip+K_S1]
    addpd xmm4, xmm7
    movapd xmm2, xmm0
    mulpd xmm2, xmm1
    mulpd xmm2, xmm4
    movapd xmm4, xmm0
    addpd xmm4, xmm2
    movupd xmm5, [rip+K_C6]
    mulpd xmm5, xmm1
    movupd xmm7, [rip+K_C5]
    addpd xmm5, xmm7
    mulpd xmm5, xmm1
    movupd xmm7, [rip+K_C4]
    addpd xmm5, xmm7
    mulpd xmm5, xmm1
    movupd xmm7, [rip+K_C3]
    addpd xmm5, xmm7
    mulpd xmm5, xmm1
    movupd xmm7, [rip+K_C2]
    addpd xmm5, xmm7
    mulpd xmm5, xmm1
    movupd xmm7, [rip+K_C1]
    addpd xmm5, xmm7
    mulpd xmm5, xmm1
    movapd xmm2, xmm0
    movupd xmm7, [rip+K_abs]
    andpd xmm2, xmm7
    movupd xmm6, [rip+K_c78]
    cmpltpd xmm6, xmm2
    movapd xmm7, xmm2
    movupd xmm0, [rip+K_q25]
    mulpd xmm7, xmm0
    andpd xmm7, xmm6
    movupd xmm0, [rip+K_c28]
    andnpd xmm6, xmm0
    orpd xmm7, xmm6
    movupd xmm0, [rip+K_c3]
    cmpltpd xmm2, xmm0
    andnpd xmm2, xmm7
    movapd xmm6, xmm1
    movupd xmm7, [rip+K_half]
    mulpd xmm6, xmm7
    subpd xmm6, xmm2
    mulpd xmm1, xmm5
    subpd xmm6, xmm1
    movupd xmm5, [rip+K_one]
    subpd xmm5, xmm2
    subpd xmm5, xmm6
    movd xmm2, ecx
    pshufd xmm2, xmm2, 0
    paddd xmm3, xmm2
    pshufd xmm3, xmm3, 0x50
    movdqa xmm2, xmm3
    pslld xmm2, 31
    psrad xmm2, 31
    andpd xmm5, xmm2
    andnpd xmm2, xmm4
    orpd xmm2, xmm5
    pslld xmm3, 30
    psrad xmm3, 31
    xorpd xmm4, xmm4
    subpd xmm4, xmm2
    andpd xmm4, xmm3
    andnpd xmm3, xmm2
    orpd xmm3, xmm4
    movupd [rsi+rax*8], xmm3
    add rax, 2
    jmp L_top
L_done:
    jmp L_end
K_abs: .quad 0x7fffffffffffffff, 0x7fffffffffffffff
K_tiny_trig: .quad 0x20ca2fe76a3f9475, 0x20ca2fe76a3f9475
K_big: .quad 0x4160000000000000, 0x4160000000000000
K_two_over_pi: .quad 0x3fe45f306dc9c883, 0x3fe45f306dc9c883
K_sign: .quad 0x8000000000000000, 0x8000000000000000
K_half: .quad 0x3fe0000000000000, 0x3fe0000000000000
K_p1: .quad 0x3ff921fb00000000, 0x3ff921fb00000000
K_p2: .quad 0x3e95110b00000000, 0x3e95110b00000000
K_p3: .quad 0x3d31846a00000000, 0x3d31846a00000000
K_p4: .quad 0xbbdd9ccf00000000, 0xbbdd9ccf00000000
K_p5: .quad 0x3a71701c00000000, 0x3a71701c00000000
K_p6: .quad 0xb91f197700000000, 0xb91f197700000000
K_S6: .quad 0x3de5d93a5acfd57c, 0x3de5d93a5acfd57c
K_S5: .quad 0xbe5ae5e68a2b9ceb, 0xbe5ae5e68a2b9ceb
K_S4: .quad 0x3ec71de357b1fe7d, 0x3ec71de357b1fe7d
K_S3: .quad 0xbf2a01a019c161d5, 0xbf2a01a019c161d5
K_S2: .quad 0x3f8111111110f8a6, 0x3f8111111110f8a6
K_S1: .quad 0xbfc5555555555549, 0xbfc5555555555549
K_C6: .quad 0xbda8fae9be8838d4, 0xbda8fae9be8838d4
K_C5: .quad 0x3e21ee9ebdb4b1c4, 0x3e21ee9ebdb4b1c4
K_C4: .quad 0xbe927e4f809c52ad, 0xbe927e4f809c52ad
K_C3: .quad 0x3efa01a019cb1590, 0x3efa01a019cb1590
K_C2: .quad 0xbf56c16c16c15177, 0xbf56c16c16c15177
K_C1: .quad 0x3fa555555555554c, 0x3fa555555555554c
K_c78: .quad 0x3fe9000000000000, 0x3fe9000000000000
K_q25: .quad 0x3fd0000000000000, 0x3fd0000000000000
K_c28: .quad 0x3fd2000000000000, 0x3fd2000000000000
K_c3: .quad 0x3fd3333333333333, 0x3fd3333333333333
K_one: .quad 0x3ff0000000000000, 0x3ff0000000000000
L_end:
