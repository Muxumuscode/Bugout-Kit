@echo off
rem Install Bugout Mux on this PC (Companion or Pocket). No admin rights needed.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Mux\install-bugout.ps1" %*
