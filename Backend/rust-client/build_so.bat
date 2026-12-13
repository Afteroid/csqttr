@echo off
py -3 "%~dp0..\..\build.py" android-core %*
exit /b %errorlevel%
