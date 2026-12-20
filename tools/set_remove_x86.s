# rdi = Set, rsi = Element -> rax = 1 (entfernt) / 0 (nicht vorhanden)
.intel_syntax noprefix
.text
  mov r8, [rdi]
  dec r8
  mov r9, [rdi+16]
  mov rcx, rsi
  and rcx, r8
find:
  mov rax, rcx
  shl rax, 5
  add rax, r9
  cmp qword ptr [rax+24], 0
  je miss
  cmp [rax+16], rsi
  je found
  inc rcx
  and rcx, r8
  jmp find
found:
  dec qword ptr [rdi+8]
  mov rdx, rcx
next:
  inc rdx
  and rdx, r8
  mov r10, rdx
  shl r10, 5
  add r10, r9
  cmp qword ptr [r10+24], 0
  je fin
  mov rsi, [r10+16]
  and rsi, r8
  mov rax, rdx
  sub rax, rsi
  and rax, r8
  mov rsi, rdx
  sub rsi, rcx
  and rsi, r8
  cmp rax, rsi
  jb next
  mov rax, rcx
  shl rax, 5
  add rax, r9
  mov r11, [r10]
  mov [rax], r11
  mov r11, [r10+8]
  mov [rax+8], r11
  mov r11, [r10+16]
  mov [rax+16], r11
  mov qword ptr [rax+24], 1
  mov rcx, rdx
  jmp next
fin:
  mov rax, rcx
  shl rax, 5
  add rax, r9
  mov qword ptr [rax+24], 0
  mov eax, 1
  jmp ende
miss:
  xor eax, eax
ende:
