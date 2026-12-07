CTX_TOTAL_BYTES EQU 32
CTX_TAIL        EQU 40
PHASE_SHIFT     EQU 61
FINALIZED_BIT   EQU 63

.const
align 16                         ; Начальное состояние загружается двумя выровненными векторами.
initialHash DWORD 06a09e667h,0bb67ae85h,03c6ef372h,0a54ff53ah ; Первые четыре слова H[0..3] из стандарта SHA-256.
            DWORD 0510e527fh,09b05688ch,01f83d9abh,05be0cd19h

roundConstants DWORD 0428a2f98h,071374491h,0b5c0fbcfh,0e9b5dba5h ; K[0..63] по порядку раундов, по одному DWORD на раунд.
               DWORD 03956c25bh,059f111f1h,0923f82a4h,0ab1c5ed5h
               DWORD 0d807aa98h,012835b01h,0243185beh,0550c7dc3h
               DWORD 072be5d74h,080deb1feh,09bdc06a7h,0c19bf174h
               DWORD 0e49b69c1h,0efbe4786h,00fc19dc6h,0240ca1cch
               DWORD 02de92c6fh,04a7484aah,05cb0a9dch,076f988dah
               DWORD 0983e5152h,0a831c66dh,0b00327c8h,0bf597fc7h
               DWORD 0c6e00bf3h,0d5a79147h,006ca6351h,014292967h
               DWORD 027b70a85h,02e1b2138h,04d2c6dfch,053380d13h
               DWORD 0650a7354h,0766a0abbh,081c2c92eh,092722c85h
               DWORD 0a2bfe8a1h,0a81a664bh,0c24b8b70h,0c76c51a3h
               DWORD 0d192e819h,0d6990624h,0f40e3585h,0106aa070h
               DWORD 019a4c116h,01e376c08h,02748774ch,034b0bcb5h
               DWORD 0391c0cb3h,04ed8aa4ah,05b9cca4fh,0682e6ff3h
               DWORD 0748f82eeh,078a5636fh,084c87814h,08cc70208h
               DWORD 090befffah,0a4506cebh,0bef9a3f7h,0c67178f2h

IFDEF SHA256_USE_SHA_NI
align 16
shaNiByteShuffle BYTE 3,2,1,0,7,6,5,4,11,10,9,8,15,14,13,12
ENDIF

; Входной вектор содержит 16 байт сообщения в исходном порядке.
; Чтобы получить четыре числовых слова SHA-256, меняем порядок байтов внутри каждого DWORD.
SwapWordBytes MACRO words
    movdqa xmm4,words
    psllw xmm4,8                  ; Сдвиги 16-битные: младший байт каждой пары становится старшим.
    psrlw words,8                 ; Старший байт той же пары становится младшим.
    por words,xmm4               ; [b0,b1,b2,b3] превращается в [b1,b0,b3,b2] в каждом DWORD.
    pshuflw words,words,0b1h     ; Маска 0B1h меняет соседние пары байтов в младших 64 битах.
    pshufhw words,words,0b1h     ; То же в старших 64 битах. Порядок самих DWORD сохраняется.
ENDM

; Малая сигма расписания: ROTR(x, rotate1) XOR ROTR(x, rotate2) XOR SHR(x, shift).
; SSE2 выполняет сдвиги по четырём DWORD параллельно. У правой и левой частей
; одного вращения биты не пересекаются, поэтому их можно сложить через XOR.
SmallSigma MACRO words,temp1,temp2,rotate1,rotate2,shift
    movdqa temp1,words
    movdqa temp2,words
    psrld temp1,rotate1
    pslld temp2,32-rotate1
    pxor temp1,temp2             ; Первое вращение целиком.
    movdqa temp2,words
    psrld temp2,rotate2
    pxor temp1,temp2             ; Правая часть второго вращения.
    movdqa temp2,words
    pslld temp2,32-rotate2
    pxor temp1,temp2             ; Левая часть второго вращения.
    psrld words,shift            ; Последнее слагаемое — логический сдвиг с заполнением нулями.
    pxor words,temp1             ; Результат возвращается в исходном регистре words.
ENDM

