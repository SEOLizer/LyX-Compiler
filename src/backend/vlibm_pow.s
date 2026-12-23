// #2901 Stufe 3: gepackter Schnellweg fuer pow (2 Bahnen, SSE2) fuer std/vlibm.lyx.
// ERZEUGT aus der Rechenfolge von _powPositiv in std/libm.lyx (gleiche Reihenfolge, kein FMA,
// die beiden muessen bitgleich bleiben, tests/vlibm_2901_stufe3_test.sh): frexp ueber die Bits
// (wie vlibm_log.s), log x als hi + lo (atanh-Reihe, _prodFehler nach Dekker/Veltkamp),
// ph = y*hi', pl = y*lo' + Fehler, exp(ph) wie vlibm_exp.s, Ergebnis t + t*pl.
// Der Hauptweg rechnet, wenn BEIDE Lanes erfuellen: x normal, > 0, x != 1, |y| <= 1e9,
// NICHT (y ganzzahlig und (|y| <= 64 oder x == 2)), 2^-52 <= |y log x| <= 708.4. Sind BEIDE y ganzzahlig
// in [-64, 64] (x > 0 normal), rechnet L_int wie _powExakt (#3866). Alles andere (NaN, Inf,
// 0, negatives x, Subnormale, Ueber-/Unterlauf, gemischte Paare, ungenaue Ganzzahlpotenz)
// haelt vor dem Paar an; dieses Paar rechnet lmPow.
// ABI (vier Argumente): rdi = x-Feld, rsi = y-Feld, rdx = aus, rcx = n;
// rax = Zahl der gerechneten Elemente (gerade). Nur rax, r8, xmm0..xmm7 und 528 Byte Stapel
// (Zwischenwerte; alle Zugriffe unausgerichtet). Kein ret. Nach jeder Aenderung: bash tools/gen_vlibm_kern.sh
.intel_syntax noprefix
    sub rsp, 528
    xor eax, eax
