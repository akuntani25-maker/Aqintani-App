# AKTIFKAN-CADANGAN: dipakai saat VPS mati. PC toko mulai melayani alamat aplikasi.
. "$PSScriptRoot\common.ps1"
$Host.UI.RawUI.WindowTitle = 'Aqin Tani - Aktifkan server cadangan'
Write-Host ''
Write-Host '=== AKTIFKAN SERVER CADANGAN (PC TOKO) ===' -ForegroundColor Cyan
Write-Host ''

$cfg  = Read-EnvFile
$mode = Get-Mode
if (-not $cfg['TUNNEL_TOKEN']) { Stop-WithMessage 'PC ini belum disiapkan. Jalankan SIAPKAN-PC dulu.' }
if (-not (Wait-Docker)) { Stop-WithMessage 'Docker Desktop tidak berjalan. Buka Docker Desktop, tunggu sampai siap, lalu ulangi.' }

if ($mode -eq 'aktif' -or $mode -eq 'mengembalikan') {
    # Data di PC lebih baru dari salinan mana pun: jangan dipulihkan ulang, cukup nyalakan lagi.
    Say 'PC sudah dalam mode aktif. Menyalakan ulang layanan tanpa mengubah data...' 'Yellow'
    Set-Mode 'aktif'
} else {
    # 1. pastikan VPS memang tidak melayani
    $node = Get-PublicNode $cfg
    if ($node -eq 'vps') {
        Say 'VPS MASIH MELAYANI dengan normal. Server cadangan tidak diperlukan.' 'Green'
        $ans = Read-Host 'Ketik PAKSA bila tetap ingin memindahkan layanan ke PC ini (Enter untuk batal)'
        if ($ans -ne 'PAKSA') { Write-Host 'Dibatalkan.'; Read-Host 'Tekan Enter untuk menutup' | Out-Null; exit 0 }
    }

    # 2. bila VPS masih bisa dihubungi (mis. hanya aplikasinya yang bermasalah): ambil data terbaru, lalu putus tunnel VPS
    Say 'Memeriksa VPS...'
    if (Invoke-VpsText $cfg 'status') {
        Say 'VPS masih bisa dihubungi: mengambil data paling baru...' 'Cyan'
        $fresh = Join-Path $SyncDir ("db-{0}.archive.gz" -f (Get-Date -Format 'yyyyMMdd-HHmm'))
        if (Invoke-VpsDownload $cfg 'export-db' $fresh) { Say 'Data terbaru dari VPS didapat.' 'Green' }
        Invoke-VpsText $cfg 'stop-tunnel' | Out-Null
        Say 'Sambungan VPS ke Cloudflare diputus supaya tidak ada dua server aktif.'
    } else {
        Say 'VPS tidak bisa dihubungi (memang mati). Memakai salinan terakhir.' 'Yellow'
    }

    $db = Get-LatestFile $SyncDir 'db-*.archive.gz'
    if (-not $db) { Stop-WithMessage 'Belum ada salinan data dari VPS di PC ini. Server cadangan tidak bisa diaktifkan.' }
    $age = Format-Age $db.LastWriteTime
    Write-Host ''
    Write-Host ("Data yang akan dipakai: salinan {0} ({1})." -f $db.LastWriteTime.ToString('dd/MM/yyyy HH:mm'), $age) -ForegroundColor White
    Write-Host 'Transaksi yang terjadi SETELAH jam itu tidak ada di PC dan perlu dicatat ulang.' -ForegroundColor Yellow
    $ans = Read-Host 'Ketik AKTIFKAN untuk melanjutkan'
    if ($ans -ne 'AKTIFKAN') { Write-Host 'Dibatalkan.'; Read-Host 'Tekan Enter untuk menutup' | Out-Null; exit 0 }

    # 3. pulihkan salinan ke database PC
    Say 'Menyalakan database PC...'
    if ((Invoke-Docker @('compose', 'up', '-d', 'mongo')) -ne 0) { Stop-WithMessage "Database PC gagal menyala. Lihat $LogFile" }
    if (-not (Wait-MongoReady)) { Stop-WithMessage "Database PC tidak siap. Lihat $LogFile" }
    Say "Memulihkan data dari $($db.Name)..."
    $code = Invoke-Docker @('compose', 'exec', '-T', 'mongo', 'mongorestore', '--quiet', '--drop', '--gzip',
                           "--archive=/backups/sinkron/$($db.Name)", '--nsInclude', "$($cfg['DB_NAME']).*")
    if ($code -ne 0) { Stop-WithMessage "Pemulihan data gagal. Lihat $LogFile" }
    $photo = Get-LatestFile $SyncDir 'foto-*.tgz'
    if ($photo) {
        Say 'Memulihkan foto produk...'
        Invoke-Docker @('run', '--rm', '-v', 'aqintani_uploads:/u', '-v', "${SyncDir}:/b:ro", 'alpine:3.20',
                        'tar', 'xzf', "/b/$($photo.Name)", '-C', '/u') | Out-Null
    }
    Set-Mode 'aktif'
    $state = Read-State
    Set-StateValue $state 'activated_at' (Get-Date -Format o)
    Set-StateValue $state 'activated_from' $db.Name
    Save-State $state
}

# 4. nyalakan aplikasi + sambungan Cloudflare
Say 'Menyalakan aplikasi dan sambungan Cloudflare...'
if ((Invoke-Docker @('compose', '--profile', 'tunnel', 'up', '-d', 'mongo', 'backend', 'web', 'tunnel')) -ne 0) {
    Stop-WithMessage "Aplikasi gagal menyala. Lihat $LogFile"
}

Say 'Menunggu alamat aplikasi dilayani PC ini...'
$ok = $false
for ($i = 0; $i -lt 36; $i++) {
    if ((Get-PublicNode $cfg) -eq 'pc') { $ok = $true; break }
    Start-Sleep 5
}
Write-Host ''
if ($ok) {
    Say "SERVER CADANGAN AKTIF. $($cfg['PUBLIC_URL']) sekarang dilayani PC toko." 'Green'
    Write-Host 'Minta karyawan & kanvaser memuat ulang halaman aplikasi (login lagi bila diminta).'
} else {
    Say 'Aplikasi sudah menyala di PC, tetapi alamat internet belum tersambung (internet toko mati?).' 'Yellow'
    Write-Host 'Sementara itu, di PC ini buka http://localhost . Komputer lain di Wi-Fi toko: http://<alamat-IP-PC-ini>'
}
Write-Host 'Setelah VPS pulih, jalankan KEMBALIKAN-KE-VPS.' -ForegroundColor Cyan
Write-Host ''
Read-Host 'Tekan Enter untuk menutup' | Out-Null