; Расписание — окно из 16 слов W[t-16..t-1] в четырёх XMM от oldest до newest.
; Считаем W[t..t+3] вместо oldest по формуле
; W[i] = W[i-16] + σ0(W[i-15]) + W[i-7] + σ1(W[i-2]) по модулю 2^32.
; Для двух старших новых слов σ1 зависит от двух младших новых слов, поэтому
; это слагаемое вычисляется в два приёма. Остальные части складываются параллельно.
ExpandSchedule MACRO oldest,nextWords,later,newest
    movdqa xmm4,oldest
    psrldq xmm4,4                ; Убираем W[t-16], освобождая старшую позицию вектора.
    movdqa xmm5,nextWords
    pslldq xmm5,12               ; W[t-12] из соседнего регистра попадает в эту позицию.
    por xmm4,xmm5                ; Теперь XMM4 содержит W[t-15..t-12], аргументы σ0.

    movq rax,nextWords           ; Младшая половина nextWords временно переезжает в RAX.
    pshufd xmm5,nextWords,4eh    ; Меняем половины местами в копии, чтобы извлечь старшую через MOVQ.
    movq rcx,xmm5                ; Старшая половина в RCX. Сам nextWords теперь рабочий XMM.
    SmallSigma xmm4,xmm5,nextWords,7,18,3 ; σ0 каждого из четырёх слов.
    paddd oldest,xmm4            ; Прибавляем σ0 к W[i-16] отдельно в каждом DWORD.

    movdqa xmm4,later
    psrldq xmm4,4                ; Сдвигаем окно на одно слово тем же способом.
    movdqa xmm5,newest
    pslldq xmm5,12
    por xmm4,xmm5                ; XMM4 теперь содержит W[t-7..t-4].
    paddd oldest,xmm4            ; Три первых слагаемых формулы готовы.

    movdqa xmm5,newest
    psrldq xmm5,8                ; От младшего DWORD к старшему: W[t-2], W[t-1], 0, 0.
    SmallSigma xmm5,xmm4,nextWords,17,19,10
    paddd oldest,xmm5            ; σ1 завершает W[t] и W[t+1]. В старшие позиции прибавляются нули.
    movdqa xmm5,oldest
    pslldq xmm5,8                ; Теперь аргументы σ1: 0, 0, W[t], W[t+1].
    SmallSigma xmm5,xmm4,nextWords,17,19,10
    paddd oldest,xmm5            ; Завершаем W[t+2] и W[t+3], сохраняя младшие два слова.

    movq nextWords,rax
    movq xmm5,rcx
    punpcklqdq nextWords,xmm5    ; Собираем исходный nextWords из двух сохранённых половин.
ENDM