L_top:
    lea r8, [rax+2]
    cmp r8, rcx
    jg L_done
    // Pruefung je Lane: x normal und > 0, x != 1; |y| <= 1e9; NICHT (y ganzzahlig und (|y| <= 64 oder x == 2))
    // (die ganzzahligen Potenzen rechnet lmPow ueber _powExakt/lmLdexp -- hier L_int bzw. skalar)
    movupd xmm0, [rdi+rax*8]
    movupd xmm1, [rsi+rax*8]
    movupd [rsp+0], xmm1
    movupd xmm2, [rip+K_minnorm]
    cmplepd xmm2, xmm0
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_inf]
    cmpltpd xmm3, xmm7
    andpd xmm2, xmm3
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_one]
    cmpneqpd xmm3, xmm7
    andpd xmm2, xmm3
    movapd xmm4, xmm1
    movupd xmm7, [rip+K_abs]
    andpd xmm4, xmm7
    movapd xmm3, xmm4
    movupd xmm7, [rip+K_y1e9]
    cmplepd xmm3, xmm7
    andpd xmm2, xmm3
    cvttpd2dq xmm5, xmm1
    cvtdq2pd xmm5, xmm5
    cmpeqpd xmm5, xmm1
    movupd xmm6, [rip+K_y64]
    cmplepd xmm4, xmm6
    // x == 2 mit ganzzahligem y: lmPow rechnet exakt ueber lmLdexp, nicht ueber exp/log
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_two]
    cmpeqpd xmm3, xmm7
    orpd xmm4, xmm3
    andpd xmm5, xmm4
    andnpd xmm5, xmm2
    movmskpd r8d, xmm5
    cmp r8d, 3
    jne L_int
    // frexp ueber die Bits wie vlibm_log.s: xmm0 = f in [sqrt(2)/2, sqrt(2)), xmm1 = k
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
    movupd [rsp+16], xmm0
    movupd [rsp+32], xmm1
    // _powPositiv: log f = 2 atanh(s), s = (f-1)/(f+1) als s + sl
    movupd xmm0, [rsp+16]
    movupd xmm1, [rip+K_one]
    subpd xmm0, xmm1
    movupd [rsp+48], xmm0
    movupd xmm0, [rsp+16]
    movupd xmm1, [rip+K_one]
    addpd xmm0, xmm1
    movupd [rsp+64], xmm0
    movupd xmm0, [rsp+64]
    movupd xmm1, [rip+K_one]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+16]
    movupd xmm1, [rsp+80]
    subpd xmm0, xmm1
    movupd [rsp+96], xmm0
    movupd xmm0, [rsp+48]
    movupd xmm1, [rsp+64]
    divpd xmm0, xmm1
    movupd [rsp+112], xmm0
    movupd xmm0, [rsp+112]
    movupd xmm1, [rsp+64]
    mulpd xmm0, xmm1
    movupd [rsp+128], xmm0
    movupd xmm0, [rip+K_split]
    movupd xmm1, [rsp+112]
    mulpd xmm0, xmm1
    movupd [rsp+144], xmm0
    movupd xmm0, [rsp+144]
    movupd xmm1, [rsp+112]
    subpd xmm0, xmm1
    movupd [rsp+160], xmm0
    movupd xmm0, [rsp+144]
    movupd xmm1, [rsp+160]
    subpd xmm0, xmm1
    movupd [rsp+176], xmm0
    movupd xmm0, [rsp+112]
    movupd xmm1, [rsp+176]
    subpd xmm0, xmm1
    movupd [rsp+192], xmm0
    movupd xmm0, [rip+K_split]
    movupd xmm1, [rsp+64]
    mulpd xmm0, xmm1
    movupd [rsp+208], xmm0
    movupd xmm0, [rsp+208]
    movupd xmm1, [rsp+64]
    subpd xmm0, xmm1
    movupd [rsp+160], xmm0
    movupd xmm0, [rsp+208]
    movupd xmm1, [rsp+160]
    subpd xmm0, xmm1
    movupd [rsp+224], xmm0
    movupd xmm0, [rsp+64]
    movupd xmm1, [rsp+224]
    subpd xmm0, xmm1
    movupd [rsp+240], xmm0
    movupd xmm0, [rsp+176]
    movupd xmm1, [rsp+224]
    mulpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+128]
    subpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+176]
    movupd xmm1, [rsp+240]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+192]
    movupd xmm1, [rsp+224]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+192]
    movupd xmm1, [rsp+240]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+288], xmm0
    movupd xmm0, [rsp+48]
    movupd xmm1, [rsp+128]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+288]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+112]
    movupd xmm1, [rsp+96]
    mulpd xmm0, xmm1
    movupd [rsp+304], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+304]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+64]
    divpd xmm0, xmm1
    movupd [rsp+320], xmm0
    movupd xmm0, [rsp+112]
    movupd xmm1, [rsp+112]
    mulpd xmm0, xmm1
    movupd [rsp+336], xmm0
    movupd xmm0, [rip+K_r23]
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r21]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r19]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r17]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r15]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r13]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r11]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r9]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r7]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r5]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rsp+336]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rip+K_r3]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+352], xmm0
    movupd xmm0, [rip+K_two]
    movupd xmm1, [rsp+112]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+336]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+352]
    mulpd xmm0, xmm1
    movupd [rsp+368], xmm0
    movupd xmm0, [rsp+32]
    movupd xmm1, [rip+K_ln2hi]
    mulpd xmm0, xmm1
    movupd [rsp+384], xmm0
    movupd xmm0, [rip+K_two]
    movupd xmm1, [rsp+112]
    mulpd xmm0, xmm1
    movupd [rsp+400], xmm0
    movupd xmm0, [rsp+384]
    movupd xmm1, [rsp+400]
    addpd xmm0, xmm1
    movupd [rsp+416], xmm0
    movupd xmm0, [rsp+416]
    movupd xmm1, [rsp+384]
    subpd xmm0, xmm1
    movupd [rsp+432], xmm0
    movupd xmm0, [rsp+416]
    movupd xmm1, [rsp+432]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+384]
    movupd xmm1, [rsp+80]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+400]
    movupd xmm1, [rsp+432]
    subpd xmm0, xmm1
    movupd [rsp+304], xmm0
    movupd xmm0, [rsp+80]
    movupd xmm1, [rsp+304]
    addpd xmm0, xmm1
    movupd [rsp+448], xmm0
    movupd xmm0, [rsp+32]
    movupd xmm1, [rip+K_ln2lo]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+448]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+448], xmm0
    movupd xmm0, [rip+K_two]
    movupd xmm1, [rsp+320]
    mulpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+448]
    movupd xmm1, [rsp+80]
    addpd xmm0, xmm1
    movupd [rsp+448], xmm0
    movupd xmm0, [rsp+448]
    movupd xmm1, [rsp+368]
    addpd xmm0, xmm1
    movupd [rsp+448], xmm0
    movupd xmm0, [rsp+416]
    movupd xmm1, [rsp+448]
    addpd xmm0, xmm1
    movupd [rsp+464], xmm0
    movupd xmm0, [rsp+464]
    movupd xmm1, [rsp+416]
    subpd xmm0, xmm1
    movupd [rsp+80], xmm0
    movupd xmm0, [rsp+448]
    movupd xmm1, [rsp+80]
    subpd xmm0, xmm1
    movupd [rsp+448], xmm0
    movupd xmm0, [rsp+0]
    movupd xmm1, [rsp+464]
    mulpd xmm0, xmm1
    movupd [rsp+480], xmm0
    movupd xmm0, [rsp+0]
    movupd xmm1, [rsp+448]
    mulpd xmm0, xmm1
    movupd [rsp+496], xmm0
    movupd xmm0, [rip+K_split]
    movupd xmm1, [rsp+0]
    mulpd xmm0, xmm1
    movupd [rsp+144], xmm0
    movupd xmm0, [rsp+144]
    movupd xmm1, [rsp+0]
    subpd xmm0, xmm1
    movupd [rsp+160], xmm0
    movupd xmm0, [rsp+144]
    movupd xmm1, [rsp+160]
    subpd xmm0, xmm1
    movupd [rsp+176], xmm0
    movupd xmm0, [rsp+0]
    movupd xmm1, [rsp+176]
    subpd xmm0, xmm1
    movupd [rsp+192], xmm0
    movupd xmm0, [rip+K_split]
    movupd xmm1, [rsp+464]
    mulpd xmm0, xmm1
    movupd [rsp+208], xmm0
    movupd xmm0, [rsp+208]
    movupd xmm1, [rsp+464]
    subpd xmm0, xmm1
    movupd [rsp+160], xmm0
    movupd xmm0, [rsp+208]
    movupd xmm1, [rsp+160]
    subpd xmm0, xmm1
    movupd [rsp+224], xmm0
    movupd xmm0, [rsp+464]
    movupd xmm1, [rsp+224]
    subpd xmm0, xmm1
    movupd [rsp+240], xmm0
    movupd xmm0, [rsp+176]
    movupd xmm1, [rsp+224]
    mulpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+480]
    subpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+176]
    movupd xmm1, [rsp+240]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+192]
    movupd xmm1, [rsp+224]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+256], xmm0
    movupd xmm0, [rsp+192]
    movupd xmm1, [rsp+240]
    mulpd xmm0, xmm1
    movupd [rsp+272], xmm0
    movupd xmm0, [rsp+256]
    movupd xmm1, [rsp+272]
    addpd xmm0, xmm1
    movupd [rsp+512], xmm0
    movupd xmm0, [rsp+496]
    movupd xmm1, [rsp+512]
    addpd xmm0, xmm1
    movupd [rsp+496], xmm0
    // exp(ph) wie vlibm_exp.s; ausserhalb von 2^-52 <= |ph| <= 708.4 haelt der Kern an (Ueber-/Unterlauf rechnet lmPow)
    movupd xmm0, [rsp+480]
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
    // Ergebnis t + t * pl
    movupd xmm0, [rsp+496]
    mulpd xmm0, xmm5
    addpd xmm0, xmm5
    movupd [rdx+rax*8], xmm0
    add rax, 2
    jmp L_top
