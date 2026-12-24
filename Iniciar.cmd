@echo off
chcp 65001 >nul
title Roteador Seguro
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RoteadorSeguro.ps1"
pause