; Рабочие слова лежат парами (старшие:младшие 32 бита):
; R8 = b:a, R9 = d:c, R10 = f:e, R11 = h:g. W[t] находится в младшем DWORD XMM4.
; Раунд считает T1 = h + Σ1(e) + Ch(e,f,g) + K[t] + W[t]
; и T2 = Σ0(a) + Maj(a,b,c). Новые a = T1 + T2 и e = d + T1.
; Остальные слова переходят на соседние позиции. Все суммы считаются по модулю 2^32.
ShaRound MACRO roundIndex
    mov ecx,r10d                 ; ECX = e. Последовательные вращения дают углы 6, 11 и 25.
    ror ecx,6
    mov eax,ecx
    ror ecx,5
    xor eax,ecx
    ror ecx,14
    xor eax,ecx                  ; EAX = Σ1(e).

    mov rdx,r10
    shr rdx,32                   ; RDX = f, он ещё понадобится для нового g.
    mov ecx,edx
    xor ecx,r11d                 ; f XOR g показывает, в каких битах f и g различаются.
    and ecx,r10d                 ; Оставляем различия только там, где бит e равен единице.
    xor ecx,r11d                 ; Ch = g XOR (e AND (f XOR g)). Получаем f или g по битам e.
    add eax,ecx
    mov rcx,r11
    shr rcx,32                   ; Извлекаем старое h для T1.
    add eax,ecx
    movd ecx,xmm4
    add eax,DWORD PTR [roundConstants+roundIndex*4] ; Индекс K[t] известен ассемблеру при развёртке.
    add eax,ecx                  ; EAX = T1, его используем и для e, и для a.

    shl r11,32                   ; Старое g становится новым h.
    or r11,rdx                   ; Старое f становится новым g.
    mov rcx,r9
    shr rcx,32                   ; Берём старое d до изменения R9.
    add ecx,eax                  ; ECX = новое e. Запись в ECX обнуляет старшую половину RCX.
    shl r10,32                   ; Старое e становится новым f.
    or r10,rcx                   ; Вставляем новое e в младшую половину.

    mov ecx,r8d                  ; ECX = a. Суммарные углы вращения 2, 13 и 22 дают Σ0(a).
    ror ecx,2
    mov edx,ecx
    ror ecx,11
    xor edx,ecx
    ror ecx,9
    xor edx,ecx
    add eax,edx                  ; EAX = T1 + Σ0(a).

    mov rcx,r8
    shr rcx,32                   ; ECX = b.
    mov edx,r8d
    and edx,ecx                  ; EDX = a AND b.
    or ecx,r8d                   ; ECX = a OR b.
    and ecx,r9d                  ; ECX = c AND (a OR b).
    or ecx,edx                   ; Maj = (a AND b) OR (c AND (a OR b)).
    add eax,ecx                  ; EAX = T1 + T2, то есть новое a.

    mov rcx,r8
    shr rcx,32                   ; Сохраняем старое b перед изменением R8.
    shl r9,32                    ; Старое c становится новым d.
    or r9,rcx                    ; Старое b становится новым c.
    shl r8,32                    ; Старое a становится новым b.
    or r8,rax                    ; Вставляем новое a и получаем исходную раскладку для следующего раунда.
ENDM

Rounds4 MACRO words,first
    movdqa xmm4,words           ; Сдвигаем копию. Исходные четыре слова ещё нужны окну расписания.
    ShaRound (first)
    psrldq xmm4,4                ; Следующее W[t] оказывается в младшем DWORD для MOVD.
    ShaRound (first+1)
    psrldq xmm4,4
    ShaRound (first+2)
    psrldq xmm4,4
    ShaRound (first+3)
ENDM

; Экспериментальная сборка /DSHA256_USE_SHA_NI требует SHA, SSSE3, SSE4.1 и AVX.
; XMM1 и XMM2 хранят состояние ABEF и CDGH. XMM0 передаёт W + K в SHA256RNDS2.
; Окно расписания занимает XMM3–XMM5 и два 64-битных регистра общего назначения.
IFDEF SHA256_USE_SHA_NI
ShaNiRounds4 MACRO words,first
    IFDIF <words>,<xmm0>
        movdqa xmm0,words
    ENDIF
    paddd xmm0,XMMWORD PTR [roundConstants+first*4] ; Одновременно прибавляем четыре K[t] к четырём W[t].
    sha256rnds2 xmm2,xmm1,xmm0                      ; CDGH превращается в ABEF, прежнее ABEF — в CDGH.
    pshufd xmm0,xmm0,0eh                          ; Выставляем следующую пару сумм в младшие DWORD.
    sha256rnds2 xmm1,xmm2,xmm0                      ; После двух инструкций роли регистров снова исходные.
ENDM

ShaNiExpandRounds4 MACRO oldest,later,newest,parkLow,parkHigh,nextLow,nextHigh,first
    movq xmm0,parkLow
    pinsrq xmm0,parkHigh,1                          ; Восстанавливаем W[t-12..t-9] из пары GPR.
    sha256msg1 oldest,xmm0                          ; Складываем W[i-16] и σ0(W[i-15]).
    IF first NE 60
        movq nextLow,later
        pextrq nextHigh,later,1                     ; Следующая вторая группа переезжает в другую пару GPR.
    ENDIF
    vpalignr later,newest,later,4                    ; Берём W[t-7..t-4], сохраняя исходную группу в XMM0.
    paddd oldest,later
    sha256msg2 oldest,newest                        ; Добавляем σ1(W[i-2]) к четырём новым словам.
    IF first NE 60
        movdqa later,xmm0                           ; Прежняя вторая группа становится самой старой.
    ENDIF
    ShaNiRounds4 oldest,first
ENDM
ENDIF