L_int:
    // #3866: ganzzahliges y in [-64, 64] (x > 0 normal, auch 1 und 2): dieselbe Rechnung wie
    // lmPow/_powExakt in std/libm.lyx -- wiederholtes Malnehmen, jedes Produkt muss exakt sein
    // (_prodFehler == 0, 1e-290 < p < 1e290); sonst haelt das Paar an und lmPow rechnet es.
    // y == 1 und y == 2 nimmt lmPow ohne diese Pruefung (x bzw. x*x), x == 2 ueber lmLdexp (exakt wie hier).
    movupd xmm0, [rdi+rax*8]
    movupd xmm1, [rsp+0]
    movupd xmm2, [rip+K_minnorm]
    cmplepd xmm2, xmm0
    movapd xmm3, xmm0
    movupd xmm7, [rip+K_inf]
    cmpltpd xmm3, xmm7
    andpd xmm2, xmm3
    movapd xmm3, xmm1
    movupd xmm7, [rip+K_abs]
    // xmm3 = |y|
    andpd xmm3, xmm7
    movapd xmm4, xmm3
    movupd xmm7, [rip+K_y64]
    cmplepd xmm4, xmm7
    andpd xmm2, xmm4
    cvttpd2dq xmm5, xmm1
    cvtdq2pd xmm5, xmm5
    cmpeqpd xmm5, xmm1
    andpd xmm2, xmm5
    movmskpd r8d, xmm2
    cmp r8d, 3
    jne L_done
    // a
    movupd [rsp+256], xmm0
    movupd xmm5, [rip+K_split]
    mulpd xmm5, xmm0
    movapd xmm6, xmm5
    subpd xmm6, xmm0
    subpd xmm5, xmm6
    // bh
    movupd [rsp+272], xmm5
    movapd xmm6, xmm0
    subpd xmm6, xmm5
    // bl
    movupd [rsp+288], xmm6
    // y in {1, 2}: keine Schleife (n = 0), Ergebnis hinten
    movapd xmm5, xmm1
    movupd xmm7, [rip+K_one]
    cmpeqpd xmm5, xmm7
    movapd xmm6, xmm1
    movupd xmm7, [rip+K_two]
    cmpeqpd xmm6, xmm7
    orpd xmm5, xmm6
    // n = |y| sonst 0
    andnpd xmm5, xmm3
    movapd xmm3, xmm5
    // w
    movupd xmm2, [rip+K_one]
