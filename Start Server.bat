@echo off
rem Opens the server panel. Build Everything.bat has to be run once before.
if not exist "%~dp0BattleCat-Server\output\server\BattleCatPanel.exe" (
  echo The server is not built yet. Run "Build Everything.bat" first.
  pause
  exit /b 1
)
start "" /d "%~dp0BattleCat-Server\output\server" "%~dp0BattleCat-Server\output\server\BattleCatPanel.exe"