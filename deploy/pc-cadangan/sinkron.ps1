# Dijalankan otomatis setiap 15 menit oleh Task Scheduler ("Aqintani Sinkron").
#  - mode siaga : ambil salinan database (dan foto tiap jam) dari VPS
#  - mode aktif : PC sedang melayani; simpan backup database PC sendiri
. "$PSScriptRoot\common.ps1"

$lock = Join-Path $DataDir 'sinkron.lock'
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 45) { exit 0 }
Set-Content $lock (Get-Date -Format o)

try {
    $cfg   = Read-EnvFile
    $mode  = Get-Mode
    $state = Read-State
    $ts    = Get-Date -Format 'yyyyMMdd-HHmm'
    Set-StateValue $state 'last_attempt' (Get-Date -Format o)

    if ($mode -eq 'mengembalikan') { Write-Log 'sinkron dilewati: sedang mengembalikan data ke VPS'; exit 0 }

    if ($mode -eq 'aktif') {
        # PC yang melayani: backup database PC sendiri (disimpan 3 hari)
        if (-not (Test-Docker)) { Write-Log 'backup aktif gagal: Docker tidak berjalan'; exit 1 }
        $name = "db-$ts.archive.gz"
        $code = Invoke-Docker @('compose', 'exec', '-T', 'mongo', 'mongodump', '--quiet', '--db', $cfg['DB_NAME'], '--gzip', "--archive=/backups/aktif/$name")
        if ($code -eq 0) { Write-Log "backup PC aktif: $name"; Set-StateValue $state 'last_active_backup' (Get-Date -Format o) }
        Get-ChildItem $ActiveDir -File | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-3) } | Remove-Item -Force
        Save-State $state
        exit 0
    }

    # ---- mode siaga: ambil salinan dari VPS ----
    $statusText = Invoke-VpsText $cfg 'status'
    if (-not $statusText) {
        Set-StateValue $state 'vps_ok' $false
        Save-State $state
        Write-Log 'VPS tidak bisa dihubungi; salinan terakhir tetap dipakai'
        exit 1
    }
    $vps = $statusText | ConvertFrom-Json
    Set-StateValue $state 'vps_ok' $true
    Set-StateValue $state 'vps_commit' $vps.commit

    $db = Join-Path $SyncDir "db-$ts.archive.gz"
    if (Invoke-VpsDownload $cfg 'export-db' $db) {
        Set-StateValue $state 'last_sync' (Get-Date -Format o)
        Set-StateValue $state 'last_db_file' (Split-Path $db -Leaf)
        Write-Log ("salinan database: {0} ({1:N0} KB)" -f (Split-Path $db -Leaf), ((Get-Item $db).Length / 1KB))
    }

    # foto produk: tiap 60 menit
    $lastPhoto = Get-LatestFile $SyncDir 'foto-*.tgz'
    if (-not $lastPhoto -or ((Get-Date) - $lastPhoto.LastWriteTime).TotalMinutes -ge 60) {
        $ph = Join-Path $SyncDir "foto-$ts.tgz"
        if (Invoke-VpsDownload $cfg 'export-photos' $ph) { Write-Log "salinan foto: $(Split-Path $ph -Leaf)" }
    }

    # pengaturan yang harus sama dengan VPS (kunci rahasia, token tunnel, dst.)
    $envText = Invoke-VpsText $cfg 'env'
    if ($envText) {
        $changed = $false
        foreach ($line in ($envText -split "`r?`n")) {
            if ($line -notmatch '^([A-Z_]+)=(.*)$') { continue }
            $k = $Matches[1]; $v = $Matches[2]
            if ($v -and $cfg[$k] -ne $v) { $cfg[$k] = $v; $changed = $true }
        }
        if ($changed) { Write-EnvFile $cfg; Write-Log 'pengaturan disesuaikan dengan VPS' }
    }

    # versi aplikasi: samakan dengan VPS (dikerjakan malam hari, karena build memakan waktu)
    $pending = ($vps.commit -and $vps.commit -ne (Get-PcCommit))
    Set-StateValue $state 'update_pending' $pending
    $hour = (Get-Date).Hour
    if ($pending -and ($hour -ge 20 -or $hour -lt 7) -and (Test-Docker)) {
        if ((Update-Code $vps.commit) -and (Build-Images)) {
            Set-StateValue $state 'update_pending' $false
            Write-Log 'aplikasi di PC sudah sama dengan VPS'
        }
    }

    # simpan: semua salinan 24 jam terakhir + satu per hari selama 14 hari
    $files = Get-ChildItem $SyncDir -File -Filter 'db-*.archive.gz' | Sort-Object LastWriteTime -Descending
    $keepDays = @{}
    foreach ($f in $files) {
        $age = (Get-Date) - $f.LastWriteTime
        if ($age.TotalHours -le 24) { continue }
        $day = $f.LastWriteTime.ToString('yyyyMMdd')
        if ($age.TotalDays -le 14 -and -not $keepDays.ContainsKey($day)) { $keepDays[$day] = $true; continue }
        Remove-Item $f.FullName -Force
    }
    Get-ChildItem $SyncDir -File -Filter 'foto-*.tgz' | Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 3 | Remove-Item -Force
    Get-ChildItem $SyncDir -File -Filter '*.part' | Remove-Item -Force -ErrorAction SilentlyContinue

    Save-State $state
} finally {
    Remove-Item $lock -Force -ErrorAction SilentlyContinue
}
