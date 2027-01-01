# Handgeschriebene x86-64-Kerne fuer VPCLMULQDQ-GHASH (#2663), VNNI, GFNI und
# AMX (#3296). Je Abschnitt ein Builtin; tools/gen_x86_hw_kern.sh macht daraus
# src/backend/x86_hw_kern.lyx (dieselben Bytes fuer codegen_x86 und emit_lyxos).
# Argumente rdi, rsi, rdx, rcx; Ergebnis rax; nur aufrufereigene Register.

# ghash_blocks4(z, hpow, data, groups): z := Horner ueber 4*groups Bloecke mit
# EINER Reduktion je Vierergruppe. hpow = H^4,H^3,H^2,H^1 (je 16 Byte, wie H
# bei ghash_blocks umgedreht). Z geht nur in den ERSTEN Block der Gruppe ein.
.section .text.ghash4
        xorl    %eax, %eax
        testq   %rcx, %rcx
        jz      3f
        vmovdqu (%rdi), %xmm0
        vbroadcasti128 9f(%rip), %ymm8
1:      vmovdqu (%rdx), %ymm1
        vmovdqu 32(%rdx), %ymm2
        vpshufb %ymm8, %ymm1, %ymm1
        vpshufb %ymm8, %ymm2, %ymm2
        vpxor   %ymm0, %ymm1, %ymm1
        vmovdqu (%rsi), %ymm10
        vmovdqu 32(%rsi), %ymm11
        vpclmulqdq $0x00, %ymm10, %ymm1, %ymm3
        vpclmulqdq $0x11, %ymm10, %ymm1, %ymm4
        vpclmulqdq $0x10, %ymm10, %ymm1, %ymm5
        vpclmulqdq $0x01, %ymm10, %ymm1, %ymm6
        vpclmulqdq $0x00, %ymm11, %ymm2, %ymm7
        vpxor   %ymm7, %ymm3, %ymm3
        vpclmulqdq $0x11, %ymm11, %ymm2, %ymm7
        vpxor   %ymm7, %ymm4, %ymm4
        vpclmulqdq $0x10, %ymm11, %ymm2, %ymm7
        vpxor   %ymm7, %ymm5, %ymm5
        vpclmulqdq $0x01, %ymm11, %ymm2, %ymm7
        vpxor   %ymm7, %ymm6, %ymm6
        vpxor   %ymm6, %ymm5, %ymm5
        vextracti128 $1, %ymm3, %xmm7
        vpxor   %xmm7, %xmm3, %xmm3
        vextracti128 $1, %ymm4, %xmm7
        vpxor   %xmm7, %xmm4, %xmm4
        vextracti128 $1, %ymm5, %xmm7
        vpxor   %xmm7, %xmm5, %xmm5
        # ab hier dieselbe Rechnung wie ghash_blocks (codegen_x86), VEX-kodiert
        vpslldq $8, %xmm5, %xmm6
        vpsrldq $8, %xmm5, %xmm5
        vpxor   %xmm6, %xmm3, %xmm3
        vpxor   %xmm5, %xmm4, %xmm4
        vpsrld  $31, %xmm3, %xmm6
        vpsrld  $31, %xmm4, %xmm7
        vpslld  $1, %xmm3, %xmm3
        vpslld  $1, %xmm4, %xmm4
        vpsrldq $12, %xmm6, %xmm5
        vpslldq $4, %xmm7, %xmm7
        vpslldq $4, %xmm6, %xmm6
        vpor    %xmm6, %xmm3, %xmm3
        vpor    %xmm7, %xmm4, %xmm4
        vpor    %xmm5, %xmm4, %xmm4
        vpslld  $31, %xmm3, %xmm6
        vpslld  $30, %xmm3, %xmm7
        vpslld  $25, %xmm3, %xmm5
        vpxor   %xmm7, %xmm6, %xmm6
        vpxor   %xmm5, %xmm6, %xmm6
        vpsrldq $4, %xmm6, %xmm7
        vpslldq $12, %xmm6, %xmm6
        vpxor   %xmm6, %xmm3, %xmm3
        vpsrld  $1, %xmm3, %xmm2
        vpsrld  $2, %xmm3, %xmm5
        vpsrld  $7, %xmm3, %xmm6
        vpxor   %xmm5, %xmm2, %xmm2
        vpxor   %xmm6, %xmm2, %xmm2
        vpxor   %xmm7, %xmm2, %xmm2
        vpxor   %xmm2, %xmm3, %xmm3
        vpxor   %xmm3, %xmm4, %xmm0
        addq    $64, %rdx
        decq    %rcx
        jnz     1b
        vmovdqu %xmm0, (%rdi)
        vzeroupper
3:      xorl    %eax, %eax
        jmp     4f
9:      .byte   15,14,13,12,11,10,9,8,7,6,5,4,3,2,1,0
4:

# dot_s8_vnni256(a, b, blocks): Summe a[i]*b[i] (int8) ueber 32*blocks Byte,
# AVX-VNNI (VEX). VPDPBUSD rechnet vorzeichenlos*vorzeichenbehaftet, darum
# (a^0x80)*b - 128*b. Hoechstens 8192 Bloecke je Aufruf (int32-Bahnen).
.section .text.vnni256
        vpxor   %xmm0, %xmm0, %xmm0
        vpxor   %xmm1, %xmm1, %xmm1
        movl    $0x80808080, %eax
        vmovd   %eax, %xmm2
        vpbroadcastd %xmm2, %ymm2
        testq   %rdx, %rdx
        jz      2f
1:      vpxor   (%rdi), %ymm2, %ymm3
        vmovdqu (%rsi), %ymm4
        {vex} vpdpbusd %ymm4, %ymm3, %ymm0
        {vex} vpdpbusd %ymm4, %ymm2, %ymm1
        addq    $32, %rdi
        addq    $32, %rsi
        decq    %rdx
        jnz     1b