; Имена обозначают пару слов без учёта их порядка внутри MMX.
; SHA-NI хранит пары в раскладке FE, BA, HG, DC, младшим DWORD вперёд.
IFDEF SHA256_USE_SHA_NI
stateAB TEXTEQU <mm5>
stateCD TEXTEQU <mm7>
stateEF TEXTEQU <mm4>
stateGH TEXTEQU <mm6>
ELSE
stateAB TEXTEQU <mm4>
stateCD TEXTEQU <mm5>
stateEF TEXTEQU <mm6>
stateGH TEXTEQU <mm7>
ENDIF

SwapStatePairHalves MACRO
    IFDEF SHA256_USE_SHA_NI
        pshufw mm4,mm4,4eh        ; Маска [2,3,0,1] меняет местами два DWORD в каждом MMX.
        pshufw mm5,mm5,4eh
        pshufw mm6,mm6,4eh
        pshufw mm7,mm7,4eh
    ENDIF
ENDM

LoadHashState MACRO context
    movq stateAB,QWORD PTR [context]
    movq stateCD,QWORD PTR [context+8]
    movq stateEF,QWORD PTR [context+16]
    movq stateGH,QWORD PTR [context+24]
    SwapStatePairHalves          ; Переводим состояние в раскладку SHA-NI один раз за вызов.
ENDM

LoadBlock MACRO address
    movdqu xmm0,XMMWORD PTR [address]
    movdqu xmm1,XMMWORD PTR [address+16]
    movdqu xmm2,XMMWORD PTR [address+32]
    movdqu xmm3,XMMWORD PTR [address+48]
ENDM

; Копируем от 1 до 63 байт из RDX в RCX. По длине в R8 выбираем загрузки
; с начала и конца диапазона. Они могут перекрываться между собой, но целиком
; лежат внутри буферов. Источник и назначение должны быть раздельными.
CopyTail MACRO
    LOCAL copy16,copy8,copy4,copy2,copy1,done
    cmp r8d,32
    jb copy16
    movdqu xmm0,XMMWORD PTR [rdx]
    movdqu xmm1,XMMWORD PTR [rdx+16]
    movdqu xmm2,XMMWORD PTR [rdx+r8-32]
    movdqu xmm3,XMMWORD PTR [rdx+r8-16]
    movdqu XMMWORD PTR [rcx],xmm0
    movdqu XMMWORD PTR [rcx+16],xmm1
    movdqu XMMWORD PTR [rcx+r8-32],xmm2
    movdqu XMMWORD PTR [rcx+r8-16],xmm3
    jmp done
copy16:
    cmp r8d,16
    jb copy8
    movdqu xmm0,XMMWORD PTR [rdx]
    movdqu xmm1,XMMWORD PTR [rdx+r8-16]
    movdqu XMMWORD PTR [rcx],xmm0
    movdqu XMMWORD PTR [rcx+r8-16],xmm1
    jmp done
copy8:
    cmp r8d,8
    jb copy4
    mov rax,[rdx]
    mov [rcx],rax
    mov rax,[rdx+r8-8]
    mov [rcx+r8-8],rax
    jmp done
copy4:
    cmp r8d,4
    jb copy2
    mov eax,[rdx]
    mov [rcx],eax
    mov eax,[rdx+r8-4]
    mov [rcx+r8-4],eax
    jmp done
copy2:
    cmp r8d,2
    jb copy1
    mov ax,[rdx]
    mov [rcx],ax
    mov ax,[rdx+r8-2]
    mov [rcx+r8-2],ax
    jmp done
copy1:
    mov al,[rdx]
    mov [rcx],al
done:
ENDM

.code
DllMain PROC
    mov eax,1                    ; Возвращаем TRUE загрузчику Windows.
    ret
DllMain ENDP

; RCX указывает на контекст из 104 байт. EAX: 0 — успех, 1 — NULL.
Sha256Init PROC
    test rcx,rcx
    jz InvalidInit
    movdqa xmm0,XMMWORD PTR [initialHash] ; Для констант гарантировано выравнивание на 16 байт.
    movdqa xmm1,XMMWORD PTR [initialHash+16]
    movdqu XMMWORD PTR [rcx],xmm0 ; Буфер вызывающего кода может быть невыровненным.
    movdqu XMMWORD PTR [rcx+16],xmm1
    mov QWORD PTR [rcx+CTX_TOTAL_BYTES],0 ; Хвост пуст. Его байты читаются только после записи через Update.
    xor eax,eax
    ret
