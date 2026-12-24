@echo off
if not exist "%~dp0RoteadorSeguro.exe" (
  echo Coloque o RoteadorSeguro.exe nesta pasta e tente de novo.
  pause
  exit /b 1
)
start "" "%~dp0RoteadorSeguro.exe" --demo
