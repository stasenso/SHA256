EXTERN __imp_MessageBoxW:QWORD
includelib includes\user32.lib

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

appName  WORD 0044h,004ch,004ch,0020h,0053h,006bh,0065h,006ch,0065h,0074h,006fh,006eh,0000h
helloMsg WORD 0412h,044bh,0437h,0432h,0430h,043dh,0430h,0020h,0444h,0443h,043dh,043ah,0446h,0438h,044fh,0020h,0054h,0065h,0073h,0074h,0048h,0065h,006ch,006ch,006fh,0000h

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
.code
DllMain PROC
    mov eax,1                    ; Возвращаем TRUE загрузчику Windows.
    ret
DllMain ENDP

TestHello PROC
    xor ecx,ecx                  ; HWND = NULL, окно без владельца.
    lea rdx,helloMsg              ; Адрес текста в UTF-16.
    lea r8,appName                ; Заголовок окна.
    mov r9d,10h                  ; MB_ICONERROR, кнопка OK имеет флаг 0.
    jmp QWORD PTR [__imp_MessageBoxW] ; Хвостовой вызов использует стек вызывающего кода и возвращается прямо в него.
TestHello ENDP

; RCX указывает на буфер из восьми DWORD в порядке байтов x86-64.
Sha256Init PROC
    movdqa xmm0,XMMWORD PTR [initialHash] ; Для констант гарантировано выравнивание на 16 байт.
    movdqa xmm1,XMMWORD PTR [initialHash+16]
    movdqu XMMWORD PTR [rcx],xmm0 ; Буфер вызывающего кода может быть невыровненным.
    movdqu XMMWORD PTR [rcx+16],xmm1
    xor eax,eax
    ret
Sha256Init ENDP

; RCX — вход. RDX — полная длина сообщения в байтах. R8 — длина этого сегмента.
; R9 — буфер из восьми DWORD в порядке байтов x86-64. Нулевой буфер запускает
; новое сообщение. Пятый аргумент равен 1 для последнего сегмента и 0 для остальных.
; Промежуточный сегмент содержит целые блоки. Финальный может быть пустым.
; EAX на выходе: 0 — успех, 1 — неверные аргументы.
;
; MM0 хранит указатель входа, MM1 — остаток байтов сегмента, MM2 — адрес буфера.
; MM3 хранит полную длину и фазу финализации в старших битах 61–62.
; MM4–MM7 хранят восемь слов состояния между блоками, по два DWORD на регистр.
; XMM0–XMM3 держат 16 слов блока или расписания. XMM4–XMM5 — рабочие векторы.
; Сжатие использует только регистры, которые Windows x64 ABI разрешает менять.
; Буфер состояния читается при входе и записывается один раз на выходе.
; Padding собирается прямо в XMM0–XMM3.
align 16
Sha256 PROC
    mov r10,[rsp+40]             ; Пятый аргумент после адреса возврата и 32 байт shadow space.
    test r9,r9                   ; Буфер состояния обязателен.
    jz InvalidArguments
    cmp r8,rdx                   ; Сегмент не может быть длиннее сообщения.
    ja InvalidArguments
    mov rax,rdx
    shr rax,61                   ; У SHA-256 длина в битах меньше 2^64, значит длина в байтах меньше 2^61.
    jnz InvalidArguments
    cmp r10,1
    ja InvalidArguments
    test r8,r8
    jz SetUpState                ; Для пустого сегмента адрес входа может быть NULL.
    test rcx,rcx
    jz InvalidArguments
    test r10,r10
    jnz SetUpState               ; Финальный сегмент может содержать неполный блок.
    test r8b,63                  ; Младшие шесть бит равны нулю у длины, кратной 64.
    jnz InvalidArguments

SetUpState:
    shl r10,61                   ; Флаг последнего сегмента становится фазой 0 или 1 в MM3.
    or rdx,r10                   ; Биты длины и фазы не пересекаются.
    movq mm0,rcx
    movq mm1,r8
    movq mm2,r9
    movq mm3,rdx

    mov r8,[r9]                  ; Читаем восемь DWORD как четыре пары.
    mov rax,[r9+8]
    mov rdx,[r9+16]
    mov rcx,[r9+24]
    mov r9,r8                    ; Адрес выхода уже в MM2, поэтому R9 можно использовать для проверки.
    or r9,rax
    or r9,rdx
    or r9,rcx
    jnz SetChainingState         ; Полностью нулевой буфер узнаём по OR всех четырёх пар.
    mov r8,QWORD PTR [initialHash] ; Подставляем начальное состояние для нового сообщения.
    mov rax,QWORD PTR [initialHash+8]
    mov rdx,QWORD PTR [initialHash+16]
    mov rcx,QWORD PTR [initialHash+24]
SetChainingState:
    movq mm4,r8
    movq mm5,rax
    movq mm6,rdx
    movq mm7,rcx

align 16
NextBlock:
    movq r8,mm1
    cmp r8,64
    jb HandleTail                ; Читаем векторами только при наличии всех 64 байт.
    movq rcx,mm0
    movdqu xmm0,XMMWORD PTR [rcx]
    movdqu xmm1,XMMWORD PTR [rcx+16]
    movdqu xmm2,XMMWORD PTR [rcx+32]
    movdqu xmm3,XMMWORD PTR [rcx+48]
    add rcx,64                   ; Сразу готовим указатель для следующего блока.
    sub r8,64                    ; MM0 и MM1 переживают раунды сжатия, RCX и R8 будут рабочими.
    movq mm0,rcx
    movq mm1,r8

CompressBlock:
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
    jmp NextBlock                ; Переход на следующий блок после всех 64 развёрнутых раундов.

HandleTail:
    movq rax,mm3
    shr rax,61                   ; 0 — промежуточный вызов, 1 — нужен padding, 2 — нужен блок длины, 3 — готово.
    test eax,eax
    jz WriteState                ; Промежуточный вызов завершает обработку на границе блока.
    cmp eax,2
    ja WriteState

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
    shl rax,61                   ; Готовим новую фазу для записи поверх старой.
    movq rdx,mm3
    btr rdx,61                   ; Очищаем старую фазу, сохраняя исходную длину в младших битах.
    btr rdx,62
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
    shr rax,61
    cmp eax,2
    je CompressBlock             ; Сжимаем первый блок padding. Длину запишем на следующем проходе.
    jmp InsertLength

LengthBlock:
    mov eax,3                    ; После сжатия блока длины следующий проход запишет результат.
    shl rax,61
    movq rdx,mm3
    btr rdx,61
    btr rdx,62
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
    movq r9,mm2
    movq QWORD PTR [r9],mm4       ; Выгружаем пары DWORD в порядке байтов x86-64, младшим байтом вперёд.
    movq QWORD PTR [r9+8],mm5
    movq QWORD PTR [r9+16],mm6
    movq QWORD PTR [r9+24],mm7
    emms                         ; MMX делит регистры с x87. Помечаем слоты x87 пустыми перед возвратом.
    xor eax,eax
    ret

InvalidArguments:
    mov eax,1                    ; Сюда попадаем до первого использования MMX и до записи в буфер.
    ret
Sha256 ENDP
END