L_il:
    xorpd xmm4, xmm4
    // aktiv: 0 < n
    cmpltpd xmm4, xmm3
    movmskpd r8d, xmm4
    test r8d, r8d
    jz L_ie
    movapd xmm0, xmm2
    movupd xmm7, [rsp+256]
    // p = w*a
    mulpd xmm0, xmm7
    // Fehlerterm: ah = c - (c - w), al = w - ah
    movupd xmm5, [rip+K_split]
    mulpd xmm5, xmm2
    movapd xmm6, xmm5
    subpd xmm6, xmm2
    // ah
    subpd xmm5, xmm6
    movapd xmm6, xmm2
    // al
    subpd xmm6, xmm5
    // bh
    movupd xmm1, [rsp+272]
    movapd xmm7, xmm5
    mulpd xmm7, xmm1
    // ah*bh - p
    subpd xmm7, xmm0
    // bl
    movupd xmm1, [rsp+288]
    mulpd xmm5, xmm1
    // + ah*bl
    addpd xmm7, xmm5
    movupd xmm5, [rsp+272]
    mulpd xmm5, xmm6
    // + al*bh
    addpd xmm7, xmm5
    movupd xmm5, [rsp+288]
    mulpd xmm6, xmm5
    // + al*bl
    addpd xmm7, xmm6
    xorpd xmm5, xmm5
    // exakt
    cmpeqpd xmm7, xmm5
    movapd xmm5, xmm0
    movupd xmm6, [rip+K_hi290]
    cmpltpd xmm5, xmm6
    andpd xmm7, xmm5
    movupd xmm5, [rip+K_lo290]
    cmpltpd xmm5, xmm0
    andpd xmm7, xmm5
    // aktiv und nicht ok
    andnpd xmm7, xmm4
    movmskpd r8d, xmm7
    test r8d, r8d
    jnz L_done
    andpd xmm0, xmm4
    movapd xmm5, xmm4
    andnpd xmm5, xmm2
    orpd xmm0, xmm5
    // w = aktiv ? p : w
    movapd xmm2, xmm0
    movupd xmm5, [rip+K_one]
    andpd xmm5, xmm4
    // n -= 1
    subpd xmm3, xmm5
    jmp L_il
