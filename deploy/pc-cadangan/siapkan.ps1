# SIAPKAN-PC: pemasangan awal server cadangan di PC toko (sekali saja).
. "$PSScriptRoot\common.ps1"
$Host.UI.RawUI.WindowTitle = 'Aqin Tani - Siapkan server cadangan'
Write-Host ''
Write-Host '=== SIAPKAN SERVER CADANGAN AQIN TANI DI PC INI ===' -ForegroundColor Cyan
Write-Host ''

# 1. Docker Desktop
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Stop-WithMessage ('Docker Desktop belum terpasang. Pasang dari https://www.docker.com/products/docker-desktop/ ' +
                      '(pilih "Use WSL 2"), restart PC, buka Docker Desktop sekali, lalu jalankan SIAPKAN-PC lagi.')
}
if (-not (Wait-Docker)) { Stop-WithMessage 'Docker Desktop tidak berjalan. Buka Docker Desktop, tunggu sampai siap, lalu ulangi.' }
Say 'Docker Desktop: siap' 'Green'

# 2. alamat VPS
$cfg = Read-EnvFile
$def = $cfg['VPS_HOST']
$hostIn = Read-Host ("Alamat IP VPS" + $(if ($def) { " [$def]" } else { '' }))
if (-not $hostIn) { $hostIn = $def }
if (-not $hostIn) { Stop-WithMessage 'Alamat IP VPS wajib diisi (lihat di panel Biznet Gio).' }
$cfg['VPS_HOST'] = $hostIn.Trim()

# 3. kunci SSH khusus PC ini
if (-not (Test-Path $SshDir)) { New-Item -ItemType Directory -Path $SshDir | Out-Null }
if (-not (Test-Path $SshKey)) {
    $code = Invoke-Cmd ('ssh-keygen -q -t ed25519 -N "" -C "aqintani-pc-{0}" -f "{1}"' -f $env:COMPUTERNAME, $SshKey)
    if ($code -ne 0 -or -not (Test-Path $SshKey)) { Stop-WithMessage 'Gagal membuat kunci SSH. Pastikan fitur "OpenSSH Client" Windows terpasang.' }
}
# Windows OpenSSH menolak kunci yang bisa dibaca pengguna lain
& icacls $SshKey /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
$pub = (Get-Content "$SshKey.pub" -Raw).Trim()

Write-EnvFile $cfg
if (-not (Invoke-VpsText $cfg 'status')) {
    try { Set-Clipboard -Value $pub } catch { }
    Write-Host ''
    Write-Host 'Langkah di VPS (sekali saja):' -ForegroundColor White
    Write-Host '  1. Buka PowerShell baru, masuk ke VPS seperti biasa:  ssh <user>@' -NoNewline; Write-Host $cfg['VPS_HOST']
    Write-Host '  2. Jalankan:  sudo /opt/aqintani/deploy/setup-standby.sh'
    Write-Host '  3. Saat diminta, tempel kunci di bawah ini (sudah otomatis tersalin, cukup klik kanan):'
    Write-Host ''
    Write-Host $pub -ForegroundColor Yellow
    Write-Host ''
    Read-Host 'Setelah selesai di VPS, tekan Enter di sini'
    if (-not (Invoke-VpsText $cfg 'status')) {
        Stop-WithMessage "PC belum bisa terhubung ke VPS. Periksa alamat IP dan langkah di VPS, lalu jalankan SIAPKAN-PC lagi. Catatan: $LogFile"
    }
}
Say 'Sambungan aman ke VPS: berhasil' 'Green'

# 4. pengaturan dari VPS
$envText = Invoke-VpsText $cfg 'env'
foreach ($line in ($envText -split "`r?`n")) {
    if ($line -match '^([A-Z_]+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2] }
}
if (-not $cfg['TUNNEL_TOKEN'] -or -not $cfg['PUBLIC_URL']) {
    Stop-WithMessage 'VPS belum memakai Cloudflare Tunnel. Jalankan dulu di VPS: sudo /opt/aqintani/deploy/enable-tunnel.sh , lalu SIAPKAN-PC lagi.'
}
$cfg['NODE_NAME'] = 'pc'
$cfg['YIELD_TO'] = ''
$cfg['SITE_ADDRESS'] = ':80'
$cfg['HTTP_BIND'] = '0.0.0.0'
$cfg['COMPOSE_PROFILES'] = ''
Write-EnvFile $cfg
Say "Pengaturan diambil dari VPS (alamat aplikasi: $($cfg['PUBLIC_URL']))" 'Green'

# 5. samakan versi aplikasi dengan VPS, lalu build
$vps = (Invoke-VpsText $cfg 'status') | ConvertFrom-Json
if ($vps.commit -and $vps.commit -ne (Get-PcCommit)) {
    if (-not (Update-Code $vps.commit)) { Stop-WithMessage 'Gagal mengunduh versi aplikasi yang sama dengan VPS.' }
    # skrip ini mungkin baru saja diperbarui; lanjutkan dengan versi baru
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PcDir 'siapkan-lanjut.ps1')
    exit $LASTEXITCODE
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PcDir 'siapkan-lanjut.ps1')
exit $LASTEXITCODE
