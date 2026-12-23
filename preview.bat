@echo off
chcp 65001 >nul
title معاينة موقع قمر ريشي
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0preview.ps1"
pause
