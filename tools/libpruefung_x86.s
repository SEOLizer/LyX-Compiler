# tools/libpruefung_x86.s -- #4132: SHA-256 der Vertragsbibliotheken beim Start.
#
# Die Bytes in src/backend/libpruefung_kern.lyx sind aus dieser Datei
# assembliert; tests/cdc_libpruefung_4132_test.sh vergleicht beide.
#
#   as --64 -o lp.o tools/libpruefung_x86.s
#   objcopy -O binary --only-section=.text lp.o lp.bin
#
# Aufruf aus der Preinit-Funktion: rdi = Tabelle, rsi = _DYNAMIC.
# Tabelle: K[64] (256 Byte), H0[8] (32), dann je Bibliothek
# { u8 n; Dateiname[n]; SHA-256[32] }, Ende n = 0.
# Der geladene Pfad kommt aus der link_map des Laders (DT_DEBUG). Jede
# Abweichung und jeder Fehlschlag beendet den Prozess mit 126.
# rsp/rbp und r12-r15/rbx bleiben erhalten; Ruecksprung nur bei Erfolg.
.intel_syntax noprefix
.text
.equ W, 0
.equ H, 256
.equ V, 288
.equ TAIL, 320
.equ PFAD, 448
.equ BILD, 456
.equ LEN, 464
.equ EINTRAG, 472
.equ KARTE, 480
.equ TREFFER, 488

pruefen:
  push rbp
  push rbx
  push r12
  push r13
  push r14
  push r15
  sub rsp, 504
  mov rbp, rsp
  mov r15, rdi
dyn:
  mov rax, [rsi]
  test rax, rax
  jz fehler
  cmp rax, 21
  je dyn_da
  add rsi, 16
  jmp dyn
dyn_da:
  mov rax, [rsi+8]
  test rax, rax
  jz fehler
  mov rbx, [rax+8]
  lea r14, [r15+288]
eintrag:
  cmp byte ptr [r14], 0
  je fertig
  mov qword ptr [rbp+TREFFER], 0
  mov r12, rbx
karte:
  test r12, r12
  jz karte_ende
  mov rsi, [r12+8]
  mov rdi, rsi
basis:
  mov al, [rsi]
  test al, al
  jz basis_ende
  inc rsi
  cmp al, 47
  jne basis
  mov rdi, rsi
  jmp basis
basis_ende:
  movzx ecx, byte ptr [r14]
  xor edx, edx
vergleich:
  cmp edx, ecx
  je vergleich_ende
  mov al, [rdi+rdx]
  cmp al, [r14+rdx+1]
  jne weiter
  inc edx
  jmp vergleich
vergleich_ende:
  cmp byte ptr [rdi+rdx], 0
  jne weiter
  mov [rbp+KARTE], r12
  mov rax, [r12+8]
  mov [rbp+PFAD], rax
  call datei
  movzx eax, byte ptr [r14]
  lea rsi, [r14+rax+1]
  xor ecx, ecx
summe:
  mov eax, [rbp+rcx*4+H]
  bswap eax
  cmp eax, [rsi+rcx*4]
  jne fehler
  inc ecx
  cmp ecx, 8
  jne summe
  inc qword ptr [rbp+TREFFER]
  mov r12, [rbp+KARTE]
weiter:
  mov r12, [r12+24]
  jmp karte
karte_ende:
  cmp qword ptr [rbp+TREFFER], 0
  je fehler
  movzx eax, byte ptr [r14]
  lea r14, [r14+rax+33]
  jmp eintrag
fertig:
  add rsp, 504
  pop r15
  pop r14
  pop r13
  pop r12
  pop rbx
  pop rbp
  ret

# SHA-256 der Datei [rbp+PFAD] nach [rbp+H]. (Rahmen des Aufrufers: rbp.)
datei:
  mov rdi, -100
  mov rsi, [rbp+PFAD]
  xor edx, edx
  xor r10d, r10d
  mov eax, 257               # die Nummer zuletzt: lyxc-capcheck liest sie so
  syscall
  test rax, rax
  js fehler
  mov r13, rax
  mov rdi, r13
  xor esi, esi
  mov edx, 2
  mov eax, 8
  syscall
  test rax, rax
  jle fehler
  mov [rbp+LEN], rax
  mov rsi, rax
  xor edi, edi
  mov edx, 1
  mov r10d, 2
  mov r8, r13
  xor r9d, r9d
  mov eax, 9
  syscall
  cmp rax, -4095
  jae fehler
  mov [rbp+BILD], rax
  mov rdi, r13
  mov eax, 3
  syscall
  xor ecx, ecx
anfang:
  mov eax, [r15+rcx*4+256]
  mov [rbp+rcx*4+H], eax
  inc ecx
  cmp ecx, 8
  jne anfang
  mov r13, [rbp+BILD]
  mov r12, [rbp+LEN]
