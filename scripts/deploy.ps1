
# Windows port of deploy.sh
# Run through scripts\deploy.cmd
# Usage:
#   deploy.cmd [--dist DIR] [--release TAG|latest] [--boot] [--default] [--dry-run]

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

$Repo = if ($env:REPO) { $env:REPO } else { 'tsiresymila1/rk3288-aio-linux' }
$Root = Split-Path -Parent $PSScriptRoot
$Dist = Join-Path $Root 'dist'
$Rel = ''
$Boot = $false
$Default = $false
$DryRun = $false

for ($i = 0; $i -lt $args.Count; $i++) {
    switch -regex ($args[$i]) {
        '^--?dist$' {
            if ($i + 1 -ge $args.Count) { throw 'missing --dist value' }
            $Dist = $args[++$i]
        }
        '^--?release$' {
            if ($i + 1 -ge $args.Count) { throw 'missing --release value' }
            $Rel = $args[++$i]
        }
        '^--?boot$' { $Boot = $true }
        '^--?default$' { $Default = $true }
        '^--?dry-?run$' { $DryRun = $true }
        default { throw "unknown argument $($args[$i])" }
    }
}

function Say($m) {
    Write-Host "`n== $m"
}

function Die($m) {
    Write-Host "ABORT: $m" -ForegroundColor Red
    exit 1
}

function Sha($f) {
    (Get-FileHash -Algorithm SHA256 -LiteralPath $f).Hash.ToLower()
}

function Sh([string]$cmd) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $result = & $script:adb shell $cmd
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old

    if ($code -ne 0) {
        Die "adb shell failed: $cmd"
    }

    return (($result -join "`n").Replace("`r", '').Trim())
}

function Put($src, $dst) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $script:adb push $src $dst | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old

    if ($code -ne 0) {
        Die "adb push $src failed"
    }
}

function Pull($src, $dst) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $script:adb pull $src $dst | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old

    if ($code -ne 0) {
        Die "adb pull $src failed"
    }
}

# Tools
$script:adb = (Get-Command adb -ErrorAction SilentlyContinue).Source

if (-not $script:adb) {
    Die 'adb not found. Install Android platform-tools.'
}

$Tools = Join-Path $Root 'tools'
$zstd = (Get-Command zstd -ErrorAction SilentlyContinue).Source

if (-not $zstd) {
    $zexe = Get-ChildItem -Path (Join-Path $Tools 'zstd') -Recurse -Filter zstd.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1

    if (-not $zexe) {
        Say 'downloading zstd (one-time)'

        New-Item -ItemType Directory -Force -Path (Join-Path $Tools 'zstd') | Out-Null

        $zip = Join-Path $Tools 'zstd.zip'

        Invoke-WebRequest 'https://github.com/facebook/zstd/releases/download/v1.5.6/zstd-v1.5.6-win64.zip' -OutFile $zip

        Expand-Archive -Force $zip (Join-Path $Tools 'zstd')
        Remove-Item $zip

        $zexe = Get-ChildItem -Path (Join-Path $Tools 'zstd') -Recurse -Filter zstd.exe |
            Select-Object -First 1
    }

    if (-not $zexe) {
        Die 'zstd.exe not found'
    }

    $zstd = $zexe.FullName
}

# Images
New-Item -ItemType Directory -Force -Path $Dist | Out-Null

if ($Rel) {
    Say "downloading release $Rel"

    $base = if ($Rel -eq 'latest') {
        "https://github.com/$Repo/releases/latest/download"
    } else {
        "https://github.com/$Repo/releases/download/$Rel"
    }

    foreach ($f in 'boot-linux.img', 'debian.img.zst', 'SHA256SUMS') {
        Invoke-WebRequest "$base/$f" -OutFile (Join-Path $Dist $f)
    }
}

$BootImg = Join-Path $Dist 'boot-linux.img'
$Zst = Join-Path $Dist 'debian.img.zst'

if (-not ((Test-Path $BootImg) -and (Test-Path $Zst))) {
    Die "missing images in $Dist"
}

foreach ($line in Get-Content (Join-Path $Dist 'SHA256SUMS')) {
    if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+)$') {
        $want = $Matches[1].ToLower()
        $name = $Matches[2].Trim()
        $f = Join-Path $Dist $name

        if (-not (Test-Path $f)) {
            Die "SHA256SUMS lists $name but it is missing"
        }

        if ((Sha $f) -ne $want) {
            Die "checksum mismatch on $name"
        }

        Write-Host "$name : OK"
    }
}

# Tablet checks
Say 'waiting for tablet (Android, adb)'

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$devices = & $script:adb devices
$deviceCode = $LASTEXITCODE
$ErrorActionPreference = $old

