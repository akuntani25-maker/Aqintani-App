# Fungsi bersama untuk server cadangan Aqin Tani di PC toko.
# Dipakai oleh siapkan.ps1, sinkron.ps1, aktifkan.ps1, kembalikan.ps1, status.ps1, perbarui.ps1.
# Ditulis untuk Windows PowerShell 5.1 (bawaan Windows 10/11).

$ErrorActionPreference = 'Continue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Script:RepoOwner = 'akuntani25-maker'
$Script:RepoName  = 'Aqintani-App'

$Script:PcDir     = $PSScriptRoot                                  # ...\deploy\pc-cadangan
$Script:DeployDir = Split-Path $PcDir -Parent                      # ...\deploy
$Script:RootDir   = Split-Path $DeployDir -Parent                  # ...\AqintaniCadangan
$Script:EnvFile   = Join-Path $DeployDir '.env'
$Script:DataDir   = Join-Path $DeployDir 'backups'                 # dipasang ke kontainer mongo sebagai /backups
$Script:SyncDir   = Join-Path $DataDir 'sinkron'                   # salinan dari VPS
$Script:ActiveDir = Join-Path $DataDir 'aktif'                     # backup saat PC sedang aktif
$Script:BackDir   = Join-Path $DataDir 'kembali'                   # data yang dikirim balik ke VPS
$Script:ModeFile  = Join-Path $DataDir 'mode.txt'
$Script:StateFile = Join-Path $DataDir 'status.json'
$Script:LogFile   = Join-Path $DataDir 'pc-cadangan.log'
$Script:SshDir    = Join-Path $env:USERPROFILE '.ssh'
$Script:SshKey    = Join-Path $SshDir 'aqintani_cadangan'
$Script:KnownHost = Join-Path $SshDir 'aqintani_known_hosts'