L_ie:
    // y
    movupd xmm1, [rsp+0]
    movupd xmm5, [rip+K_one]
    // 1/w
    divpd xmm5, xmm2
    xorpd xmm6, xmm6
    movapd xmm7, xmm1
    // y < 0
    cmpltpd xmm7, xmm6
    andpd xmm5, xmm7
    andnpd xmm7, xmm2
    orpd xmm5, xmm7
    movapd xmm2, xmm5
    // a
    movupd xmm0, [rsp+256]
    movapd xmm5, xmm1
    movupd xmm7, [rip+K_two]
    // y == 2
    cmpeqpd xmm5, xmm7
    movapd xmm6, xmm0
    mulpd xmm6, xmm0
    andpd xmm6, xmm5
    andnpd xmm5, xmm2
    orpd xmm5, xmm6
    movapd xmm2, xmm5
    movapd xmm5, xmm1
    movupd xmm7, [rip+K_one]
    // y == 1
    cmpeqpd xmm5, xmm7
    movapd xmm6, xmm0
    andpd xmm6, xmm5
    andnpd xmm5, xmm2
    orpd xmm5, xmm6
    movupd [rdx+rax*8], xmm5
    add rax, 2
    jmp L_top
L_done:
    add rsp, 528
    jmp L_end
K_hi290: .quad 0x7c2485ce9e7a065f, 0x7c2485ce9e7a065f
K_lo290: .quad 0x03b8f2b061aea072, 0x03b8f2b061aea072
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
K_i1023: .quad 0x000003ff000003ff, 0x000003ff000003ff
K_minnorm: .quad 0x0010000000000000, 0x0010000000000000
K_inf: .quad 0x7ff0000000000000, 0x7ff0000000000000
K_y1e9: .quad 0x41cdcd6500000000, 0x41cdcd6500000000
K_y64: .quad 0x4050000000000000, 0x4050000000000000
K_k1022: .quad 0x408ff00000000000, 0x408ff00000000000
K_mant: .quad 0x000fffffffffffff, 0x000fffffffffffff
K_sqrt2h: .quad 0x3fe6a09e667f3bcd, 0x3fe6a09e667f3bcd
K_split: .quad 0x41a0000002000000, 0x41a0000002000000
K_r23: .quad 0x3fa642c8590b2164, 0x3fa642c8590b2164
K_r21: .quad 0x3fa8618618618618, 0x3fa8618618618618
K_r19: .quad 0x3faaf286bca1af28, 0x3faaf286bca1af28
K_r17: .quad 0x3fae1e1e1e1e1e1e, 0x3fae1e1e1e1e1e1e
K_r15: .quad 0x3fb1111111111111, 0x3fb1111111111111
K_r13: .quad 0x3fb3b13b13b13b14, 0x3fb3b13b13b13b14
K_r11: .quad 0x3fb745d1745d1746, 0x3fb745d1745d1746
K_r9: .quad 0x3fbc71c71c71c71c, 0x3fbc71c71c71c71c
K_r7: .quad 0x3fc2492492492492, 0x3fc2492492492492
K_r5: .quad 0x3fc999999999999a, 0x3fc999999999999a
K_r3: .quad 0x3fd5555555555555, 0x3fd5555555555555
L_end:
