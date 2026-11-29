# Jalankan sebagai Administrator jika belum
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe -ArgumentList "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = "Membebaskan Ruang Disk Docker & WSL"
Clear-Host
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  PROSES COMPACT / MEMBEBASKAN RUANG DISK DOCKER & WSL" -ForegroundColor Cyan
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

Write-Host "[1/4] Menjalankan fstrim pada distro WSL yang sedang aktif..." -ForegroundColor Yellow
$runningOut = ((wsl.exe --cd C:\ -l --running -q 2>$null | Out-String) -replace "`0", '')
$runningDistros = $runningOut -split "[\r\n]+" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }

if ($runningDistros -contains 'docker-desktop') {
    Write-Host "      -> fstrim docker-desktop (/mnt/docker-desktop-disk)" -ForegroundColor Gray
    wsl.exe --cd C:\ -d docker-desktop -u root -- /sbin/fstrim -v /mnt/docker-desktop-disk 2>$null
    wsl.exe --cd C:\ -d docker-desktop -u root -- /sbin/fstrim -v / 2>$null
}

foreach ($distro in $runningDistros) {
    if ($distro -eq 'docker-desktop' -or $distro -eq 'docker-desktop-data') { continue }
    Write-Host "      -> fstrim $distro (/)" -ForegroundColor Gray
    wsl.exe --cd C:\ -d $distro -u root -- /sbin/fstrim -v / 2>$null
}

Write-Host ""
Write-Host "[2/4] Menutup Docker Desktop & WSL agar .vhdx tidak terkunci..." -ForegroundColor Yellow
$dockerProcs = Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build' -ErrorAction SilentlyContinue
if ($dockerProcs) {
    $dockerProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}

wsl.exe --cd C:\ --terminate docker-desktop 2>$null
wsl.exe --cd C:\ --shutdown
Start-Sleep -Seconds 4

$results = @()

# Lokasi VHDX Docker
$dockerVdisk = "$env:LOCALAPPDATA\Docker\wsl\disk\docker_data.vhdx"
if (Test-Path -LiteralPath $dockerVdisk) {
    $sizeBefore = Get-FileSizeGB $dockerVdisk
    Write-Host ""
    Write-Host "[3/4] Memadatkan Docker Disk: $dockerVdisk ($sizeBefore GB)..." -ForegroundColor Yellow
    Write-Host "      Mohon tunggu sekitar 1-3 menit sampai 100% selesai..." -ForegroundColor Gray

    $dpDocker = "$env:TEMP\dp_docker.txt"
    @(
        "select vdisk file=`"$dockerVdisk`""
        "attach vdisk readonly"
        "compact vdisk"
        "detach vdisk"
    ) | Out-File -FilePath $dpDocker -Encoding ascii

    "=== Docker Desktop ($dockerVdisk) ===" | Out-File -FilePath $logPath -Append -Encoding utf8
    $dpOut = & diskpart.exe /s $dpDocker 2>&1
    $dpOut | Tee-Object -FilePath $logPath -Append | Out-Host
    Remove-Item $dpDocker -Force -ErrorAction SilentlyContinue

    $sizeAfter = Get-FileSizeGB $dockerVdisk
    $results += [pscustomobject]@{ Name = 'Docker Desktop (docker_data.vhdx)'; Before = $sizeBefore; After = $sizeAfter }
} else {
    Write-Host "[3/4] File Docker vhdx tidak ditemukan di: $dockerVdisk" -ForegroundColor Gray
}

# Lokasi VHDX Distro WSL (Ubuntu / default)
$wslDisks = Get-ChildItem -Path "$env:LOCALAPPDATA\wsl" -Recurse -Filter "ext4.vhdx" -ErrorAction SilentlyContinue
if ($wslDisks) {
    Write-Host ""
    Write-Host "[4/4] Memadatkan WSL Distro Disk..." -ForegroundColor Yellow
    foreach ($d in $wslDisks) {
        $uPath = $d.FullName
        $uBefore = Get-FileSizeGB $uPath
        Write-Host "      Target: $uPath ($uBefore GB)..." -ForegroundColor Gray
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
    Write-Host "[4/4] Tidak ada file ext4.vhdx WSL tambahan." -ForegroundColor Gray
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
Write-Host ""
Write-Host "Tekan tombol apapun untuk menutup jendela ini..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
