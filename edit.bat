@echo off
rem ------------------------------------------------------------
rem  Apre il progetto nell'editor Godot (per modificare la mappa,
rem  le scene, ecc.). Il gioco si avvia invece con play.bat.
rem ------------------------------------------------------------
cd /d "%~dp0"
"godot\Godot.exe" --path "." --editor