foreach ($d in @($DataDir, $SyncDir, $ActiveDir, $BackDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

function Write-Log([string]$msg) {
    $line = "{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

function Say([string]$msg, [string]$color = 'Gray') {
    Write-Host $msg -ForegroundColor $color
    Write-Log $msg
}

function Stop-WithMessage([string]$msg) {
    Say $msg 'Red'
    if ($Host.Name -eq 'ConsoleHost' -and [Environment]::UserInteractive) { Read-Host 'Tekan Enter untuk menutup' | Out-Null }
    exit 1
}

# ---------- .env ----------
function Read-EnvFile {
    $h = @{}
    if (Test-Path $EnvFile) {
        foreach ($line in Get-Content $EnvFile -Encoding UTF8) {
            if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
            $i = $line.IndexOf('=')
            $h[$line.Substring(0, $i).Trim()] = $line.Substring($i + 1)
        }
    }
    return $h
}

function Write-EnvFile([hashtable]$h) {
    $order = 'NODE_NAME','YIELD_TO','SITE_ADDRESS','HTTP_BIND','COMPOSE_PROFILES','VPS_HOST','PUBLIC_URL',
             'DB_NAME','MONGO_IMAGE','CORS_ORIGINS','SECRET_KEY','TUNNEL_TOKEN'
    $lines = @('# Pengaturan server cadangan Aqin Tani di PC toko - RAHASIA, jangan dibagikan.')
    foreach ($k in $order) { if ($h.ContainsKey($k)) { $lines += "$k=$($h[$k])" } }
    foreach ($k in ($h.Keys | Sort-Object)) { if ($order -notcontains $k) { $lines += "$k=$($h[$k])" } }
    # tanpa BOM: docker compose membaca file ini
    [IO.File]::WriteAllLines($EnvFile, $lines, (New-Object Text.UTF8Encoding $false))
}

# ---------- mode: siaga / aktif / mengembalikan ----------
function Get-Mode {
    if (Test-Path $ModeFile) { return (Get-Content $ModeFile -Raw).Trim() }
    return 'siaga'
}
function Set-Mode([string]$m) {
    [IO.File]::WriteAllText($ModeFile, $m)
    Write-Log "mode -> $m"
}

function Read-State {
    if (Test-Path $StateFile) { try { return (Get-Content $StateFile -Raw | ConvertFrom-Json) } catch { } }
    return New-Object PSObject
}
function Save-State($obj) { $obj | ConvertTo-Json -Depth 4 | Set-Content -Path $StateFile -Encoding UTF8 }
function Set-StateValue($state, [string]$name, $value) {
    if ($state.PSObject.Properties[$name]) { $state.$name = $value }
    else { $state | Add-Member -NotePropertyName $name -NotePropertyValue $value }
}

# ---------- menjalankan program lain ----------
# Lewat file .cmd sementara: aman untuk data biner (redirect < dan >) dan tanda kutip di Windows PowerShell 5.1.
function Invoke-Cmd([string]$commandLine) {
    $tmp = Join-Path $env:TEMP ("aqintani-" + [guid]::NewGuid().ToString('N') + '.cmd')
    [IO.File]::WriteAllText($tmp, "@echo off`r`n$commandLine`r`n", (New-Object Text.ASCIIEncoding))
    & cmd.exe /d /c "`"$tmp`""
    $code = $LASTEXITCODE
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $code
}

function Invoke-Docker([string[]]$dockerArgs) {
    Push-Location $DeployDir
    try {
        & docker @dockerArgs 2>&1 | ForEach-Object { Add-Content -Path $LogFile -Value ("    " + "$_") -Encoding UTF8 }
        return $LASTEXITCODE
    } finally { Pop-Location }
}

function Test-Docker {
    $null = & docker info 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Wait-Docker([int]$seconds = 180) {
    if (Test-Docker) { return $true }
    $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (Test-Path $exe) { Say 'Menyalakan Docker Desktop...' 'Yellow'; Start-Process $exe | Out-Null }
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) { Start-Sleep 5; if (Test-Docker) { return $true } }
    return $false
}

function Wait-MongoReady([int]$seconds = 180) {
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) {
        $st = & docker inspect --format '{{.State.Health.Status}}' aqintani-mongo-1 2>$null
        if ("$st".Trim() -eq 'healthy') { return $true }
        Start-Sleep 3
    }
    return $false
}

# ---------- VPS lewat SSH (user aqsync, perintah dikunci) ----------
function Get-SshBase([hashtable]$cfg) {
    return ('ssh -i "{0}" -o BatchMode=yes -o ConnectTimeout=12 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 ' +
            '-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="{1}" aqsync@{2}') -f $SshKey, $KnownHost, $cfg['VPS_HOST']
}

# Perintah teks (status/env/stop-tunnel/start): kembalikan isi keluaran, atau $null bila gagal.
function Invoke-VpsText([hashtable]$cfg, [string]$action) {
    $out = Join-Path $env:TEMP ("aqintani-out-" + [guid]::NewGuid().ToString('N'))
    $code = Invoke-Cmd ('{0} {1} > "{2}" 2>> "{3}"' -f (Get-SshBase $cfg), $action, $out, $LogFile)
    $text = $null
    if ($code -eq 0 -and (Test-Path $out)) { $text = (Get-Content $out -Raw) }
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    if ($code -ne 0) { Write-Log "VPS '$action' gagal (kode $code)" }
    return $text
}

# Unduh data biner dari VPS ke file. Ditulis ke .part dulu, baru diganti nama bila lengkap.
function Invoke-VpsDownload([hashtable]$cfg, [string]$action, [string]$dest) {
    $part = "$dest.part"
    $code = Invoke-Cmd ('{0} {1} > "{2}" 2>> "{3}"' -f (Get-SshBase $cfg), $action, $part, $LogFile)
    if ($code -ne 0 -or -not (Test-Path $part) -or (Get-Item $part).Length -lt 20 -or -not (Test-Gzip $part)) {
        Remove-Item $part -Force -ErrorAction SilentlyContinue
        Write-Log "unduh '$action' gagal (kode $code)"
        return $false
    }
    Move-Item $part $dest -Force
    return $true
}

function Invoke-VpsUpload([hashtable]$cfg, [string]$action, [string]$src) {
    $out = Join-Path $env:TEMP ("aqintani-out-" + [guid]::NewGuid().ToString('N'))
    $code = Invoke-Cmd ('{0} {1} < "{2}" > "{3}" 2>> "{4}"' -f (Get-SshBase $cfg), $action, $src, $out, $LogFile)
    $ok = ($code -eq 0 -and (Test-Path $out) -and ((Get-Content $out -Raw) -match 'ok'))
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    if (-not $ok) { Write-Log "kirim '$action' gagal (kode $code)" }
    return $ok
}

function Test-Gzip([string]$path) {
    $fs = [IO.File]::OpenRead($path)
    try { $b1 = $fs.ReadByte(); $b2 = $fs.ReadByte() } finally { $fs.Close() }
    return ($b1 -eq 0x1f -and $b2 -eq 0x8b)
}

# ---------- siapa yang sedang melayani alamat aplikasi ----------
function Get-PublicNode([hashtable]$cfg) {
    if (-not $cfg['PUBLIC_URL']) { return $null }
    try {
        $r = Invoke-RestMethod -Uri ($cfg['PUBLIC_URL'].TrimEnd('/') + '/api/node') -TimeoutSec 8 -Headers @{ 'Cache-Control' = 'no-cache' }
        return $r.node
    } catch { return $null }
}

function Get-LatestFile([string]$dir, [string]$pattern) {
    return Get-ChildItem -Path $dir -Filter $pattern -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Format-Age([datetime]$t) {
    $m = [int]((Get-Date) - $t).TotalMinutes
    if ($m -lt 1) { return 'baru saja' }
    if ($m -lt 60) { return "$m menit lalu" }
    if ($m -lt 1440) { return ('{0} jam {1} menit lalu' -f [int][math]::Floor($m / 60), ($m % 60)) }
    return ('{0} hari lalu' -f [int][math]::Floor($m / 1440))
}

function Get-PcCommit {
    $f = Join-Path $RootDir 'VERSI.txt'
    if (Test-Path $f) { return (Get-Content $f -Raw).Trim() }
    return ''
}

# ---------- perbarui kode aplikasi agar sama dengan VPS ----------
function Update-Code([string]$sha) {
    if (-not $sha) { return $false }
    Say "Mengunduh versi aplikasi $($sha.Substring(0, 7)) ..." 'Cyan'
    $zip = Join-Path $env:TEMP "aqintani-$sha.zip"
    $tmp = Join-Path $env:TEMP "aqintani-$sha"
    try {
        Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$RepoOwner/$RepoName/zip/$sha" -OutFile $zip
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $src = Get-ChildItem $tmp -Directory | Select-Object -First 1
        foreach ($sub in 'backend', 'frontend', 'deploy') {
            # .env dan folder data (backups) tidak pernah ditimpa
            & robocopy (Join-Path $src.FullName $sub) (Join-Path $RootDir $sub) /E /NFL /NDL /NJH /NJS /NP /XD backups node_modules /XF .env | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy $sub gagal ($LASTEXITCODE)" }
        }
        [IO.File]::WriteAllText((Join-Path $RootDir 'VERSI.txt'), $sha)
        Write-Log "kode diperbarui ke $sha"
        return $true
    } catch {
        Say "Gagal memperbarui kode: $_" 'Red'
        return $false
    } finally {
        Remove-Item $zip -Force -ErrorAction SilentlyContinue
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Build-Images {
    Say 'Menyiapkan aplikasi (build pertama bisa 10-20 menit)...' 'Cyan'
    if ((Invoke-Docker @('compose', '--profile', 'tunnel', 'build')) -ne 0) { return $false }
    $cfg = Read-EnvFile
    $mongo = if ($cfg['MONGO_IMAGE']) { $cfg['MONGO_IMAGE'] } else { 'mongo:7.0' }
    if ((Invoke-Docker @('pull', $mongo)) -ne 0) { return $false }
    if ((Invoke-Docker @('pull', 'alpine:3.20')) -ne 0) { return $false }
    return $true
}