InvalidInit:
    mov eax,1
    ret
Sha256Init ENDP

; RCX — контекст, RDX — выходной буфер на 32 байта. Финализация завершает
; текущую операцию. Для повторного использования контекста нужен Sha256Init.
Sha256Final PROC
    test rcx,rcx
    jz InvalidFinal
    test rdx,rdx
    jz InvalidFinal
    mov rax,[rcx+CTX_TOTAL_BYTES]
    mov r9,rax
    shr r9,PHASE_SHIFT           ; У допустимой длины биты 61–63 нулевые. Бит 63 означает завершение.
    jnz InvalidFinal

    bts QWORD PTR [rcx+CTX_TOTAL_BYTES],FINALIZED_BIT ; Ставим отметку только после проверки аргументов.
    mov r8d,eax
    and r8d,63                   ; Учитываем только данные, оставшиеся после последнего полного блока.
    movq mm1,r8
    movq mm2,rdx
    bts rax,PHASE_SHIFT          ; В MM3 остаётся исходная длина с добавленной фазой 1.
    movq mm3,rax
    LoadHashState rcx
    lea rcx,[rcx+CTX_TAIL]
    movq mm0,rcx
    jmp HandleTail               ; Переход в общее ядро. Возврат идёт прямо вызывающей стороне.
InvalidFinal:
    mov eax,1
    ret
Sha256Final ENDP

; RCX — контекст, RDX — фрагмент, R8 — длина фрагмента в байтах.
; Сначала достраиваем хвост прошлого вызова. Затем передаём целые блоки
; напрямую из входа, а остаток копируем в контекст.
;
; MM0 хранит указатель входа, MM1 — остаток байтов, MM2 — адрес контекста
; в Update или выходного буфера в Final. MM3 хранит общую длину и фазу в битах 61–62.
; MM4–MM7 хранят восемь слов состояния между блоками, по два DWORD на регистр.
; XMM0–XMM3 держат 16 слов блока или расписания. XMM4–XMM5 — рабочие векторы.
; Сжатие использует только регистры, которые Windows x64 ABI разрешает менять.
; Состояние читается перед первым блоком и записывается после последнего.
align 16
Sha256Update PROC
    test rcx,rcx
    jz InvalidUpdate
    mov r9,[rcx+CTX_TOTAL_BYTES]
    mov rax,r9
    shr rax,PHASE_SHIFT
    jnz InvalidUpdate
    test r8,r8
    jz UpdateDone                ; Пустой фрагмент допустим даже при NULL в RDX.
    test rdx,rdx
    jz InvalidUpdate
    mov r10,r9
    add r10,r8
    jc InvalidUpdate
    mov rax,r10
    shr rax,PHASE_SHIFT          ; Предельная длина SHA-256 меньше 2^64 бит, то есть 2^61 байт.
    jnz InvalidUpdate
    mov [rcx+CTX_TOTAL_BYTES],r10 ; Прибавляем длину фрагмента один раз за вызов.

    mov r11d,r9d
    and r11d,63                  ; Длина старого хвоста выводится из счётчика предыдущего вызова.
    jz NoOldTail
    mov eax,64
    sub eax,r11d                 ; Сколько новых байтов нужно, чтобы заполнить блок в контексте.
    cmp r8,rax
    jb BufferOnly

    lea r9,[rdx+rax]
    movq mm0,r9                  ; Новый вход начинается после байтов, дополняющих сохранённый хвост.
    sub r8,rax
    movq mm1,r8
    movq mm2,rcx
    movq mm3,r10
    mov r8d,eax
    lea rcx,[rcx+r11+CTX_TAIL]
    CopyTail
    movq rcx,mm2
    LoadHashState rcx
    LoadBlock rcx+CTX_TAIL        ; Единственный полный блок, собранный в контексте.
    jmp CompressBlock

