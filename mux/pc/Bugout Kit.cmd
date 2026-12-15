@echo off
title Bugout Kit - keep this window open
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Mux\bugout-mux.ps1" %*
if errorlevel 1 pause
