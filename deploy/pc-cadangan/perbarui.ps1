# PERBARUI: samakan versi aplikasi di PC dengan VPS sekarang juga (biasanya otomatis malam hari).
. "$PSScriptRoot\common.ps1"
$cfg = Read-EnvFile
if ((Get-Mode) -ne 'siaga') { Stop-WithMessage 'PC sedang aktif melayani. Perbarui setelah layanan dikembalikan ke VPS.' }
if (-not (Wait-Docker)) { Stop-WithMessage 'Docker Desktop tidak berjalan.' }
$st = Invoke-VpsText $cfg 'status'
if (-not $st) { Stop-WithMessage 'VPS tidak bisa dihubungi.' }
$vps = $st | ConvertFrom-Json
if ($vps.commit -eq (Get-PcCommit)) { Say 'Versi aplikasi PC sudah sama dengan VPS.' 'Green' }
elseif ((Update-Code $vps.commit) -and (Build-Images)) { Say 'Aplikasi di PC sudah diperbarui, sama dengan VPS.' 'Green' }
else { Say "Pembaruan gagal. Catatan: $LogFile" 'Red' }
Read-Host 'Tekan Enter untuk menutup' | Out-Null