2:      vpsubd  %ymm1, %ymm0, %ymm0
        vpmovsxdq %xmm0, %ymm3
        vextracti128 $1, %ymm0, %xmm4
        vpmovsxdq %xmm4, %ymm4
        vpaddq  %ymm4, %ymm3, %ymm3
        vextracti128 $1, %ymm3, %xmm4
        vpaddq  %xmm4, %xmm3, %xmm3
        vpsrldq $8, %xmm3, %xmm4
        vpaddq  %xmm4, %xmm3, %xmm3
        vmovq   %xmm3, %rax
        vzeroupper

# dot_s8_vnni512(a, b, blocks): dasselbe ueber 64*blocks Byte, AVX-512 VNNI.
.section .text.vnni512
        vpxord  %zmm0, %zmm0, %zmm0
        vpxord  %zmm1, %zmm1, %zmm1
        movl    $0x80808080, %eax
        vpbroadcastd %eax, %zmm2
        testq   %rdx, %rdx
        jz      2f
1:      vpxord  (%rdi), %zmm2, %zmm3
        vmovdqu32 (%rsi), %zmm4
        vpdpbusd %zmm4, %zmm3, %zmm0
        vpdpbusd %zmm4, %zmm2, %zmm1
        addq    $64, %rdi
        addq    $64, %rsi
        decq    %rdx
        jnz     1b
2:      vpsubd  %zmm1, %zmm0, %zmm0
        vpmovsxdq %ymm0, %zmm3
        vextracti64x4 $1, %zmm0, %ymm4
        vpmovsxdq %ymm4, %zmm4
        vpaddq  %zmm4, %zmm3, %zmm3
        vextracti64x4 $1, %zmm3, %ymm4
        vpaddq  %ymm4, %ymm3, %ymm3
        vextracti128 $1, %ymm3, %xmm4
        vpaddq  %xmm4, %xmm3, %xmm3
        vpsrldq $8, %xmm3, %xmm4
        vpaddq  %xmm4, %xmm3, %xmm3
        vmovq   %xmm3, %rax
        vzeroupper

# gfni_sbox64(x): AES-S-Box auf alle acht Byte von x, ohne Tabelle.
.section .text.gfsbox
        movq    %rdi, %xmm0
        movabsq $0xF1E3C78F1F3E7CF8, %rax
        movq    %rax, %xmm1
        gf2p8affineinvqb $0x63, %xmm1, %xmm0
        movq    %xmm0, %rax

# gfni_inv_sbox64(x): inverse S-Box = Inverses der zurueckgerechneten Affine.
.section .text.gfinv
        movq    %rdi, %xmm0
        movabsq $0xA44992254A942952, %rax
        movq    %rax, %xmm1
        gf2p8affineqb $0x05, %xmm1, %xmm0
        movabsq $0x0102040810204080, %rax
        movq    %rax, %xmm1
        gf2p8affineinvqb $0, %xmm1, %xmm0
        movq    %xmm0, %rax

# gfni_mul64(a, b): acht GF(2^8)-Produkte (AES-Polynom 0x11B), byteweise.
.section .text.gfmul
        movq    %rdi, %xmm0
        movq    %rsi, %xmm1
        gf2p8mulb %xmm1, %xmm0
        movq    %xmm0, %rax

# amx_enable(): Linux arch_prctl(ARCH_REQ_XCOMP_PERM, XTILEDATA); 0 = erlaubt.
.section .text.amxan
        movl    $158, %eax
        movl    $0x1023, %edi
        movl    $18, %esi
        syscall

# amx_gemv_s8(out, w, x, cols) -- Ziel zuerst wie bei den Nachbarn (ifc_fluss): out[0..15] (int32) = Zeile r von w (Abstand
# cols) mal x, ueber die ersten cols&~63 Spalten. Ein Akkumulator fasst 2047
# Spaltenbloecke, der Aufrufer begrenzt cols.
.section .text.amxgemv
        movq    %rdi, %r8                # out
        movq    %rsi, %rdi               # w
        movq    %rdx, %rsi               # x
        movq    %rcx, %rdx               # cols
        movq    %r8, %rcx
        subq    $64, %rsp
        xorl    %eax, %eax
        movq    %rax, (%rsp)
        movq    %rax, 8(%rsp)
        movq    %rax, 16(%rsp)
        movq    %rax, 24(%rsp)
        movq    %rax, 32(%rsp)
        movq    %rax, 40(%rsp)
        movq    %rax, 48(%rsp)
        movq    %rax, 56(%rsp)
        movb    $1, (%rsp)               # Palette 1
        movw    $4, 16(%rsp)             # tmm0: 16 x 4 Byte (Akkumulator)
        movw    $64, 18(%rsp)            # tmm1: 16 x 64 Byte (Gewichte)
        movw    $4, 20(%rsp)             # tmm2: 16 x 4 Byte (x im VNNI-Satz)
        movb    $16, 48(%rsp)
        movb    $16, 49(%rsp)
        movb    $16, 50(%rsp)
        ldtilecfg (%rsp)
        tilezero %tmm0
        movl    $4, %r9d
        movq    %rdx, %r8
        shrq    $6, %r8
        jz      2f
1:      tileloadd (%rdi,%rdx,1), %tmm1
        tileloadd (%rsi,%r9,1), %tmm2
        tdpbssd %tmm2, %tmm1, %tmm0
        addq    $64, %rdi
        addq    $64, %rsi
        decq    %r8
        jnz     1b
2:      tilestored %tmm0, (%rcx,%r9,1)
        tilerelease
        addq    $64, %rsp
        xorl    %eax, %eax
