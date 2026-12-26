@echo off
rem Opens the settings window: XP, welcome message, bots and unlocks.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Easy-Settings.ps1"