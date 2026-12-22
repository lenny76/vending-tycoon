@echo off
rem ------------------------------------------------------------
rem  Prepara il motore: scarica e verifica Godot 4.8 in godot\.
rem  Serve solo su un clone fresco (il binario non sta su GitHub).
rem  Il gioco si avvia invece con play.bat.
rem ------------------------------------------------------------
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\fetch_engine.ps1"
pause