if ($deviceCode -ne 0) {
    Die 'adb devices failed'
}

$n = @($devices | Where-Object { $_ -match '\sdevice\s*$' }).Count

if (-not $env:ANDROID_SERIAL -and $n -gt 1) {
    $devices
    Die 'several adb devices connected'
}

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $script:adb wait-for-device
$code = $LASTEXITCODE
$ErrorActionPreference = $old

if ($code -ne 0) {
    Die 'adb wait-for-device failed'
}

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $script:adb root 2>$null | Out-Null
$code = $LASTEXITCODE
$ErrorActionPreference = $old

if ($code -ne 0) {
    Die 'adb root failed'
}

Start-Sleep -Seconds 3

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $script:adb wait-for-device
$code = $LASTEXITCODE
$ErrorActionPreference = $old

if ($code -ne 0) {
    Die 'adb wait-for-device failed after root'
}

if ((Sh 'id') -notmatch 'uid=0') {
    Die 'no adb root on this tablet'
}

# Sanity checks
Say 'sanity checks'

$hw = Sh 'getprop ro.hardware'

if ($hw -ne 'rk30board') {
    Die "unexpected hardware '$hw' (expected rk30board)"
}

$rec = Sh 'readlink /dev/block/platform/*/by-name/recovery'
$ud = Sh 'readlink /dev/block/platform/*/by-name/userdata'

if ($rec -ne '/dev/block/mmcblk0p6') {
    Die "recovery is '$rec', expected mmcblk0p6"
}

if ((Sh 'cat /sys/block/mmcblk0/mmcblk0p6/size') -ne '65536') {
    Die 'recovery partition size is not 65536 sectors'
}

if ((Sh 'mount') -notmatch ' /data ext4 ') {
    Die '/data is not ext4'
}

$ID = Sh 'cat /sys/class/mmc_host/mmc0/mmc0:*/serial'

if (-not $ID) {
    Die 'cannot read eMMC serial'
}

Write-Host "tablet eMMC serial: $ID   userdata=$ud"

$need = [math]::Floor((Get-Item $Zst).Length * 7 / 1024)
$st = (Sh 'stat -f -c %a_%S /data').Split('_')

if ($st.Count -lt 2) {
    Die 'cannot read free space on /data'
}

$free = [math]::Floor([int64]$st[0] * [int64]$st[1] / 1024)

Write-Host "free on /data: $free KiB (need ~$need KiB)"

if ($free -le $need) {
    Die 'not enough free space on /data'
}

$B = Join-Path $Root "backups\$ID"
$already = Sh 'if [ -f /data/linux/.deployed ]; then echo yes; else echo no; fi'

if ($DryRun) {
    Say ('DRY RUN: everything above passed. Would now: back up recovery, push debian.img, write recovery' + $(if ($Default) { ', back up + write boot' } else { '' }))
    Write-Host 'Nothing was written.'
    exit 0
}

# Backup recovery
New-Item -ItemType Directory -Force -Path $B | Out-Null

$RecBak = Join-Path $B 'recovery.img'

if (-not (Test-Path $RecBak)) {
    if ($already -eq 'yes') {
        Write-Host 'WARNING: already deployed earlier, no original recovery backup for this unit'
    }
    else {
        Say "backing up original recovery -> $RecBak"

        Sh 'dd if=/dev/block/mmcblk0p6 of=/data/local/tmp/part.img bs=1048576' | Out-Null

        Pull '/data/local/tmp/part.img' $RecBak
        Sh 'rm -f /data/local/tmp/part.img' | Out-Null

        if ((Get-Item $RecBak).Length -ne 33554432) {
            Remove-Item $RecBak
            Die 'backup size wrong'
        }

        "$(Sha $RecBak)  recovery.img`n" |
            Set-Content -NoNewline -Encoding ascii "$RecBak.sha256"

        Set-ItemProperty $RecBak -Name IsReadOnly -Value $true
    }
}

# Firmware
Say 'firmware from this tablet Android (wifi/bt)'

$fw = Join-Path $env:TEMP 'rk3288-fw'
New-Item -ItemType Directory -Force -Path $fw | Out-Null

$Firmware = Join-Path $fw 'BCM43430A1.hcd'

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'

& $script:adb pull /system/vendor/firmware/bcm43438a1.hcd $Firmware 2>$null | Out-Null
$firmwareCode = $LASTEXITCODE

$ErrorActionPreference = $old

if ($firmwareCode -ne 0) {
    Write-Host 'WARNING: firmware pull failed; continuing without this optional firmware.'
}

Sh 'mkdir -p /data/linux/firmware' | Out-Null

if (Test-Path $Firmware) {
    Put $Firmware '/data/linux/firmware/'
}

