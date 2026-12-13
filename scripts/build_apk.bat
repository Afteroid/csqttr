@echo off
py -3 "%~dp0..\build.py" android --variant release %*
exit /b %errorlevel%
