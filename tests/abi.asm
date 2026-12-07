EXTERN Sha256:PROC
EXTERN Sha256Init:PROC

.const
abc BYTE "abc"                   ; Короткий непустой вход задействует сжатие финального блока.

SaveRegister MACRO reg
    push reg
    .pushreg reg                 ; Запись для раскрутки стека соответствует только что выполненному PUSH.
ENDM

SaveXmm MACRO reg,slot
    movdqa [rsp+slot],reg
    .savexmm128 reg,slot        ; Описываем, где лежат исходные 128 бит регистра.
ENDM

SeedXmm MACRO reg,value
    mov eax,value
    movd reg,eax
    pshufd reg,reg,0             ; Копируем младший DWORD во все четыре позиции XMM.
ENDM

CheckRegister MACRO reg,value
    mov rdx,value
    cmp reg,rdx                  ; Сравниваем все 64 бита, включая старшую половину.
    jne BadRegister
ENDM

CheckXmm MACRO reg,value
    SeedXmm xmm0,value          ; Собираем ожидаемый вектор в volatile-регистре.
    pcmpeqb xmm0,reg            ; Совпавший байт даёт FFh, несовпавший — 00h.
    pmovmskb eax,xmm0           ; Старший бит каждого из 16 байт становится одним битом маски.
    cmp eax,0ffffh               ; Все 16 бит должны быть единицами.
    jne BadXmm
ENDM

.code
; ProbeAbi — тестовая обёртка. Сохраняет регистры своего вызывающего кода,
; подставляет контрольные значения, вызывает проверяемую процедуру и сверяет
; значения сразу после возврата. Затем восстанавливает исходные регистры.
; RCX — адрес буфера состояния. EDX: 0 — Sha256Init, 1 — хэш abc, 2 — вызов с NULL.
; EAX: 0 — проверка прошла, 1 — изменён GPR, 2 — изменён XMM, 3 — проблема с x87.
;
; Стек после пролога: 0–31 — shadow space для вызова DLL, 32–39 — пятый аргумент,
; 40–43 — слово управления x87 до и после вызова, 48–55 — результат инструкции x87,
; 64–223 — сохранённые XMM6–XMM15. Слоты XMM выровнены на 16 байт.
ProbeAbi PROC FRAME
    SaveRegister rbx
    SaveRegister rbp
    SaveRegister rdi
    SaveRegister rsi
    SaveRegister r12
    SaveRegister r13
    SaveRegister r14
    SaveRegister r15
    sub rsp,232                  ; После восьми PUSH это даёт выравнивание RSP на 16 байт перед CALL.
    .allocstack 232
    SaveXmm xmm6,64
    SaveXmm xmm7,80
    SaveXmm xmm8,96
    SaveXmm xmm9,112
    SaveXmm xmm10,128
    SaveXmm xmm11,144
    SaveXmm xmm12,160
    SaveXmm xmm13,176
    SaveXmm xmm14,192
    SaveXmm xmm15,208
    .endprolog                   ; Дальше можно менять сохранённые регистры для теста.

    fnstcw WORD PTR [rsp+40]     ; Снимаем исходное управляющее слово x87, включая режим округления.
    mov rbx,010000000001h        ; У каждого GPR свой шаблон с ненулевой старшей половиной.
    mov rbp,020000000002h
    mov rdi,030000000003h
    mov rsi,040000000004h
    mov r12,050000000005h
    mov r13,060000000006h
    mov r14,070000000007h
    mov r15,080000000008h
    SeedXmm xmm6,6              ; Разные шаблоны XMM позволяют заметить и подмену одного регистра другим.
    SeedXmm xmm7,7
    SeedXmm xmm8,8
    SeedXmm xmm9,9
    SeedXmm xmm10,10
    SeedXmm xmm11,11
    SeedXmm xmm12,12
    SeedXmm xmm13,13
    SeedXmm xmm14,14
    SeedXmm xmm15,15

    test edx,edx
    jz CheckInit
    mov r9,rcx                   ; Для Sha256 указатель на состояние переносим из RCX в четвёртый аргумент.
    lea rcx,abc                   ; В обычном режиме RCX указывает на три байта сообщения.
    cmp edx,2
    jne CheckHash
    xor ecx,ecx                  ; В режиме 2 передаём NULL при ненулевой длине, чтобы проверить ранний выход.
CheckHash:
    mov edx,3                    ; Полная длина сообщения.
    mov r8d,3                    ; Длина единственного сегмента.
    mov QWORD PTR [rsp+32],1      ; Слот пятого аргумента до CALL. Внутри Sha256 он будет по [rsp+40].
    call Sha256
    jmp CheckState
CheckInit:
    call Sha256Init               ; Адрес состояния уже в RCX, других аргументов у процедуры нет.

CheckState:
    CheckRegister rbx,010000000001h ; Проверяем именно те регистры, которые Windows x64 требует сохранять.
    CheckRegister rbp,020000000002h
    CheckRegister rdi,030000000003h
    CheckRegister rsi,040000000004h
    CheckRegister r12,050000000005h
    CheckRegister r13,060000000006h
    CheckRegister r14,070000000007h
    CheckRegister r15,080000000008h
    CheckXmm xmm6,6
    CheckXmm xmm7,7
    CheckXmm xmm8,8
    CheckXmm xmm9,9
    CheckXmm xmm10,10
    CheckXmm xmm11,11
    CheckXmm xmm12,12
    CheckXmm xmm13,13
    CheckXmm xmm14,14
    CheckXmm xmm15,15

    fnstcw WORD PTR [rsp+42]     ; Сравниваем управляющее слово x87 до и после вызова.
    mov ax,WORD PTR [rsp+40]
    cmp ax,WORD PTR [rsp+42]
    jne BadFpu
    fld1                         ; Практическая проверка x87: после MMX должен быть доступен слот стека x87.
    fstp QWORD PTR [rsp+48]       ; Сохраняем 1.0 как double и одновременно снимаем его со стека x87.
    mov rdx,03ff0000000000000h    ; Точное битовое представление double со значением 1.0.
    cmp QWORD PTR [rsp+48],rdx
    jne BadFpu
    xor eax,eax
    jmp RestoreRegisters
BadRegister:
    mov eax,1
    jmp RestoreRegisters
BadXmm:
    mov eax,2
    jmp RestoreRegisters
BadFpu:
    mov eax,3
RestoreRegisters:
    emms                         ; Приводим теги x87 в порядок и на ветке, где тест обнаружил проблему.
    fnclex                       ; Очищаем флаги исключений, которые могла оставить проверка x87.
    fldcw WORD PTR [rsp+40]       ; Восстанавливаем управляющее слово вызывающего кода.
    movdqa xmm6,[rsp+64]
    movdqa xmm7,[rsp+80]
    movdqa xmm8,[rsp+96]
    movdqa xmm9,[rsp+112]
    movdqa xmm10,[rsp+128]
    movdqa xmm11,[rsp+144]
    movdqa xmm12,[rsp+160]
    movdqa xmm13,[rsp+176]
    movdqa xmm14,[rsp+192]
    movdqa xmm15,[rsp+208]
    add rsp,232                  ; Освобождаем локальную область и снимаем GPR в обратном порядке.
    pop r15
    pop r14
    pop r13
    pop r12
    pop rsi
    pop rdi
    pop rbp
    pop rbx
    ret
ProbeAbi ENDP
END