NoOldTail:
    cmp r8,64
    jb BufferOnly
    movq mm0,rdx
    movq mm1,r8
    movq mm2,rcx
    movq mm3,r10                 ; Нули в фазе указывают, что это Update.
    LoadHashState rcx
    jmp NextBlock

BufferOnly:
    lea rcx,[rcx+r11+CTX_TAIL]    ; Целого блока пока нет. Дописываем вход после старого хвоста.
    CopyTail
UpdateDone:
    xor eax,eax
    ret
InvalidUpdate:
    mov eax,1
    ret

align 16
NextBlock:
    movq r8,mm1
    cmp r8,64
    jb HandleTail                ; Читаем векторами только при наличии всех 64 байт.
    movq rcx,mm0
    LoadBlock rcx
    add rcx,64                   ; Сразу готовим указатель для следующего блока.
    sub r8,64                    ; MM0 и MM1 переживают раунды сжатия, RCX и R8 будут рабочими.
    movq mm0,rcx
    movq mm1,r8

CompressBlock:
IFDEF SHA256_USE_SHA_NI
    pshufb xmm0,XMMWORD PTR [shaNiByteShuffle]
    pshufb xmm1,XMMWORD PTR [shaNiByteShuffle]
    pshufb xmm2,XMMWORD PTR [shaNiByteShuffle]
    pshufb xmm3,XMMWORD PTR [shaNiByteShuffle]
    movq r8,xmm1
    pextrq r9,xmm1,1             ; Храним W[4..7] в двух GPR, чтобы освободить XMM для состояния.
    movdqa xmm5,xmm3
    movdqa xmm4,xmm2
    movdqa xmm3,xmm0             ; Окно W[0..15]: XMM3, пара R8:R9, XMM4, XMM5.

    movq2dq xmm1,stateEF
    movq2dq xmm0,stateAB
    punpcklqdq xmm1,xmm0         ; XMM1 от младшего слова: f, e, b, a.
    movq2dq xmm2,stateGH
    movq2dq xmm0,stateCD
    punpcklqdq xmm2,xmm0         ; XMM2 от младшего слова: h, g, d, c.

    ShaNiRounds4 xmm3,0
    movq xmm0,r8
    pinsrq xmm0,r9,1
    ShaNiRounds4 xmm0,4
    ShaNiRounds4 xmm4,8
    ShaNiRounds4 xmm5,12

    roundBase = 16
    REPT 2                       ; Шесть шагов возвращают исходные роли трёх XMM и двух пар GPR.
        ShaNiExpandRounds4 xmm3,xmm4,xmm5,r8,r9,r10,r11,roundBase
        ShaNiExpandRounds4 xmm4,xmm5,xmm3,r10,r11,r8,r9,(roundBase+4)
        ShaNiExpandRounds4 xmm5,xmm3,xmm4,r8,r9,r10,r11,(roundBase+8)
        ShaNiExpandRounds4 xmm3,xmm4,xmm5,r10,r11,r8,r9,(roundBase+12)
        ShaNiExpandRounds4 xmm4,xmm5,xmm3,r8,r9,r10,r11,(roundBase+16)
        ShaNiExpandRounds4 xmm5,xmm3,xmm4,r10,r11,r8,r9,(roundBase+20)
        roundBase = roundBase + 24
    ENDM

    movq rax,mm0                 ; MM0 временно принимает пару слов для сложения с исходным состоянием.
    movdq2q mm0,xmm1
    paddd stateEF,mm0            ; Сначала прибавляем пары FE и HG из младших половин XMM.
    movdq2q mm0,xmm2
    paddd stateGH,mm0
    psrldq xmm1,8
    psrldq xmm2,8
    movdq2q mm0,xmm1
    paddd stateAB,mm0            ; Затем прибавляем пары BA и DC из старших половин.
    movdq2q mm0,xmm2
    paddd stateCD,mm0
    movq mm0,rax
