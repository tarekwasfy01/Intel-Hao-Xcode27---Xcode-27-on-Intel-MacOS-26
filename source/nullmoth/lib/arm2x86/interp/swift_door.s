
.text
.p2align 4
.globl ___arm2x86_swift_door
___arm2x86_swift_door:
  .cfi_startproc
  pushq %rbp
  .cfi_def_cfa_offset 16
  .cfi_offset %rbp, -16
  movq %rsp, %rbp
  .cfi_def_cfa_register %rbp
  pushq %rbx
  .cfi_offset %rbx, -24
  pushq %r12
  .cfi_offset %r12, -32
  pushq %r13
  .cfi_offset %r13, -40
  pushq %r14
  .cfi_offset %r14, -48
  pushq %r15
  .cfi_offset %r15, -56

  andq $-16, %rsp
  subq $544, %rsp

  movq %rsi, %rbx
  movq %rdx, %r15
  movq %rdi, 512(%rsp)
  movq %r8,  520(%rsp)

  movq  %rcx, %r9
  xorq  %r10, %r10
  movq  520(%rsp), %rax
  cmpq  $7, %rax
  jl    L_sd_copy
  movq  48(%rbx), %rdx
  movq  %rdx, 0(%rsp)
  movq  $8, %r10
  cmpq  $8, %rax
  jl    L_sd_copy
  movq  56(%rbx), %rdx
  movq  %rdx, 8(%rsp)
  movq  $16, %r10

L_sd_copy:
  xorq  %r11, %r11
L_sd_loop:
  movq  %r10, %rdx
  leaq  (%rdx,%r11,8), %rdx
  cmpq  $512, %rdx
  jae   L_sd_done
  movq  (%r9,%r11,8), %rax
  movq  %rax, (%rsp,%rdx,1)
  incq  %r11
  jmp   L_sd_loop
L_sd_done:

  movdqu    0(%r15), %xmm0
  movdqu   16(%r15), %xmm1
  movdqu   32(%r15), %xmm2
  movdqu   48(%r15), %xmm3
  movdqu   64(%r15), %xmm4
  movdqu   80(%r15), %xmm5
  movdqu   96(%r15), %xmm6
  movdqu  112(%r15), %xmm7

  movq  160(%rbx), %r13
  movq  168(%rbx), %r12
  movq  176(%rbx), %r14
  movq    0(%rbx), %rdi
  movq    8(%rbx), %rsi
  movq   16(%rbx), %rdx
  movq   24(%rbx), %rcx
  movq   32(%rbx), %r8
  movq   40(%rbx), %r9

  movq  512(%rsp), %r11
  movq   64(%rbx), %rax
  callq *%r11

  movq %rax, 0(%rbx)
  movq %rdx, 8(%rbx)

  movq %rcx, 16(%rbx)
  movq %r8,  24(%rbx)
  movq %r12, 168(%rbx)
  movdqu %xmm0,  0(%r15)
  movdqu %xmm1, 16(%r15)
  movdqu %xmm2, 32(%r15)
  movdqu %xmm3, 48(%r15)

  leaq -40(%rbp), %rsp
  popq %r15
  popq %r14
  popq %r13
  popq %r12
  popq %rbx
  popq %rbp
  retq
  .cfi_endproc
