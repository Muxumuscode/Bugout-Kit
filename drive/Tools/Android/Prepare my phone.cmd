@echo off
title Prepare my phone - Bugout Disk
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0prepare-phone.ps1" %*
pause