ELSE
    SwapWordBytes xmm0           ; У обычных и финальных блоков здесь один и тот же байтовый формат.
    SwapWordBytes xmm1
    SwapWordBytes xmm2
    SwapWordBytes xmm3

    movq r8,mm4                  ; Раунды меняют копию состояния в R8–R11. MM4–MM7 понадобятся для сложения.
    movq r9,mm5
    movq r10,mm6
    movq r11,mm7
    Rounds4 xmm0,0              ; W[0..15] уже прочитаны из блока, по четыре слова в каждом XMM.
    Rounds4 xmm1,4
    Rounds4 xmm2,8
    Rounds4 xmm3,12

    roundBase = 16               ; Переменная ассемблера, в машинном коде счётчика раундов нет.
    REPT 3                       ; MASM разворачивает ещё 48 раундов тремя группами по 16.
        ExpandSchedule xmm0,xmm1,xmm2,xmm3 ; Перезаписываем самое старое звено окна и сразу используем новые W.
        Rounds4 xmm0,roundBase
        ExpandSchedule xmm1,xmm2,xmm3,xmm0 ; XMM0 теперь самый новый, а XMM1 — самый старый.
        Rounds4 xmm1,(roundBase+4)
        ExpandSchedule xmm2,xmm3,xmm0,xmm1
        Rounds4 xmm2,(roundBase+8)
        ExpandSchedule xmm3,xmm0,xmm1,xmm2
        Rounds4 xmm3,(roundBase+12)
        roundBase = roundBase + 16
    ENDM

    movq rax,mm0                 ; Временно держим указатель входа в RAX, чтобы использовать MM0 для сложения.
    movq mm0,r8                  ; В каждой паре лежат два результата сжатия.
    paddd mm4,mm0                ; Прибавляем каждое слово отдельно по модулю 2^32, без переноса между DWORD.
    movq mm0,r9
    paddd mm5,mm0
    movq mm0,r10
    paddd mm6,mm0
    movq mm0,r11
    paddd mm7,mm0
    movq mm0,rax                 ; Восстанавливаем указатель. MM4–MM7 уже содержат вход следующего блока.
ENDIF
    jmp NextBlock                ; Переход на следующий блок после всех 64 развёрнутых раундов.

HandleTail::
    movq rax,mm3
    shr rax,PHASE_SHIFT          ; 0 — промежуточный вызов, 1 — нужен padding, 2 — нужен блок длины, 3 — готово.
    test eax,eax
    jz WriteState
    cmp eax,2
    ja WriteDigest

    pxor xmm0,xmm0               ; Обнуляем будущий блок. PXOR сохраняет флаги последнего CMP.
    pxor xmm1,xmm1
    pxor xmm2,xmm2
    pxor xmm3,xmm3
    je LengthBlock               ; В фазе 2 блок целиком нулевой, кроме последних восьми байт.

    mov eax,3                    ; По умолчанию после этого блока финализация завершится.
    cmp r8d,56                   ; Длина занимает байты 56–63. При хвосте от 56 байт нужен ещё один блок.
    jb PaddingPhase
    dec eax                      ; Следующей будет фаза 2: отдельный блок для длины.
PaddingPhase:
    shl rax,PHASE_SHIFT          ; Готовим новую фазу для записи поверх старой.
    movq rdx,mm3
    btr rdx,PHASE_SHIFT          ; Очищаем старую фазу, сохраняя исходную длину в младших битах.
    btr rdx,PHASE_SHIFT+1
    or rdx,rax
    movq mm3,rdx
    movq rcx,mm0
    mov r11d,r8d
    shr r11d,4                   ; Число целых 16-байтовых фрагментов в хвосте, от 0 до 3.
    test r11d,r11d
    jz BuildPartialLane
    movdqu xmm0,XMMWORD PTR [rcx] ; Загружаем только целые фрагменты. Остальные XMM пока заполнены нулями.
    add rcx,16
    cmp r11d,1
    je BuildPartialLane
    movdqu xmm1,XMMWORD PTR [rcx]
    add rcx,16
    cmp r11d,2
    je BuildPartialLane
    movdqu xmm2,XMMWORD PTR [rcx]
    add rcx,16

BuildPartialLane:
    and r8d,15                   ; Осталось до 15 байт. Загрузка полного XMM вышла бы за конец входа.
    mov r9d,r8d
    and r9d,7                    ; Число байтов в неполном QWORD. Целый QWORD прочитаем отдельно.
    lea r10,[rcx+r8]              ; Указатель за последним байтом, читаем от него назад.
    mov edx,80h                  ; Маркер padding. В итоговом QWORD он будет сразу за данными.
    test r9d,r9d
    jz PartialWordReady          ; Если нечего добирать, младший байт QWORD уже содержит маркер.
