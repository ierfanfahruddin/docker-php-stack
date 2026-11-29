@echo off
REM ============================================================
REM  Compact Virtual Disk Docker & WSL (Reclaim Disk Space)
REM  Klik dua kali file ini dari Windows untuk menjalankan compact
REM ============================================================
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0compact-disk.ps1"

