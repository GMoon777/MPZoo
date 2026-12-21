@echo off
rem Builds the native library. Usage: build_mpzoo.bat [output name without extension, default mpzoo]
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
cd /d "%~dp0"
set OUT=%1
if "%OUT%"=="" set OUT=mpzoo
cl /nologo /O2 /LD /W3 /D_CRT_SECURE_NO_WARNINGS src\mpzoo.c /Fe:%OUT%.dll /Fo:src\mpzoo.obj