ReadTailByte:
    movzx eax,BYTE PTR [r10-1]
    shl rdx,8                    ; Сдвигаем уже собранные байты, оставляя новую младшую позицию.
    or rdx,rax                   ; Чтение справа налево даёт исходный порядок байтов при упаковке в XMM.
    dec r10
    dec r9d
    jnz ReadTailByte
PartialWordReady:
    movq xmm4,rdx                ; Неполный QWORD с маркером и нулями переносим в XMM4.
    cmp r8d,8
    jb PlacePartialLane
    movq xmm5,QWORD PTR [rcx]     ; Если доступно 8 байт, они составят младшую половину фрагмента.
    punpcklqdq xmm5,xmm4         ; Старшую половину берём из неполного QWORD с маркером.
    movdqa xmm4,xmm5
PlacePartialLane:
    cmp r11d,1                   ; Число полных фрагментов задаёт место для частичного: XMM0, XMM1, XMM2 или XMM3.
    jb FirstLane
    je SecondLane
    cmp r11d,2
    je ThirdLane
    movdqa xmm3,xmm4
    jmp FinishPadding
FirstLane:
    movdqa xmm0,xmm4
    jmp FinishPadding
SecondLane:
    movdqa xmm1,xmm4
    jmp FinishPadding
ThirdLane:
    movdqa xmm2,xmm4
FinishPadding:
    movq rax,mm3
    shr rax,PHASE_SHIFT
    cmp eax,2
    je CompressBlock             ; Сжимаем первый блок padding. Длину запишем на следующем проходе.
    jmp InsertLength

LengthBlock:
    mov eax,3                    ; После сжатия блока длины следующий проход запишет результат.
    shl rax,PHASE_SHIFT
    movq rdx,mm3
    btr rdx,PHASE_SHIFT
    btr rdx,PHASE_SHIFT+1
    or rdx,rax
    movq mm3,rdx
InsertLength:
    movq rdx,mm3
    shl rdx,3                    ; Переводим байты в биты. Старшие три бита с фазой уходят при сдвиге.
    bswap rdx                    ; Длина в последних восьми байтах блока хранится в big-endian.
    movq xmm4,rdx
    punpcklqdq xmm3,xmm4         ; Оставляем байты 48–55, а в позиции 56–63 помещаем длину.
    jmp CompressBlock

WriteState:
    movq rcx,mm2
    SwapStatePairHalves          ; Возвращаем порядок DWORD, ожидаемый контекстом.
    movq QWORD PTR [rcx],stateAB  ; После всех полных блоков сохраняем рабочее состояние в контекст.
    movq QWORD PTR [rcx+8],stateCD
    movq QWORD PTR [rcx+16],stateEF
    movq QWORD PTR [rcx+24],stateGH
    movq r8,mm1
    test r8,r8
    jz ReturnFromCompression
    movq rdx,mm0
    add rcx,CTX_TAIL
    CopyTail                     ; Копируем только остаток после последнего полного блока.
    jmp ReturnFromCompression

WriteDigest:
    SwapStatePairHalves          ; Перед сериализацией восстанавливаем обычный порядок слов.
    movq2dq xmm0,stateAB
    movq2dq xmm1,stateCD
    punpcklqdq xmm0,xmm1         ; Собираем первые четыре слова хэша в XMM0.
    movq2dq xmm1,stateEF
    movq2dq xmm2,stateGH
    punpcklqdq xmm1,xmm2         ; Остальные четыре слова в XMM1.
    SwapWordBytes xmm0           ; Канонический SHA-256 хранит старший байт каждого слова первым.
    SwapWordBytes xmm1
    movq rcx,mm2
    movdqu XMMWORD PTR [rcx],xmm0
    movdqu XMMWORD PTR [rcx+16],xmm1

ReturnFromCompression:
    emms                         ; MMX делит регистры с x87. Помечаем слоты x87 пустыми перед возвратом.
    xor eax,eax
    ret
Sha256Update ENDP
END
