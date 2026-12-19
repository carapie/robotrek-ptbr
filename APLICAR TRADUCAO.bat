@echo off
rem Aplica a traducao PT-BR na ROM original do Robotrek (USA).
rem Uso: de dois cliques, ou arraste a ROM original para cima deste arquivo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ferramenta\aplicar.ps1" "%~1"
echo.
pause
