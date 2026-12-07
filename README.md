# SHA256

[Русский](#ru) · [English](#en) · [Build commands](#build-commands) · [Examples](#msvc-example)

## RU

SHA256 — потоковая библиотека SHA-256 для Windows x64, написанная на MASM. Она принимает данные произвольными фрагментами и выдаёт стандартный 32-байтовый дайджест. DLL не импортирует другие библиотеки. Контекст и буферы выделяет вызывающий код.

### Сборка

Установите **Visual Studio Build Tools** или **Visual Studio** с рабочей нагрузкой **Desktop development with C++** и Windows SDK. Откройте **x64 Native Tools Command Prompt for VS** и перейдите в корень репозитория. Все команды сборки и запуска в этом README предназначены для cmd.exe из этого терминала. [Документация Microsoft по MASM x64](https://learn.microsoft.com/ru-ru/cpp/assembler/masm/masm-for-x64-ml64-exe?view=msvc-170)

Если исходники ещё не скачаны, получите их с Gitea по SSH.

```cmd
git clone ssh://git@git.enso.pro:2222/StasEnso/SHA256.git
cd SHA256
```

Выберите одну из двух сборок. Команды для обеих приведены ниже. [Команды сборки](#build-commands)

| Сборка | Каталог | Требования при запуске |
|---|---|---|
| Программная | `build\software` | Windows x64 на процессоре x86-64 |
| SHA-NI | `build\sha-ni` | Windows x64 и поддержка SHA, SSSE3, SSE4.1 и AVX, включая поддержку AVX со стороны ОС |

Вариант выбирается при сборке. Приложение с SHA-NI нужно запускать на машине, отвечающей его требованиям. Для распространения на машины с неизвестными возможностями CPU используйте программную сборку. Обе DLL имеют одинаковое имя файла, заголовок и API. Берите `.lib` и `.dll` из каталога выбранной сборки.

### Подключение к C и C++

1. Положите `sha-256.h` в каталог заголовков приложения и добавьте `#include "sha-256.h"`. В C++ заголовок уже задаёт C-связывание.
2. Собирайте приложение для **x64**. Передайте `sha-256.lib` компоновщику. В Visual Studio пропишите каталог заголовка в **C/C++ → General → Additional Include Directories**, каталог `.lib` в **Linker → General → Additional Library Directories**, а имя `sha-256.lib` в **Linker → Input → Additional Dependencies**.
3. При развёртывании положите `sha-256.dll` рядом с исполняемым файлом приложения. `.lib` нужна при линковке, `.dll` при запуске.

Ниже есть программа для хэширования файла и пример подключения к существующей цели CMake. [Пример MSVC](#msvc-example) · [Пример CMake](#cmake-example)

При явной загрузке вызовите `LoadLibraryW` с полным путём к выбранной DLL и получите адреса `Sha256Init`, `Sha256Update` и `Sha256Final` через `GetProcAddress`. Используйте сигнатуры из заголовка и проверяйте результат загрузки и адреса всех функций. Сохраняйте модуль загруженным, пока используются эти адреса. Для вызова из C# готовый пример приведён ниже. [Загрузка DLL во время выполнения](https://learn.microsoft.com/en-us/windows/win32/dlls/using-run-time-dynamic-linking) · [Пример C#](#dotnet-example)

### Использование API

| Функция | Что передать |
|---|---|
| `Sha256Init(&context)` | Доступный для записи `Sha256Context`. Вызывайте перед первым сообщением и перед повторным использованием контекста. |
| `Sha256Update(&context, data, size)` | Указатель на минимум `size` доступных для чтения байтов и их число как `uint64_t`. Вызывайте столько раз, сколько нужно, в порядке следования фрагментов. При `size == 0` допустим `NULL`. |
| `Sha256Final(&context, digest)` | Контекст и доступный для записи буфер на `SHA256_DIGEST_SIZE` байт. Завершает сообщение и переводит контекст в состояние, из которого его можно использовать снова после `Sha256Init`. |

Все три функции возвращают `0` при успехе и `1` при ошибке аргументов или состояния. Проверяйте результат каждого вызова. Среди проверяемых ошибок есть нулевые указатели, превышение предела длины и попытка вызвать `Update` или `Final` после финализации. Вызывающая сторона обеспечивает действительность передаваемых буферов.

- Для хэша одного буфера вызовите `Init`, один `Update` и `Final`. Для пустого сообщения достаточно `Init` и `Final`.
- `Sha256Context` занимает 104 байта на Windows x64. Поля обслуживает библиотека. Храните контекст между вызовами и используйте отдельный контекст для каждого одновременно обрабатываемого сообщения.
- Входной буфер и выходной дайджест должны быть раздельны с контекстом. После возврата из `Update` входной буфер можно освободить или заполнить следующими данными. Фрагменты могут иметь любую длину. Суммарная длина сообщения должна быть меньше 2⁶¹ байт.
- `Final` пишет канонические 32 байта в порядке SHA-256. Для шестнадцатеричной строки выведите эти байты по порядку, по два знака на байт. При хэшировании текста обычно сначала нужно выбрать кодировку, например UTF-8. Хэш зависит от фактических байтов, включая переводы строк и BOM.

### Тесты и диагностика

Команды тестов приведены ниже. Для них нужны `dumpbin.exe` из MSVC и 64-битный компилятор C# из .NET Framework. Тесты проверяют известные векторы, потоковое разбиение, ошибки API и Windows x64 ABI. [Команды тестов](#test-commands)

- Если `ml64.exe` не найден, проверьте, что открыт терминал x64 Native Tools и установлен компонент C++.
- При `LNK2019` для `Sha256*` проверьте заголовок, путь к импортной библиотеке и наличие `sha-256.lib` в списке входных файлов компоновщика.
- Если Windows не находит DLL при запуске, проверьте папку **исполняемого файла** и архитектуру приложения. Для приложения x64 нужна DLL x64.
- Если сборка SHA-NI завершается с ошибкой недопустимой инструкции, используйте программную DLL или проверьте поддержку требуемых инструкций на целевой машине.
- `LNK4216` при сборке библиотеки относится к экспорту `DllMain`. При успешной линковке DLL и импортная библиотека создаются.

## EN

SHA256 is a streaming SHA-256 library for Windows x64, written in MASM. It accepts input in chunks of any length and returns the standard 32-byte digest. The DLL has no imports. The caller owns the context and buffers.

### Build

Install **Visual Studio Build Tools** or **Visual Studio** with the **Desktop development with C++** workload and a Windows SDK. Open the **x64 Native Tools Command Prompt for VS** and change to the repository root. Run all build and launch commands in this README from cmd.exe in that environment. [Microsoft MASM x64 documentation](https://learn.microsoft.com/en-us/cpp/assembler/masm/masm-for-x64-ml64-exe?view=msvc-170)

If you need to get the source first, clone it from Gitea over SSH.

```cmd
git clone ssh://git@git.enso.pro:2222/StasEnso/SHA256.git
cd SHA256
```

Choose one of the two builds. Commands for both are below. [Build commands](#build-commands)

| Build | Directory | Runtime requirements |
|---|---|---|
| Software | `build\software` | Windows x64 on an x86-64 CPU |
| SHA-NI | `build\sha-ni` | Windows x64 with SHA, SSSE3, SSE4.1, and AVX, including OS support for AVX |

The build determines which implementation runs. Run the SHA-NI variant on systems that meet its CPU requirements. Use the software build when deploying to systems with unknown CPU capabilities. Both DLLs have the same filename, header, and API. Take the `.lib` and `.dll` from the same build directory.

### Integrate with C and C++

1. Place `sha-256.h` in your application's include directory and add `#include "sha-256.h"`. The header already specifies C linkage for C++.
2. Build your application for **x64** and link it with `sha-256.lib`. In Visual Studio, set the header directory in **C/C++ → General → Additional Include Directories**, the library directory in **Linker → General → Additional Library Directories**, and `sha-256.lib` in **Linker → Input → Additional Dependencies**.
3. Deploy `sha-256.dll` beside the application executable. Link against the `.lib` at build time and ship the `.dll` for runtime.

The examples below show how to hash a file and how to consume the DLL from an existing CMake target. [MSVC example](#msvc-example) · [CMake example](#cmake-example)

For explicit loading, pass the full path of the selected DLL to `LoadLibraryW`. Use `GetProcAddress` to resolve `Sha256Init`, `Sha256Update`, and `Sha256Final` with the signatures from the header. Check the module handle and all three function pointers. Keep the module loaded while any of those pointers are in use. The C# example shows how to call the DLL through P/Invoke. [Run-time dynamic linking](https://learn.microsoft.com/en-us/windows/win32/dlls/using-run-time-dynamic-linking) · [C# example](#dotnet-example)

### Use the API

| Function | Arguments |
|---|---|
| `Sha256Init(&context)` | A writable `Sha256Context`. Call it before the first message and before reusing the context. |
| `Sha256Update(&context, data, size)` | A pointer to at least `size` readable bytes and their count as a `uint64_t`. Call it for each chunk in order. A `NULL` pointer is valid when `size == 0`. |
| `Sha256Final(&context, digest)` | The context and a writable `SHA256_DIGEST_SIZE`-byte buffer. Finishes the message. Call `Sha256Init` before reusing the context. |

All three functions return `0` on success and `1` for invalid arguments or state. Check every return value. Detected errors include null arguments, an oversized message, and calling `Update` or `Final` after finalization. The caller is responsible for providing valid buffers.

- To hash one buffer, call `Init`, one `Update`, and `Final`. To hash an empty message, call `Init` and `Final`.
- `Sha256Context` is 104 bytes on Windows x64. Let the library manage its fields. Keep it alive between calls and use a separate context for each message being processed.
- Input and digest buffers must be separate from the context. After `Update` returns, you can free or reuse the input buffer. Chunks can have any length. The total message size must be less than 2⁶¹ bytes.
- `Final` writes the 32 canonical SHA-256 bytes. For hexadecimal output, print these bytes in order, two digits per byte. Encode text explicitly, for example as UTF-8. Newlines and a BOM are part of the input if present.

### Tests and troubleshooting

The test commands below require MSVC's `dumpbin.exe` and the 64-bit C# compiler from .NET Framework. The suite checks known vectors, chunking, API errors, and the Windows x64 ABI. [Test commands](#test-commands)

- If `ml64.exe` is missing, check that the C++ workload is installed and use the x64 Native Tools prompt.
- If the linker reports `LNK2019` for a `Sha256*` symbol, check the header, library search path, and whether `sha-256.lib` is passed to the linker.
- If Windows cannot load the DLL, check the **executable's directory** and the application architecture. An x64 application requires the x64 DLL.
- If the SHA-NI build encounters an illegal instruction, use the software DLL or check the required CPU features on the target machine.
- `LNK4216` when building the library refers to the `DllMain` export. A successful link still produces the DLL and its import library.

## Build commands

### Software

```cmd
if not exist build\software mkdir build\software
ml64 /nologo /c /Cp /Fobuild\software\sha-256.obj sha-256.asm
link /nologo /DLL /ENTRY:DllMain /DEF:sha-256.def /OUT:build\software\sha-256.dll /IMPLIB:build\software\sha-256.lib build\software\sha-256.obj
```

### SHA-NI

```cmd
if not exist build\sha-ni mkdir build\sha-ni
ml64 /nologo /c /Cp /DSHA256_USE_SHA_NI /Fobuild\sha-ni\sha-256.obj sha-256.asm
link /nologo /DLL /ENTRY:DllMain /DEF:sha-256.def /OUT:build\sha-ni\sha-256.dll /IMPLIB:build\sha-ni\sha-256.lib build\sha-ni\sha-256.obj
```

## MSVC example

Сохраните пример как `sha256-file.c` в корне репозитория. Он читает файл в двоичном режиме и печатает дайджест. `wmain` принимает пути Windows с символами Unicode.

Save the example as `sha256-file.c` in the repository root. It opens the file in binary mode and prints the digest. `wmain` accepts Windows paths with Unicode characters.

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

int wmain(int argc, wchar_t **argv)
{
    FILE *file = NULL;
    uint8_t digest[SHA256_DIGEST_SIZE];

    if (argc != 2) {
        fputs("Usage: sha256-file.exe FILE\n", stderr);
        return 2;
    }
    if (_wfopen_s(&file, argv[1], L"rb") != 0) {
        fputs("Could not open the input file.\n", stderr);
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

Соберите пример после сборки DLL. Для проверки SHA-NI замените `build\software` на `build\sha-ni` в первой команде. Тестовый файл содержит ровно три байта `abc`.

Build the example after building the DLL. To test SHA-NI, replace `build\software` with `build\sha-ni` in the first command. The sample file contains exactly the three bytes `abc`.

```cmd
set "SHA_BUILD=build\software"
cl /nologo /W4 /O2 /TC /I. /Fo"%SHA_BUILD%\sha256-file.obj" /Fe"%SHA_BUILD%\sha256-file.exe" sha256-file.c /link "%SHA_BUILD%\sha-256.lib"
powershell -NoProfile -Command "[IO.File]::WriteAllBytes('build\abc.txt', [byte[]](97,98,99))"
"%SHA_BUILD%\sha256-file.exe" build\abc.txt
```

Ожидаемый результат / Expected output

```text
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
```

## CMake example

В проекте приложения сложите `sha-256.h`, `sha-256.lib` и `sha-256.dll` в `vendor/sha256`. Добавьте фрагмент после определения цели приложения в `CMakeLists.txt` и замените `myapp` на её имя. Он подключает заголовок и импортную библиотеку, затем копирует DLL к готовому приложению.

In your application project, place `sha-256.h`, `sha-256.lib`, and `sha-256.dll` in `vendor/sha256`. Add the snippet to `CMakeLists.txt` after the application target is defined and replace `myapp` with that target's name. It supplies the header and import library, then copies the DLL beside the built application.

```cmake
set(SHA256_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/vendor/sha256")
add_library(sha256_native SHARED IMPORTED)
set_target_properties(sha256_native PROPERTIES
    IMPORTED_IMPLIB "${SHA256_ROOT}/sha-256.lib"
    IMPORTED_LOCATION "${SHA256_ROOT}/sha-256.dll"
    INTERFACE_INCLUDE_DIRECTORIES "${SHA256_ROOT}"
)
target_link_libraries(myapp PRIVATE sha256_native)
add_custom_command(TARGET myapp POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "$<TARGET_FILE:sha256_native>" "$<TARGET_FILE_DIR:myapp>"
    VERBATIM
)
```

В каталоге приложения настройте x64-сборку с генератором Visual Studio. Пример для Visual Studio 2022.

Configure an x64 build in the application directory with the Visual Studio generator. The example uses Visual Studio 2022.

```cmd
cmake -S . -B build-app -G "Visual Studio 17 2022" -A x64
cmake --build build-app --config Release
```

## Dotnet example

Для примера нужен .NET 8 SDK. Создайте консольное приложение из корня репозитория. Сохраните следующий код в `build\Sha256Client\Program.cs`. Контекст передаётся как буфер на 104 байта, а `ulong` соответствует параметру `uint64_t` в заголовке.

This example requires the .NET 8 SDK. Create a console project from the repository root and save the code below as `build\Sha256Client\Program.cs`. The context is a 104-byte buffer and `ulong` matches `uint64_t` in the native header.

```cmd
dotnet new console --name Sha256Client --output build\Sha256Client --framework net8.0
```

```csharp
using System;
using System.Runtime.InteropServices;
using System.Text;

internal static class Program
{
    private const string Library = "sha-256.dll";

    [DllImport(Library, ExactSpelling = true)]
    private static extern int Sha256Init([In, Out] byte[] context);

    [DllImport(Library, ExactSpelling = true)]
    private static extern int Sha256Update([In, Out] byte[] context, [In] byte[] data, ulong size);

    [DllImport(Library, ExactSpelling = true)]
    private static extern int Sha256Final([In, Out] byte[] context, [Out] byte[] digest);

    private static void Main()
    {
        byte[] context = new byte[104];
        byte[] data = Encoding.UTF8.GetBytes("abc");
        byte[] digest = new byte[32];

        if (Sha256Init(context) != 0 ||
            Sha256Update(context, data, (ulong)data.Length) != 0 ||
            Sha256Final(context, digest) != 0)
        {
            throw new InvalidOperationException("SHA-256 failed.");
        }

        Console.WriteLine(Convert.ToHexString(digest).ToLowerInvariant());
    }
}
```

Соберите приложение для Windows x64 и скопируйте DLL рядом с exe. Результат совпадает с дайджестом `abc` из примера MSVC. Для SHA-NI скопируйте DLL из `build\sha-ni`.

Build the application for Windows x64 and copy the DLL beside the executable. The output matches the `abc` digest from the MSVC example. To use SHA-NI, copy the DLL from `build\sha-ni`.

```cmd
dotnet build build\Sha256Client\Sha256Client.csproj -c Release -r win-x64 --self-contained false --output build\csharp
copy /Y build\software\sha-256.dll build\csharp\
build\csharp\Sha256Client.exe
```

## Test commands

Сначала запустите программные тесты. Вторую команду запускайте на процессоре и ОС, поддерживающих SHA-NI сборку.

Run the software tests first. Run the second command on a CPU and OS that support the SHA-NI build.

```cmd
tests\run.cmd
tests\run.cmd sha-ni
```
