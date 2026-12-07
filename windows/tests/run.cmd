@echo off
setlocal
pushd "%~dp0.." || exit /b 1

set "SHA_TEST_DEFINE="
set "SHA_TEST_MODE=software"
if /i "%~1"=="sha-ni" (
    set "SHA_TEST_DEFINE=/DSHA256_USE_SHA_NI"
    set "SHA_TEST_MODE=sha-ni"
)
set "SHA_TEST_DIR=%TEMP%\sha256-tests-%SHA_TEST_MODE%-%RANDOM%-%RANDOM%"
mkdir "%SHA_TEST_DIR%" || goto :failed

ml64.exe /nologo /c /Cp %SHA_TEST_DEFINE% /Fo"%SHA_TEST_DIR%\sha-256.obj" sha-256.asm || goto :failed
dumpbin.exe /nologo /disasm "%SHA_TEST_DIR%\sha-256.obj" > "%SHA_TEST_DIR%\disassembly.txt" || goto :failed
if /i "%SHA_TEST_MODE%"=="sha-ni" (
    findstr /r /i /c:"\<sha256rnds2\>" "%SHA_TEST_DIR%\disassembly.txt" >nul || goto :failed
    findstr /r /i /c:"\<vpalignr\>" "%SHA_TEST_DIR%\disassembly.txt" >nul || goto :failed
)
findstr /r /i /c:"\<push\>" /c:"\<pop\>" /c:"\<call\>" /c:"\<enter\>" /c:"\<leave\>" "%SHA_TEST_DIR%\disassembly.txt" >nul && goto :stack_used
findstr /r /i /c:"\<rsp\>" /c:"\<esp\>" "%SHA_TEST_DIR%\disassembly.txt" >nul && goto :stack_used
ml64.exe /nologo /c /Cp /Fo"%SHA_TEST_DIR%\abi.obj" tests\abi.asm || goto :failed
link.exe /nologo /DLL /ENTRY:DllMain /DEF:sha-256.def /EXPORT:ProbeAbi /OUT:"%SHA_TEST_DIR%\sha-256.dll" "%SHA_TEST_DIR%\sha-256.obj" "%SHA_TEST_DIR%\abi.obj" || goto :failed
"%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /platform:x64 /out:"%SHA_TEST_DIR%\tests.exe" tests\Sha256Tests.cs || goto :failed
"%SHA_TEST_DIR%\tests.exe" "..\tests\sha256-vectors.txt" || goto :failed

del "%SHA_TEST_DIR%\sha-256.obj" "%SHA_TEST_DIR%\abi.obj" "%SHA_TEST_DIR%\sha-256.dll" "%SHA_TEST_DIR%\sha-256.exp" "%SHA_TEST_DIR%\sha-256.lib" "%SHA_TEST_DIR%\tests.exe" "%SHA_TEST_DIR%\disassembly.txt"
rd "%SHA_TEST_DIR%"
popd
exit /b 0

:stack_used
echo Unexpected stack access in production code.

:failed
echo Test build directory "%SHA_TEST_DIR%"
popd
exit /b 1
