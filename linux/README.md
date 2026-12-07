# SHA256 for Linux x86-64

[Русский](#ru) · [English](#en) · [C example](#c-example) · [CMake example](#cmake-example) · [Python example](#python-example)

## RU

Потоковая библиотека SHA-256 для Linux x86-64. Ядро написано на NASM и использует System V AMD64 ABI. Заголовок `sha-256.h` и функции `Sha256Init`, `Sha256Update` и `Sha256Final` совпадают с Windows-версией на уровне C API. Компоновщик создаёт ELF-библиотеку `libsha256.so` без динамических зависимостей.

### Сборка

Для сборки нужны NASM, GNU Make и компоновщик GNU `ld` из binutils. Для тестов нужен Python 3.9 или новее. Для компиляции примеров на C и C++ установите компилятор и заголовки стандартной библиотеки. Пример для Debian и Ubuntu.

```sh
sudo apt install nasm binutils make python3 build-essential
```

Выполните из корня репозитория.

| Команда | Результат | Требования при запуске |
|---|---|---|
| `make` | `linux/build/software/libsha256.so` | Linux x86-64 |
| `make sha-ni` | `linux/build/sha-ni/libsha256.so` | Linux x86-64, SHA, SSSE3, SSE4.1 и AVX, включая поддержку AVX со стороны ОС |

Вариант выбирается при сборке. На целевой машине флаги процессора можно посмотреть командой `grep -m1 '^flags' /proc/cpuinfo`. Для сборки SHA-NI нужны `sha_ni`, `ssse3`, `sse4_1` и `avx`. Для распространения на машины с неизвестным набором инструкций используйте программную библиотеку. Оба варианта имеют одинаковый API и имя `libsha256.so`.

### Подключение к приложению

1. Добавьте `sha-256.h` в пути поиска заголовков и подключите его через `#include "sha-256.h"`. В C++ заголовок объявляет функции с C-связыванием.
2. Передайте каталог выбранной сборки компоновщику через `-L`, а после входных файлов укажите `-lsha256`.
3. Разместите `libsha256.so` в каталоге, который ищет загрузчик. Пример ниже размещает её рядом с программой и устанавливает путь поиска `$ORIGIN`. При загрузке через `dlopen` можно указать полный путь к библиотеке и получить три функции через `dlsym`.

[Пример на C](#c-example) · [Подключение в CMake](#cmake-example) · [Вызов из Python](#python-example)

### Использование API

Правила передачи фрагментов, управления контекстом и обработки результата описаны в общей документации. [Контракт C API](../README.md#ru)

### Тесты

`make test` проверяет программную сборку. `make test-sha-ni` запускает ту же проверку на машине, отвечающей требованиям SHA-NI. Тесты сверяют хэши с `hashlib`, проверяют аргументы и System V ABI и проверяют ELF-файл на лишние экспорты, зависимости и обращения к стеку из кода библиотеки.

Обе команды создают тестовую библиотеку `libsha256-abi.so` рядом с `libsha256.so` выбранной сборки. Её обёртка `ProbeAbi` вызывает функции SHA-256 и сверяет сохраняемые регистры и состояние процессора. Для подключения приложения используйте `sha-256.h` и `libsha256.so`.

## EN

A streaming SHA-256 library for Linux x86-64. The NASM core uses the System V AMD64 ABI. The public header and the `Sha256Init`, `Sha256Update`, and `Sha256Final` C API match the Windows version. The linker produces `libsha256.so` as an ELF shared library with no dynamic dependencies.

### Build

Install NASM, GNU Make, and GNU `ld` from binutils. The test suite also needs Python 3.9 or later. Building the C and C++ examples requires a compiler and the standard library headers. On Debian or Ubuntu, install them as follows.

```sh
sudo apt install nasm binutils make python3 build-essential
```

Run these commands from the repository root.

| Command | Output | Runtime requirements |
|---|---|---|
| `make` | `linux/build/software/libsha256.so` | Linux x86-64 |
| `make sha-ni` | `linux/build/sha-ni/libsha256.so` | Linux x86-64 with SHA, SSSE3, SSE4.1, and AVX, including OS support for AVX |

Select the implementation at build time. Run `grep -m1 '^flags' /proc/cpuinfo` on the target machine to check for `sha_ni`, `ssse3`, `sse4_1`, and `avx`. Use the software build when deploying to systems with unknown CPU capabilities. Both builds expose the same API and use the same filename.

### Integrate with an application

1. Add `sha-256.h` to the include path and include it with `#include "sha-256.h"`. The header declares C linkage for C++.
2. Pass the selected build directory to the linker with `-L` and put `-lsha256` after your input files.
3. Put `libsha256.so` in a directory searched by the dynamic loader. The example below places the library beside the executable and sets `$ORIGIN` as its search path. For explicit loading, pass the full library path to `dlopen` and resolve the three functions with `dlsym`.

[C example](#c-example) · [CMake integration](#cmake-example) · [Python example](#python-example)

### Use the API

The shared documentation covers chunking, context ownership, and digest encoding. [C API contract](../README.md#en)

### Tests

`make test` checks the software build. `make test-sha-ni` runs the same checks on a system that supports the SHA-NI build. Both verify digests against `hashlib`, exercise argument checks and the System V ABI, and inspect the ELF library for extra exports, dependencies, and stack accesses.

Both commands build the test library `libsha256-abi.so` beside the selected `libsha256.so`. Its `ProbeAbi` wrapper calls the SHA-256 functions and checks callee-saved registers and processor state. Use `sha-256.h` and `libsha256.so` in your application.

## C example

Сохраните как `sha256-file.c` в корне репозитория. Программа читает файл порциями и печатает дайджест.

Save as `sha256-file.c` in the repository root. The program reads a file in chunks and prints its digest.

```c
#include <stdio.h>
#include "sha-256.h"

static int hash_file(FILE *file, uint8_t digest[SHA256_DIGEST_SIZE])
{
    Sha256Context context;
    uint8_t buffer[64 * 1024];

    if (Sha256Init(&context) != 0)
        return 1;

    for (;;) {
        size_t count = fread(buffer, 1, sizeof buffer, file);
        if (count != 0 && Sha256Update(&context, buffer, (uint64_t)count) != 0)
            return 1;
        if (count < sizeof buffer) {
            if (ferror(file))
                return 1;
            break;
        }
    }

    return Sha256Final(&context, digest);
}

int main(int argc, char **argv)
{
    FILE *file;
    uint8_t digest[SHA256_DIGEST_SIZE];

    if (argc != 2) {
        fputs("Usage: sha256-file FILE\n", stderr);
        return 2;
    }
    file = fopen(argv[1], "rb");
    if (file == NULL) {
        perror(argv[1]);
        return 2;
    }

    int result = hash_file(file, digest);
    if (fclose(file) != 0 || result != 0) {
        fputs("Could not hash the input file.\n", stderr);
        return 1;
    }

    for (size_t i = 0; i < sizeof digest; ++i)
        printf("%02x", (unsigned)digest[i]);
    putchar('\n');
    return 0;
}
```

После `make` выполните команды ниже. После `make sha-ni` можно заменить `linux/build/software` на `linux/build/sha-ni` в первой команде.

Run these commands after `make`. After `make sha-ni`, you can select the accelerated build by replacing `linux/build/software` with `linux/build/sha-ni` in the first command.

```sh
sha_build=linux/build/software
cc -std=c11 -O2 -Wall -Wextra -I. sha256-file.c \
    -L"$sha_build" -Wl,-rpath,'$ORIGIN' -lsha256 -o "$sha_build/sha256-file"
printf '%s' abc > linux/build/abc.txt
"$sha_build/sha256-file" linux/build/abc.txt
```

Ожидаемый результат / Expected output

```text
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
```

## CMake example

Положите `sha-256.h` и выбранную `libsha256.so` в `vendor/sha256` в проекте приложения. Добавьте фрагмент после определения цели приложения и замените `myapp` на её имя. Библиотека будет скопирована к программе, а путь `$ORIGIN` позволит загрузчику найти её рядом с исполняемым файлом.

Place `sha-256.h` and the selected `libsha256.so` in your application's `vendor/sha256` directory. Add the snippet after the application target is defined and replace `myapp` with its name. The shared library is copied beside the executable, where the loader can find it through `$ORIGIN`.

```cmake
set(SHA256_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/vendor/sha256")
add_library(sha256_native SHARED IMPORTED)
set_target_properties(sha256_native PROPERTIES
    IMPORTED_LOCATION "${SHA256_ROOT}/libsha256.so"
    INTERFACE_INCLUDE_DIRECTORIES "${SHA256_ROOT}"
)
target_link_libraries(myapp PRIVATE sha256_native)
set_target_properties(myapp PROPERTIES BUILD_WITH_INSTALL_RPATH TRUE INSTALL_RPATH "$ORIGIN")
add_custom_command(TARGET myapp POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "$<TARGET_FILE:sha256_native>" "$<TARGET_FILE_DIR:myapp>"
    VERBATIM
)
```

## Python example

Пример загружает библиотеку напрямую. Для SHA-NI замените `linux/build/software` на `linux/build/sha-ni`.

This example loads the shared library directly. Replace `linux/build/software` with `linux/build/sha-ni` to select SHA-NI.

```python
import ctypes as C
from pathlib import Path

lib = C.CDLL(str(Path("linux/build/software/libsha256.so").resolve()))

Context = C.c_uint64 * 13  # 104 bytes with 8-byte alignment
Digest = C.c_uint8 * 32

lib.Sha256Init.argtypes = [C.POINTER(Context)]
lib.Sha256Update.argtypes = [C.POINTER(Context), C.c_void_p, C.c_uint64]
lib.Sha256Final.argtypes = [C.POINTER(Context), C.POINTER(C.c_uint8)]

context = Context()
data = C.create_string_buffer(b"abc")
digest = Digest()
if (lib.Sha256Init(context) or lib.Sha256Update(context, data, 3)
        or lib.Sha256Final(context, digest)):
    raise RuntimeError("SHA-256 failed")

print(bytes(digest).hex())
```
