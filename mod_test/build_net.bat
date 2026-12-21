@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
cd /d "H:\Planete zoo 2\mod_test"
cl /nologo /O2 /LD /D_CRT_SECURE_NO_WARNINGS src\mpznet.c /Fe:mpznet1.dll /Fo:src\mpznet.obj