voll:
  cmp r12, 64
  jb rest
  mov rsi, r13
  call block
  add r13, 64
  sub r12, 64
  jmp voll
rest:
  xor eax, eax
  xor ecx, ecx
leeren:
  mov [rbp+rcx*8+TAIL], rax
  inc ecx
  cmp ecx, 16
  jne leeren
  xor ecx, ecx
kopieren:
  cmp rcx, r12
  je kopiert
  mov al, [r13+rcx]
  mov [rbp+rcx+TAIL], al
  inc rcx
  jmp kopieren
kopiert:
  mov byte ptr [rbp+rcx+TAIL], 0x80
  mov rax, [rbp+LEN]
  shl rax, 3
  bswap rax
  cmp r12, 56
  jb ein_block
  mov [rbp+TAIL+120], rax
  lea rsi, [rbp+TAIL]
  call block
  lea rsi, [rbp+TAIL+64]
  call block
  jmp entladen
ein_block:
  mov [rbp+TAIL+56], rax
  lea rsi, [rbp+TAIL]
  call block
entladen:
  mov rdi, [rbp+BILD]
  mov rsi, [rbp+LEN]
  mov eax, 11
  syscall
  ret

# Ein 64-Byte-Block ab rsi in den Zustand [rbp+H].
block:
  xor ecx, ecx
w1:
  mov eax, [rsi+rcx*4]
  bswap eax
  mov [rbp+rcx*4+W], eax
  inc ecx
  cmp ecx, 16
  jne w1
w2:
  mov eax, [rbp+rcx*4+W-60]
  mov edx, eax
  ror edx, 7
  mov edi, eax
  ror edi, 18
  xor edx, edi
  shr eax, 3
  xor edx, eax
  mov eax, [rbp+rcx*4+W-8]
  mov edi, eax
  ror edi, 17
  mov r8d, eax
  ror r8d, 19
  xor edi, r8d
  shr eax, 10
  xor edi, eax
  add edx, edi
  add edx, [rbp+rcx*4+W-64]
  add edx, [rbp+rcx*4+W-28]
  mov [rbp+rcx*4+W], edx
  inc ecx
  cmp ecx, 64
  jne w2
  xor ecx, ecx
kopie:
  mov eax, [rbp+rcx*4+H]
  mov [rbp+rcx*4+V], eax
  inc ecx
  cmp ecx, 8
  jne kopie
  xor ecx, ecx
runde:
  mov eax, [rbp+V+16]
  ror eax, 6
  mov edx, [rbp+V+16]
  ror edx, 11
  xor eax, edx
  ror edx, 14
  xor eax, edx
  mov edx, [rbp+V+16]
  and edx, [rbp+V+20]
  mov edi, [rbp+V+16]
  not edi
  and edi, [rbp+V+24]
  xor edx, edi
  add eax, edx
  add eax, [rbp+V+28]
  add eax, [r15+rcx*4]
  add eax, [rbp+rcx*4+W]
  mov edx, [rbp+V]
  ror edx, 2
  mov edi, [rbp+V]
  ror edi, 13
  xor edx, edi
  ror edi, 9
  xor edx, edi
  mov edi, [rbp+V]
  and edi, [rbp+V+4]
  mov r8d, [rbp+V]
  and r8d, [rbp+V+8]
  xor edi, r8d
  mov r8d, [rbp+V+4]
  and r8d, [rbp+V+8]
  xor edi, r8d
  add edx, edi
  mov r8d, [rbp+V+24]
  mov [rbp+V+28], r8d
  mov r8d, [rbp+V+20]
  mov [rbp+V+24], r8d
  mov r8d, [rbp+V+16]
  mov [rbp+V+20], r8d
  mov r8d, [rbp+V+12]
  add r8d, eax
  mov [rbp+V+16], r8d
  mov r8d, [rbp+V+8]
  mov [rbp+V+12], r8d
  mov r8d, [rbp+V+4]
  mov [rbp+V+8], r8d
  mov r8d, [rbp+V]
  mov [rbp+V+4], r8d
  add eax, edx
  mov [rbp+V], eax
  inc ecx
  cmp ecx, 64
  jne runde
  xor ecx, ecx
plus:
  mov eax, [rbp+rcx*4+V]
  add [rbp+rcx*4+H], eax
  inc ecx
  cmp ecx, 8
  jne plus
  ret

fehler:
  mov edi, 2
  lea rsi, [rip+text]
  mov edx, text_ende - text
  mov eax, 1
  syscall
  mov edi, 126
  mov eax, 231
  syscall
text:
  .ascii "lyx: Bibliothek weicht vom SHA-256 des Vertrags ab -- Abbruch\n"
text_ende:
