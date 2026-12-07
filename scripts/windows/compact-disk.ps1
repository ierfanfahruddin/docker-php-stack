# Jalankan sebagai Administrator jika belum
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe -ArgumentList "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = "Membebaskan Ruang Disk WSL"
Clear-Host
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  PROSES COMPACT / MEMBEBASKAN RUANG DISK WSL" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

function Get-DriveCFreeGB {
    $drive = Get-PSDrive -Name C -ErrorAction SilentlyContinue
    if ($drive) { return [math]::Round($drive.Free / 1GB, 2) }
    return 0
}

function Get-FileSizeGB([string]$path) {
    if (Test-Path -LiteralPath $path) {
        return [math]::Round((Get-Item -LiteralPath $path).Length / 1GB, 2)
    }
    return $null
}

$beforeC = Get-DriveCFreeGB
$logPath = Join-Path $env:TEMP 'compact_diskpart.log'
"" | Out-File -FilePath $logPath -Encoding utf8

# Data Docker (image, volume database) berada di disk distro WSL, jadi cukup
# fstrim distro tersebut. Distro milik Docker Desktop (jika ada) dilewati.
Write-Host "[1/3] Menjalankan fstrim pada distro WSL..." -ForegroundColor Yellow
$listOut = ((wsl.exe --cd C:\ -l -q 2>$null | Out-String) -replace "`0", '')
$distros = $listOut -split "[\r\n]+" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and $_ -notlike 'docker-desktop*' }

foreach ($distro in $distros) {
    Write-Host "      -> fstrim $distro (/)" -ForegroundColor Gray
    wsl.exe --cd C:\ -d $distro -u root -- /sbin/fstrim -v / 2>$null
}

Write-Host ""
Write-Host "[2/3] Mematikan WSL agar .vhdx tidak terkunci (semua container berhenti)..." -ForegroundColor Yellow
wsl.exe --cd C:\ --shutdown
Start-Sleep -Seconds 4

$results = @()

# Lokasi VHDX Distro WSL (Ubuntu / default)
$wslDisks = Get-ChildItem -Path "$env:LOCALAPPDATA\wsl" -Recurse -Filter "ext4.vhdx" -ErrorAction SilentlyContinue
if ($wslDisks) {
    Write-Host ""
    Write-Host "[3/3] Memadatkan WSL Distro Disk..." -ForegroundColor Yellow
    foreach ($d in $wslDisks) {
        $uPath = $d.FullName
        $uBefore = Get-FileSizeGB $uPath
        Write-Host "      Target: $uPath ($uBefore GB)..." -ForegroundColor Gray
        Write-Host "      Mohon tunggu sampai 100% selesai..." -ForegroundColor Gray
        $dpUbuntu = "$env:TEMP\dp_wsl.txt"
        @(
            "select vdisk file=`"$uPath`""
            "attach vdisk readonly"
            "compact vdisk"
            "detach vdisk"
        ) | Out-File -FilePath $dpUbuntu -Encoding ascii

        "=== WSL ($uPath) ===" | Out-File -FilePath $logPath -Append -Encoding utf8
        $uOut = & diskpart.exe /s $dpUbuntu 2>&1
        $uOut | Tee-Object -FilePath $logPath -Append | Out-Host
        Remove-Item $dpUbuntu -Force -ErrorAction SilentlyContinue

        if (($uOut | Out-String) -match 'being used by another process') {
            Write-Host "      [INFO] File masih terkunci. Tutup IDE/Editor/Explorer yang membuka \\wsl.localhost\... lalu jalankan ulang." -ForegroundColor DarkYellow
        }

        $uAfter = Get-FileSizeGB $uPath
        $results += [pscustomobject]@{ Name = "WSL ($($d.Directory.Name)\ext4.vhdx)"; Before = $uBefore; After = $uAfter }
    }
} else {
    Write-Host "[3/3] File ext4.vhdx WSL tidak ditemukan di $env:LOCALAPPDATA\wsl" -ForegroundColor Gray
}

$afterC = Get-DriveCFreeGB
$freedC = [math]::Round($afterC - $beforeC, 2)

Write-Host ""
Write-Host "========================================================" -ForegroundColor Green
Write-Host "  SELESAI! Ringkasan Perubahan Ukuran Disk:" -ForegroundColor Green
Write-Host "========================================================" -ForegroundColor Green
foreach ($r in $results) {
    $diff = [math]::Round($r.Before - $r.After, 2)
    Write-Host ("  - {0}: {1} GB -> {2} GB (Hemat: {3} GB)" -f $r.Name, $r.Before, $r.After, $diff) -ForegroundColor White
}
Write-Host ("  - Free space Drive C: {0} GB -> {1} GB (Bertambah: {2} GB)" -f $beforeC, $afterC, $freedC) -ForegroundColor Cyan
Write-Host "  - Log diskpart: $logPath" -ForegroundColor Gray
Write-Host "  - Nyalakan lagi stack dengan start-docker-wsl.bat" -ForegroundColor Gray
Write-Host ""
Write-Host "Tekan tombol apapun untuk menutup jendela ini..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
