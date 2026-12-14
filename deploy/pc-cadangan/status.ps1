# STATUS: ringkasan keadaan server cadangan di PC toko.
. "$PSScriptRoot\common.ps1"
$Host.UI.RawUI.WindowTitle = 'Aqin Tani - Status server cadangan'
$cfg   = Read-EnvFile
$mode  = Get-Mode
$state = Read-State

function Line([string]$label, [string]$value, [string]$color = 'Gray') {
    Write-Host ('  {0,-26}' -f $label) -NoNewline
    Write-Host $value -ForegroundColor $color
}

Write-Host ''
Write-Host '=== STATUS SERVER CADANGAN AQIN TANI ===' -ForegroundColor Cyan
Write-Host ''
switch ($mode) {
    'aktif'         { Line 'Mode PC' 'AKTIF - PC sedang melayani aplikasi' 'Yellow' }
    'mengembalikan' { Line 'Mode PC' 'SEDANG MENGEMBALIKAN ke VPS (belum selesai)' 'Red' }
    default         { Line 'Mode PC' 'SIAGA - VPS melayani, PC menyimpan salinan' 'Green' }
}

$node = Get-PublicNode $cfg
if ($node -eq 'vps')    { Line 'Alamat aplikasi dilayani' 'VPS (normal)' 'Green' }
elseif ($node -eq 'pc') { Line 'Alamat aplikasi dilayani' 'PC toko (server cadangan)' 'Yellow' }
else                    { Line 'Alamat aplikasi dilayani' 'TIDAK ADA / tidak bisa dibuka' 'Red' }

$vpsOk = [bool](Invoke-VpsText $cfg 'status')
if ($vpsOk) { Line 'VPS bisa dihubungi' 'ya' 'Green' } else { Line 'VPS bisa dihubungi' 'TIDAK' 'Red' }

$db = Get-LatestFile $SyncDir 'db-*.archive.gz'
if ($db) {
    $mins = ((Get-Date) - $db.LastWriteTime).TotalMinutes
    $c = 'Green'; if ($mins -gt 60) { $c = 'Yellow' }; if ($mins -gt 24 * 60) { $c = 'Red' }
    Line 'Salinan data terakhir' ("{0} ({1})" -f $db.LastWriteTime.ToString('dd/MM/yyyy HH:mm'), (Format-Age $db.LastWriteTime)) $c
} else {
    Line 'Salinan data terakhir' 'BELUM ADA' 'Red'
}
$ph = Get-LatestFile $SyncDir 'foto-*.tgz'
if ($ph) { Line 'Salinan foto terakhir' (Format-Age $ph.LastWriteTime) }

if (Test-Docker) { Line 'Docker Desktop' 'berjalan' 'Green' } else { Line 'Docker Desktop' 'TIDAK berjalan' 'Red' }
$task = Get-ScheduledTask -TaskName 'Aqintani Sinkron' -ErrorAction SilentlyContinue
if ($task) { Line 'Sinkron otomatis (15 mnt)' $task.State.ToString() 'Green' } else { Line 'Sinkron otomatis (15 mnt)' 'BELUM TERPASANG' 'Red' }

$pc = Get-PcCommit
if ($state.PSObject.Properties['vps_commit'] -and $state.vps_commit -and $pc) {
    if ($state.vps_commit -eq $pc) { Line 'Versi aplikasi PC' 'sama dengan VPS' 'Green' }
    else { Line 'Versi aplikasi PC' 'berbeda dengan VPS (diperbarui otomatis malam hari, atau jalankan PERBARUI)' 'Yellow' }
}

Write-Host ''
if ($mode -eq 'siaga' -and -not $node -and -not $vpsOk) {
    Write-Host 'VPS tampak mati. Bila aplikasi tidak bisa dipakai, jalankan AKTIFKAN-CADANGAN.' -ForegroundColor Yellow
}
if ($mode -eq 'aktif' -and $vpsOk) {
    Write-Host 'VPS sudah bisa dihubungi lagi. Jalankan KEMBALIKAN-KE-VPS saat toko sepi.' -ForegroundColor Cyan
}
Write-Host "Catatan lengkap: $LogFile"
Write-Host ''
Read-Host 'Tekan Enter untuk menutup' | Out-Null
