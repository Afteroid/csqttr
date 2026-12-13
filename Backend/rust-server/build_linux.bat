@echo off
py -3 "%~dp0..\..\build.py" server-cores %*
exit /b %errorlevel%
