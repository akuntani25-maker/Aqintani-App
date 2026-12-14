# Pemasang server cadangan Aqin Tani untuk PC toko. Jalankan di PowerShell:
#   irm https://raw.githubusercontent.com/akuntani25-maker/Aqintani-App/aqintani-vps/deploy/pc-cadangan/pasang.ps1 | iex
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = 'C:\AqintaniCadangan'
$zip  = Join-Path $env:TEMP 'aqintani-cadangan.zip'
$tmp  = Join-Path $env:TEMP 'aqintani-cadangan'
Write-Host "Mengunduh paket server cadangan ke $root ..." -ForegroundColor Cyan
Invoke-WebRequest -UseBasicParsing -Uri 'https://codeload.github.com/akuntani25-maker/Aqintani-App/zip/refs/heads/aqintani-vps' -OutFile $zip
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $tmp -Force
$src = (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName
New-Item -ItemType Directory -Path $root -Force | Out-Null
foreach ($sub in 'backend', 'frontend', 'deploy') {
    # bila dipasang ulang: .env dan data (backups) tidak ditimpa
    & robocopy (Join-Path $src $sub) (Join-Path $root $sub) /E /NFL /NDL /NJH /NJS /NP /XD backups node_modules /XF .env | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Gagal menyalin $sub" }
}
Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host 'Paket siap. Melanjutkan ke SIAPKAN-PC...' -ForegroundColor Green
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'deploy\pc-cadangan\siapkan.ps1')
