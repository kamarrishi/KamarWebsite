@echo off
chcp 65001 >nul
title نشر مقالات قمر ريشي
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0publish.ps1"
echo.
pause
