bits 64
default rel

global ProbeAbi:function
extern Sha256Init
extern Sha256Update
extern Sha256Final

section .rodata
abc: db "abc"
fullBlock: times 64 db 61h

%macro CheckRegister 2
    mov rcx,%2
    cmp %1,rcx
    jne .badRegister
%endmacro

section .text

; Тестовая обёртка System V AMD64. RDI — контекст, ESI выбирает вызов,
; RDX — выходной буфер для Final. Проверяем GPR, DF, x87 и управляющие биты MXCSR.
; 0 — Init, 1 — Update с abc, 2 — Final, 3 — Update с NULL, 4 — Update с полным блоком.
ProbeAbi:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp,24                   ; После шести PUSH выравниваем стек на 16 байт перед CALL.

    fnstcw [rsp]
    stmxcsr [rsp+4]
    mov rbx,010000000001h
    mov rbp,020000000002h
    mov r12,030000000003h
    mov r13,040000000004h
    mov r14,050000000005h
    mov r15,060000000006h

    test esi,esi
    jz .init
    cmp esi,2
    je .final
    cmp esi,4
    je .fullBlock
    cmp esi,3
    lea rsi,[abc]
    mov edx,3
    jne .update
    xor esi,esi
    jmp .update
.fullBlock:
    lea rsi,[fullBlock]
    mov edx,64
.update:
    call Sha256Update wrt ..plt
    jmp .checkState
.final:
    mov rsi,rdx
    call Sha256Final wrt ..plt
    jmp .checkState
.init:
    call Sha256Init wrt ..plt

.checkState:
    CheckRegister rbx,010000000001h
    CheckRegister rbp,020000000002h
    CheckRegister r12,030000000003h
    CheckRegister r13,040000000004h
    CheckRegister r14,050000000005h
    CheckRegister r15,060000000006h
    pushfq
    pop rcx
    test ecx,400h                ; DF должен быть сброшен после вызова.
    jnz .badRegister

    fnstcw [rsp+2]
    mov ax,[rsp]
    cmp ax,[rsp+2]
    jne .badFpu
    stmxcsr [rsp+8]
    mov eax,[rsp+4]
    xor eax,[rsp+8]
    test eax,0ffc0h              ; Биты управления MXCSR должны совпасть. Флаги состояния могут меняться.
    jnz .badFpu
    fld1
    fstp qword [rsp+16]          ; После EMMS стек x87 должен принимать обычные операции.
    mov rcx,03ff0000000000000h
    cmp [rsp+16],rcx
    jne .badFpu
    xor eax,eax
    jmp .restore
.badRegister:
    mov eax,1
    jmp .restore
.badFpu:
    mov eax,2
.restore:
    cld
    emms
    fnclex
    fldcw [rsp]
    ldmxcsr [rsp+4]
    add rsp,24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
