@echo off
rem Install Bugout Kit on this PC (Companion, Pocket or Full copy). No admin rights needed.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Mux\install-bugout.ps1" %*
