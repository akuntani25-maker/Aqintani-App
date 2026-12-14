# Bagian kedua SIAPKAN-PC (dijalankan otomatis oleh siapkan.ps1 setelah kode disamakan dengan VPS).
. "$PSScriptRoot\common.ps1"
$cfg = Read-EnvFile

# 6. build aplikasi di PC (sekali; diulang otomatis bila VPS diperbarui)
if (-not (Build-Images)) { Stop-WithMessage "Build aplikasi gagal. Pastikan internet lancar lalu jalankan SIAPKAN-PC lagi. Catatan: $LogFile" }
Say 'Aplikasi siap di PC.' 'Green'
if (-not (Test-Path $ModeFile)) { Set-Mode 'siaga' }

# 7. salinan pertama
Say 'Mengambil salinan data pertama dari VPS...'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PcDir 'sinkron.ps1')
$db = Get-LatestFile $SyncDir 'db-*.archive.gz'
if ($db) { Say ("Salinan pertama: {0} ({1:N0} KB)" -f $db.Name, ($db.Length / 1KB)) 'Green' }
else { Say "Salinan pertama gagal. Catatan: $LogFile" 'Red' }

# 8. sinkron otomatis tiap 15 menit, tanpa jendela yang berkedip
$vbs = Join-Path $PcDir 'sinkron-tersembunyi.vbs'
$ps1 = Join-Path $PcDir 'sinkron.ps1'
$vbsText = 'CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""' + $ps1 + '""", 0, False'
[IO.File]::WriteAllText($vbs, $vbsText, (New-Object Text.ASCIIEncoding))
$action   = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"{0}"' -f $vbs)
$trigger1 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 15)
$trigger2 = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
              -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 2)
Register-ScheduledTask -TaskName 'Aqintani Sinkron' -Action $action -Trigger @($trigger1, $trigger2) -Settings $settings `
    -Description 'Salinan data Aqin Tani dari VPS ke PC toko (server cadangan)' -Force | Out-Null
if (Get-ScheduledTask -TaskName 'Aqintani Sinkron' -ErrorAction SilentlyContinue) { Say 'Sinkron otomatis tiap 15 menit: terpasang' 'Green' }
else { Say 'Sinkron otomatis gagal dipasang.' 'Red' }

# 9. pintasan di Desktop
$desk = [Environment]::GetFolderPath('Desktop')
$wsh = New-Object -ComObject WScript.Shell
foreach ($pair in @(@('AKTIFKAN-CADANGAN', 'Aqin Tani - AKTIFKAN server cadangan'),
                    @('KEMBALIKAN-KE-VPS', 'Aqin Tani - KEMBALIKAN ke VPS'),
                    @('STATUS', 'Aqin Tani - STATUS server cadangan'))) {
    $lnk = $wsh.CreateShortcut((Join-Path $desk ($pair[1] + '.lnk')))
    $lnk.TargetPath = Join-Path $PcDir ($pair[0] + '.bat')
    $lnk.WorkingDirectory = $PcDir
    $lnk.Save()
}
Say 'Pintasan dibuat di Desktop: AKTIFKAN, KEMBALIKAN, STATUS.' 'Green'

Write-Host ''
Write-Host 'SELESAI. PC ini sekarang menjadi server cadangan (siaga).' -ForegroundColor Green
Write-Host 'Biarkan Docker Desktop menyala otomatis saat Windows mulai (Settings > General > Start Docker Desktop when you sign in).'
Write-Host 'Saat VPS mati: klik dua kali "Aqin Tani - AKTIFKAN server cadangan" di Desktop.'
Write-Host ''
Read-Host 'Tekan Enter untuk menutup' | Out-Null
