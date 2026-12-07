@echo off
call "%~dp0..\windows\tests\run.cmd" %*
exit /b %errorlevel%
