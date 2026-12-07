# SHA256

[Русский](#ru) · [English](#en) · [Windows](windows/README.md) · [Linux](linux/README.md)

## RU

Потоковая библиотека SHA-256 для Windows и Linux на x86-64. Обе реализации используют общий заголовок [sha-256.h](sha-256.h) и одинаковый C API. Для каждой платформы есть программная сборка и сборка с SHA-NI.

| Платформа | Исходники | Результат |
|---|---|---|
| Windows x64 | `windows/`, MASM и Windows x64 ABI | `sha-256.dll` и импортная библиотека `sha-256.lib` |
| Linux x86-64 | `linux/`, NASM и System V AMD64 ABI | `libsha256.so` |

На **Linux** установите NASM, GNU Make и binutils. Для тестов нужен Python 3.9 или новее. Из корня репозитория запустите следующие команды.

```sh
make
make test
```

Программная библиотека появится в `linux/build/software/libsha256.so`. Для машины с поддержкой SHA, SSSE3, SSE4.1 и AVX выполните `make sha-ni` и `make test-sha-ni`. Результат будет в `linux/build/sha-ni/libsha256.so`. [Подключение к приложению на Linux](linux/README.md#ru)

На **Windows** используйте x64 Native Tools Command Prompt из Visual Studio или Visual Studio Build Tools. Команды сборки DLL приведены в инструкции для Windows. Из корня репозитория тесты запускаются через `tests\run.cmd`, а на машине с нужными инструкциями можно проверить SHA-NI через `tests\run.cmd sha-ni`. [Сборка и подключение на Windows](windows/README.md#ru)

### Использование API

1. Создайте `Sha256Context` и вызовите `Sha256Init(&context)`.
2. Передавайте фрагменты по порядку через `Sha256Update(&context, data, size)`. При нулевой длине входной указатель может быть `NULL`.
3. Вызовите `Sha256Final(&context, digest)` с выходным буфером на `SHA256_DIGEST_SIZE` байт. Для нового сообщения инициализируйте контекст заново.

Каждая функция возвращает `0` при успехе и `1` при неверных аргументах или состоянии. Контекст занимает 104 байта на обеих платформах. Выделяйте отдельный контекст для каждого одновременно обрабатываемого сообщения и держите входной и выходной буферы раздельно с ним. После возврата из `Update` входной буфер можно переиспользовать. Суммарная длина сообщения должна быть меньше 2⁶¹ байт.

Для пустого сообщения достаточно `Init` и `Final`. Чтобы получить шестнадцатеричную строку, выведите 32 байта результата по порядку, по два знака на байт. Обе платформы читают одни и те же известные векторы из [tests/sha256-vectors.txt](tests/sha256-vectors.txt) и отдельно проверяют свой ABI.

## EN

A streaming SHA-256 library for Windows and Linux on x86-64. Both implementations share the [sha-256.h](sha-256.h) header and the same C API. Each platform has a software build and a SHA-NI build.

| Platform | Sources | Output |
|---|---|---|
| Windows x64 | `windows/`, MASM and the Windows x64 ABI | `sha-256.dll` and the `sha-256.lib` import library |
| Linux x86-64 | `linux/`, NASM and the System V AMD64 ABI | `libsha256.so` |

On **Linux**, install NASM, GNU Make, and binutils. The tests also need Python 3.9 or later. Run these commands from the repository root.

```sh
make
make test
```

The software build produces `linux/build/software/libsha256.so`. On a system with SHA, SSSE3, SSE4.1, and AVX support, run `make sha-ni` and `make test-sha-ni`. This produces `linux/build/sha-ni/libsha256.so`. [Linux integration guide](linux/README.md#en)

On **Windows**, use the x64 Native Tools Command Prompt from Visual Studio or Visual Studio Build Tools. The Windows guide contains the DLL build commands. Run `tests\run.cmd` from the repository root to test the software build, or `tests\run.cmd sha-ni` on a compatible system. [Windows build and integration guide](windows/README.md#en)

### Use the API

1. Allocate a `Sha256Context` and call `Sha256Init(&context)`.
2. Pass chunks in order to `Sha256Update(&context, data, size)`. The input pointer may be `NULL` when the length is zero.
3. Call `Sha256Final(&context, digest)` with a writable `SHA256_DIGEST_SIZE`-byte buffer. Call `Init` again before starting a new message.

Each function returns `0` on success and `1` for invalid arguments or state. The context occupies 104 bytes on both platforms. Use a separate context for each message being processed, and keep it separate from the input and digest buffers. You can reuse the input buffer after `Update` returns. The total message size must be less than 2⁶¹ bytes.

Call `Init` and `Final` to hash an empty message. For hexadecimal output, print the 32 digest bytes in order, two digits per byte. Both platforms read the same known vectors from [tests/sha256-vectors.txt](tests/sha256-vectors.txt) and run their own ABI checks.
