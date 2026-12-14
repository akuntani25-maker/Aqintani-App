# KEMBALIKAN-KE-VPS: setelah VPS pulih, kirim semua data dari PC ke VPS dan jadikan VPS server utama lagi.
. "$PSScriptRoot\common.ps1"
$Host.UI.RawUI.WindowTitle = 'Aqin Tani - Kembalikan ke VPS'
Write-Host ''
Write-Host '=== KEMBALIKAN LAYANAN KE VPS ===' -ForegroundColor Cyan
Write-Host ''

$cfg  = Read-EnvFile
$mode = Get-Mode
if ($mode -eq 'siaga') { Stop-WithMessage 'PC sedang siaga (tidak aktif). Tidak ada yang perlu dikembalikan.' }
if (-not (Wait-Docker)) { Stop-WithMessage 'Docker Desktop tidak berjalan. Buka Docker Desktop lalu ulangi.' }

Say 'Memeriksa VPS...'
$st = Invoke-VpsText $cfg 'status'
if (-not $st) { Stop-WithMessage 'VPS belum bisa dihubungi. PC tetap melayani; coba lagi nanti.' }
Say 'VPS bisa dihubungi.' 'Green'

Write-Host ''
Write-Host 'Langkah berikut:' -ForegroundColor White
Write-Host '  1. aplikasi di PC dihentikan sebentar (sekitar 1-3 menit tidak bisa dipakai)'
Write-Host '  2. semua data PC dikirim ke VPS, menggantikan data lama di VPS (VPS membuat backup dulu)'
Write-Host '  3. VPS kembali melayani alamat aplikasi'
$ans = Read-Host 'Ketik KEMBALIKAN untuk melanjutkan'
if ($ans -ne 'KEMBALIKAN') { Write-Host 'Dibatalkan.'; Read-Host 'Tekan Enter untuk menutup' | Out-Null; exit 0 }

Set-Mode 'mengembalikan'
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'

# 1. hentikan penerimaan transaksi di PC (database tetap menyala)
Say 'Menghentikan aplikasi di PC...'
Invoke-Docker @('compose', '--profile', 'tunnel', 'stop', 'tunnel', 'web', 'backend') | Out-Null
Invoke-Docker @('compose', 'up', '-d', 'mongo') | Out-Null
if (-not (Wait-MongoReady)) { Set-Mode 'aktif'; Stop-WithMessage "Database PC tidak siap. Jalankan AKTIFKAN-CADANGAN untuk melanjutkan di PC. Lihat $LogFile" }

# 2. buat salinan data PC
Say 'Menyalin data PC...'
$dbName = "db-$ts.archive.gz"; $phName = "foto-$ts.tgz"
$c1 = Invoke-Docker @('compose', 'exec', '-T', 'mongo', 'mongodump', '--quiet', '--db', $cfg['DB_NAME'], '--gzip', "--archive=/backups/kembali/$dbName")
$c2 = Invoke-Docker @('run', '--rm', '-v', 'aqintani_uploads:/u:ro', '-v', "${BackDir}:/b", 'alpine:3.20', 'tar', 'czf', "/b/$phName", '-C', '/u', '.')
$dbFile = Join-Path $BackDir $dbName; $phFile = Join-Path $BackDir $phName
if ($c1 -ne 0 -or -not (Test-Path $dbFile) -or -not (Test-Gzip $dbFile)) {
    Set-Mode 'aktif'
    Stop-WithMessage 'Gagal menyalin data PC. Tidak ada yang dikirim; jalankan AKTIFKAN-CADANGAN untuk melanjutkan di PC.'
}

# 3. kirim ke VPS (VPS menghentikan tunnel & aplikasinya sendiri, membuat backup, lalu mengganti data)
Say 'Mengirim foto produk ke VPS...'
if ($c2 -eq 0 -and (Test-Path $phFile)) {
    if (-not (Invoke-VpsUpload $cfg 'import-photos' $phFile)) { Say 'Peringatan: foto produk gagal dikirim (data transaksi tetap dikirim).' 'Yellow' }
}
Say ('Mengirim data ({0:N0} KB) ke VPS...' -f ((Get-Item $dbFile).Length / 1KB))
if (-not (Invoke-VpsUpload $cfg 'import-db' $dbFile)) {
    Set-Mode 'aktif'
    Invoke-VpsText $cfg 'stop-tunnel' | Out-Null
    Stop-WithMessage "Pengiriman data ke VPS gagal. Data PC aman. Jalankan AKTIFKAN-CADANGAN untuk melanjutkan di PC, lalu coba lagi nanti. Lihat $LogFile"
}
Say 'Data diterima VPS.' 'Green'

# 4. VPS melayani lagi
Invoke-VpsText $cfg 'start' | Out-Null
Say 'Menunggu VPS melayani alamat aplikasi...'
$ok = $false
for ($i = 0; $i -lt 36; $i++) {
    if ((Get-PublicNode $cfg) -eq 'vps') { $ok = $true; break }
    if ($i -eq 12) { Invoke-VpsText $cfg 'start' | Out-Null }   # coba nyalakan sekali lagi
    Start-Sleep 5
}

Invoke-Docker @('compose', 'stop', 'mongo') | Out-Null
Set-Mode 'siaga'
$state = Read-State
Set-StateValue $state 'returned_at' (Get-Date -Format o)
Save-State $state

Write-Host ''
if ($ok) {
    Say "SELESAI. $($cfg['PUBLIC_URL']) kembali dilayani VPS. PC kembali siaga." 'Green'
    Write-Host 'Minta karyawan & kanvaser memuat ulang halaman aplikasi.'
} else {
    Say 'Data sudah di VPS, tetapi VPS belum terlihat melayani alamat aplikasi.' 'Yellow'
    Write-Host 'Tunggu 1-2 menit lalu buka aplikasi. Bila tetap tidak bisa, jalankan STATUS dan kabari pengelola aplikasi.'
}
Write-Host ''
Read-Host 'Tekan Enter untuk menutup' | Out-Null