# Push Debian
Say 'pushing debian.img (this takes a few minutes)'

$T = Join-Path $env:TEMP 'rk3288-debian.img'

$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'

& $zstd -d -f -q $Zst -o $T
$zstdCode = $LASTEXITCODE

$ErrorActionPreference = $old

if ($zstdCode -ne 0) {
    Die 'zstd failed'
}

$SZ = (Get-Item $T).Length

Put $T '/data/linux/debian.img.tmp'

if ((Sh 'stat -c %s /data/linux/debian.img.tmp') -ne "$SZ") {
    Die 'pushed size differs from local size'
}

Sh 'mv /data/linux/debian.img.tmp /data/linux/debian.img && touch /data/linux/.deployed && sync' | Out-Null

Remove-Item $T

# Write partition
function WritePart($img, $partNum) {
    $N = (Get-Item $img).Length
    $blocks = [math]::Ceiling($N / 1048576)

    Put $img '/data/local/tmp/boot-linux.img'

    Sh "dd if=/data/local/tmp/boot-linux.img of=/dev/block/mmcblk0p$partNum bs=1048576; sync; rm /data/local/tmp/boot-linux.img" | Out-Null

    Sh "dd if=/dev/block/mmcblk0p$partNum of=/data/local/tmp/rb.img bs=1048576 count=$blocks" | Out-Null

    $rb = Join-Path $env:TEMP 'rk3288-readback.img'

    Pull '/data/local/tmp/rb.img' $rb
    Sh 'rm -f /data/local/tmp/rb.img' | Out-Null

    $bytes = [IO.File]::ReadAllBytes($rb)

    $sha = [Security.Cryptography.SHA256]::Create()

    try {
        $got = ([BitConverter]::ToString($sha.ComputeHash($bytes, 0, [int]$N)) -replace '-', '').ToLower()
    }
    finally {
        $sha.Dispose()
    }

    Remove-Item $rb

    return ($got -eq (Sha $img))
}

# Recovery write
Say 'writing recovery (Linux boot image) and verifying by read-back'

if (-not (WritePart $BootImg 6)) {
    Die "recovery read-back mismatch! restore with the backup in $B (Loader mode if needed)"
}

"$(Get-Date -Format u) deployed" | Add-Content (Join-Path $B 'deploy.log')

# Default boot
if ($Default) {
    Say 'making Linux the default boot'

    if ((Sh 'readlink /dev/block/platform/*/by-name/boot') -ne '/dev/block/mmcblk0p5') {
        Die 'boot is not mmcblk0p5'
    }

    if ((Sh 'cat /sys/block/mmcblk0/mmcblk0p5/size') -ne '65536') {
        Die 'boot partition size is not 65536 sectors'
    }

    $have = Sh 'if [ -f /data/linux/.default-boot ]; then echo yes; else echo no; fi'

    if ($have -eq 'yes') {
        Write-Host 'already default-booting Linux: keeping existing original-boot backup'
    }
    else {
        $BootBak = Join-Path $B 'boot.img'

        if (-not (Test-Path $BootBak)) {
            Sh 'dd if=/dev/block/mmcblk0p5 of=/data/local/tmp/part.img bs=1048576' | Out-Null

            Pull '/data/local/tmp/part.img' $BootBak
            Sh 'rm -f /data/local/tmp/part.img' | Out-Null

            if ((Get-Item $BootBak).Length -ne 33554432) {
                Remove-Item $BootBak
                Die 'boot backup size wrong'
            }

            "$(Sha $BootBak)  boot.img`n" |
                Set-Content -NoNewline -Encoding ascii "$BootBak.sha256"

            Set-ItemProperty $BootBak -Name IsReadOnly -Value $true
        }

        Put $BootBak '/data/linux/android-boot.img'
        Put "$BootBak.sha256" '/data/linux/android-boot.img.sha256'
    }

    if (-not (WritePart $BootImg 5)) {
        Die "boot read-back mismatch! restore with the backup in $B (Loader mode if needed)"
    }

    Sh 'touch /data/linux/.default-boot' | Out-Null

    "$(Get-Date -Format u) default-boot enabled" |
        Add-Content (Join-Path $B 'deploy.log')

    Say 'OK. Linux is now the default boot.'
    Write-Host 'Android can be restored with android-boot, then reboot.'

    if ($Boot) {
        $old = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $script:adb reboot
        $ErrorActionPreference = $old
    }
}
else {
    Say 'OK. Android is untouched.'
    Write-Host 'Boot Linux with: adb reboot recovery'

    if ($Boot) {
        $old = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $script:adb reboot recovery
        $ErrorActionPreference = $old
    }
}
