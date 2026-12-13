@echo off
title Ask Bugout - keep this window open
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0pick.ps1" %*
pause
