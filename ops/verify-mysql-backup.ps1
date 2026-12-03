param(
    [string]$MampMySql = 'C:\MAMP\bin\mysql',
    [ValidateRange(1024, 65532)]
    [int]$RestorePort = 33201,
    [switch]$BackupOnly,
    [switch]$RestoreLatest
)

$ErrorActionPreference = 'Stop'
$project = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
$mysql = Join-Path $MampMySql 'bin\mysql.exe'
$dump = Join-Path $MampMySql 'bin\mysqldump.exe'
$admin = Join-Path $MampMySql 'bin\mysqladmin.exe'
$sourceClient = Join-Path $project 'infrastructure/local/mysql/client.ini'
function Invoke-Query([string]$Client, [int]$Port, [string]$Sql) {
    $rows = & $mysql "--defaults-extra-file=$Client" "--port=$Port" '--connect-timeout=3' '--batch' '--skip-column-names' "--execute=$Sql" 2>$null
    if ($LASTEXITCODE) { throw "MySQL verification query failed on port $Port." }
    return $rows
}

if ($BackupOnly -and $RestoreLatest) { throw 'Choose either backup or restore.' }
$repository = Join-Path $project 'backups/mysql'
if ($RestoreLatest) {
    $latest = Get-ChildItem -LiteralPath $repository -Directory | Sort-Object Name -Descending | Where-Object {
        $_.Name -match '^[0-9]{8}-[0-9]{6}-[a-f0-9]{6}$' -and
        ((Test-Path -LiteralPath (Join-Path $_.FullName 'backup.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'verification.json')))
    } | Select-Object -First 1
    if (!$latest) { throw 'Create a checksummed backup before restoring.' }
    $backupId = $latest.Name
    $backupPath = $latest.FullName
    $metadataPath = Join-Path $backupPath 'backup.json'
    if (!(Test-Path -LiteralPath $metadataPath)) { $metadataPath = Join-Path $backupPath 'verification.json' }
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    $archive = Join-Path $backupPath 'site_reliability_lab.sql'
    $hash = [string]$metadata.sha256
    $backupTime = ([datetime]$metadata.snapshotAt).ToUniversalTime()
    $backupSeconds = $metadata.backupSeconds
    if ($metadata.backupId -ne $backupId -or $hash -notmatch '^[a-fA-F0-9]{64}$' -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $hash) {
        throw 'The latest backup failed its checksum or identity check.'
    }
} else {
    $role = Invoke-Query $sourceClient 33101 'SELECT @@server_id, @@global.super_read_only'
    if ($role -ne ('1' + [char]9 + '0')) { throw 'The expected writable lab primary was not available.' }
    $backupId = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $backupPath = (New-Item -ItemType Directory -Path (Join-Path $repository $backupId) -Force).FullName
    $stage = Join-Path $backupPath 'site_reliability_lab.sql.partial'
    $archive = Join-Path $backupPath 'site_reliability_lab.sql'
    $backupTime = [DateTime]::UtcNow
    $timer = [Diagnostics.Stopwatch]::StartNew()
    & $dump "--defaults-extra-file=$sourceClient" '--port=33101' '--single-transaction' '--quick' '--skip-lock-tables' '--set-gtid-purged=OFF' '--hex-blob' '--no-tablespaces' "--result-file=$stage" 'site_reliability_lab' 2>$null
    if ($LASTEXITCODE -or !(Test-Path -LiteralPath $stage) -or (Get-Item -LiteralPath $stage).Length -eq 0) { throw 'The consistent MySQL dump failed.' }
    Move-Item -LiteralPath $stage -Destination $archive
    $backupSeconds = [math]::Round($timer.Elapsed.TotalSeconds,2)
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    [IO.File]::WriteAllText((Join-Path $backupPath 'sha256.txt'), "$hash  site_reliability_lab.sql" + [Environment]::NewLine)
    $metadata = [ordered]@{
        backupId = $backupId
        snapshotAt = $backupTime.ToString('o')
        sha256 = $hash
        backupSeconds = $backupSeconds
        bytes = (Get-Item -LiteralPath $archive).Length
    } | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $backupPath 'backup.json'), $metadata, [Text.UTF8Encoding]::new($false))
    if ($BackupOnly) { $metadata; return }
}
if ($RestorePort -in (33101..33104) -or (Get-NetTCPConnection -State Listen -LocalPort $RestorePort -ErrorAction SilentlyContinue)) {
    throw "The isolated restore port $RestorePort is reserved or already occupied."
}
$restoreId = $backupId + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$restoreRoot = Join-Path $project "infrastructure/local/mysql-restore/$restoreId"

$restoreTimer = [Diagnostics.Stopwatch]::StartNew()
$restoreClient = Join-Path $restoreRoot 'client.ini'
try {
    & (Join-Path $PSScriptRoot 'start-mamp-mysql.ps1') -MampMySql $MampMySql -DataRoot $restoreRoot -Nodes 1 -PortBase ($RestorePort - 1)
    $identity = Invoke-Query $restoreClient $RestorePort "SELECT @@port, REPLACE(@@datadir, CHAR(92), '/')"
    $expected = (Join-Path $restoreRoot 'mysql-1/data').Replace('\','/')
    $actualPort, $actualPath = $identity -split [char]9, 2
    if ($actualPort -ne "$RestorePort" -or ![string]::Equals($actualPath.TrimEnd('/'), $expected, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The restore instance does not match the isolated data directory.'
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $hash) { throw 'Backup checksum mismatch.' }
    Invoke-Query $restoreClient $RestorePort 'CREATE DATABASE site_reliability_lab CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci' | Out-Null
    $import = Start-Process -FilePath $mysql -ArgumentList @("--defaults-extra-file=""$restoreClient""", "--port=$RestorePort", '--database=site_reliability_lab', '--binary-mode') -RedirectStandardInput $archive -RedirectStandardError (Join-Path $backupPath 'restore-error.log') -WindowStyle Hidden -Wait -PassThru
    if ($import.ExitCode) { throw 'The isolated SQL import failed. See restore-error.log in the backup directory.' }

    $tables = @(Invoke-Query $restoreClient $RestorePort 'SHOW TABLES FROM site_reliability_lab')
    foreach ($required in 'users','migrations','infrastructure_assets','personal_access_tokens') {
        if ($required -notin $tables) { throw "Missing required restored table: $required." }
    }
    foreach ($table in $tables) {
        if ($table -notmatch '^[a-z0-9_]+$') { throw 'Unexpected restored table name.' }
        $check = @(Invoke-Query $restoreClient $RestorePort "CHECK TABLE site_reliability_lab.$table")
        if (!($check -match "\tstatus\tOK$")) { throw "Integrity check failed on restored table $table." }
    }
    $report = [ordered]@{
        backupId = $backupId
        snapshotAt = $backupTime.ToString('o')
        verifiedAt = [DateTime]::UtcNow.ToString('o')
        sourcePort = 33101
        restorePort = $RestorePort
        sha256 = $hash
        bytes = (Get-Item -LiteralPath $archive).Length
        backupSeconds = $backupSeconds
        restoreSeconds = [math]::Round($restoreTimer.Elapsed.TotalSeconds,2)
        verifiedTables = $tables.Count
        restoredUsers = [int](Invoke-Query $restoreClient $RestorePort 'SELECT COUNT(*) FROM site_reliability_lab.users')
        restoredAssets = [int](Invoke-Query $restoreClient $RestorePort 'SELECT COUNT(*) FROM site_reliability_lab.infrastructure_assets')
    }
    $json = $report | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $backupPath 'verification.json'), $json, [Text.UTF8Encoding]::new($false))
    $json
} finally {
    $listener = Get-NetTCPConnection -State Listen -LocalAddress 127.0.0.1 -LocalPort $RestorePort -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($listener -and (Test-Path -LiteralPath $restoreClient)) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
        $config = Join-Path $restoreRoot 'mysql-1\my.ini'
        if ($process.CommandLine -like "*$config*") {
            & $admin "--defaults-extra-file=$restoreClient" "--port=$RestorePort" '--connect-timeout=3' shutdown 2>$null
            if ($LASTEXITCODE) { Write-Warning 'The isolated restore server could not be stopped cleanly.' }
        }
    }
}
