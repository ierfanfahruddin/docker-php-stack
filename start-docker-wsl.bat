@echo off
REM ============================================================
REM  Startup Docker PHP Stack via WSL (Docker Engine di Ubuntu)
REM  Klik dua kali file ini dari Windows untuk menjalankan stack.
REM  Untuk mematikan WSL beserta semua container: wsl --shutdown
REM ============================================================

echo.
echo ============================================================
echo   Docker PHP Stack - Startup via WSL
echo ============================================================
echo.

REM --- Cek apakah WSL tersedia ---
where wsl >nul 2>&1
if errorlevel 1 (
    echo [ERROR] WSL tidak ditemukan di sistem ini!
    pause
    exit /b 1
)

REM --- WSL bisa mati sendiri jika tidak ada terminal yang terhubung, dan
REM     container ikut berhenti. Satu proses tersembunyi menahannya.
REM     Docker daemon sendiri dinyalakan otomatis oleh systemd.
echo [INFO] Menjaga WSL tetap menyala...
wsl -e pgrep -fx "sleep infinity" >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process wsl.exe -ArgumentList '-e','sleep','infinity' -WindowStyle Hidden"
)

echo.
echo [INFO] Menjalankan docker-php-stack...
wsl -e bash -c "cd ~/projects/docker-php-stack && bash start-docker.sh"

echo.
pause
