param([string]$MampMySql = 'C:\MAMP\bin\mysql')
$ErrorActionPreference = 'Stop'
$project = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
$verified = Get-ChildItem -LiteralPath (Join-Path $project 'backups/mysql') -Directory |
    Sort-Object Name -Descending |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'verification.json') } |
    Select-Object -First 1
if (!$verified) { throw 'Run the verified backup drill first.' }
$proof = Get-Content -LiteralPath (Join-Path $verified.FullName 'verification.json') -Raw | ConvertFrom-Json
$archive = Join-Path $verified.FullName 'site_reliability_lab.sql'
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $proof.sha256) { throw 'Backup checksum mismatch.' }

$mysql = Join-Path $MampMySql 'bin\mysql.exe'
$admin = Join-Path $MampMySql 'bin\mysqladmin.exe'
$writer = 33211
$replica = 33212
$ports = @($writer, $replica)
if (Get-NetTCPConnection -State Listen -LocalPort $ports -ErrorAction SilentlyContinue) { throw 'An isolated drill port is occupied.' }
$id = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$root = Join-Path $project "infrastructure/local/mysql-promotion/$id"
$client = Join-Path $root 'client.ini'
$replicationPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16))

function Query([int]$Port, [string]$Sql) {
    if ($Port -notin $ports) { throw 'Refusing to query outside the drill.' }
    $rows = $Sql | & $mysql "--defaults-extra-file=$client" "--port=$Port" '--connect-timeout=3' '--batch' '--raw' '--skip-column-names' 2>$null
    if ($LASTEXITCODE) { throw "Isolated SQL query failed on port $Port." }
    return $rows
}

function Stop-DrillNode([int]$Port) {
    if ($Port -notin $ports) { throw 'Refusing to stop a server outside the drill.' }
    $listener = Get-NetTCPConnection -State Listen -LocalAddress 127.0.0.1 -LocalPort $Port -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$listener) { return }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
    $config = Join-Path $root "mysql-$($Port - 33210)\my.ini"
    if ($process.CommandLine -notlike "*$config*") { throw "Port $Port is not owned by this drill." }
    & $admin "--defaults-extra-file=$client" "--port=$Port" '--connect-timeout=3' shutdown 2>$null
    if ($LASTEXITCODE) { throw "Could not stop isolated MySQL on port $Port." }
    $stopping = Get-Process -Id $listener.OwningProcess -ErrorAction SilentlyContinue
    if ($stopping) { $stopping | Wait-Process -Timeout 25 }
}

function Follow([int]$Follower, [int]$Source) {
    if ($Source -notin $ports) { throw 'Refusing to use a source outside the drill.' }
    Query $Follower "CHANGE MASTER TO MASTER_HOST='127.0.0.1', MASTER_PORT=$Source, MASTER_USER='sre_rehearsal', MASTER_PASSWORD='$replicationPassword', MASTER_AUTO_POSITION=1; START SLAVE;" | Out-Null
}

function Wait-ForPosition([int]$Follower, [int]$Source) {
    $position = ((Query $Source 'SELECT @@global.gtid_executed;') -join '') -replace '\s', ''
    if ($position -notmatch '^[a-fA-F0-9,:-]+$') { throw 'Unexpected drill GTID position.' }
    if ((Query $Follower "SELECT WAIT_FOR_EXECUTED_GTID_SET('$position', 12);") -ne '0') {
        throw "MySQL port $Follower did not reach the captured replication position."
    }
}

try {
    & (Join-Path $PSScriptRoot 'start-mamp-mysql.ps1') -MampMySql $MampMySql -DataRoot $root -Nodes @(1,2) -PortBase 33210
    foreach ($port in $ports) {
        Query $port "SET SESSION sql_log_bin=0; CREATE USER 'sre_rehearsal'@'127.0.0.1' IDENTIFIED BY '$replicationPassword'; GRANT REPLICATION SLAVE ON *.* TO 'sre_rehearsal'@'127.0.0.1';" | Out-Null
    }
    Follow $replica $writer
    Query $replica 'SET GLOBAL super_read_only=ON;' | Out-Null
    Query $writer 'CREATE DATABASE site_reliability_lab CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | Out-Null
    $import = Start-Process -FilePath $mysql -ArgumentList @("--defaults-extra-file=""$client""", "--port=$writer", '--database=site_reliability_lab', '--binary-mode') -RedirectStandardInput $archive -RedirectStandardError (Join-Path $root 'restore-error.log') -WindowStyle Hidden -Wait -PassThru
    if ($import.ExitCode) { throw 'The drill could not load the verified backup.' }

    Query $writer 'CREATE DATABASE sre_promotion_drill; CREATE TABLE sre_promotion_drill.markers (id INT PRIMARY KEY); INSERT INTO sre_promotion_drill.markers VALUES (1);' | Out-Null
    Wait-ForPosition $replica $writer
    if ([int](Query $replica 'SELECT COUNT(*) FROM site_reliability_lab.migrations;') -lt 1 -or (Query $replica 'SELECT COUNT(*) FROM sre_promotion_drill.markers;') -ne '1') {
        throw 'The isolated replica did not receive the restored data and baseline write.'
    }

    $timer = [Diagnostics.Stopwatch]::StartNew()
    Query $writer 'SET GLOBAL super_read_only=ON;' | Out-Null
    if ((Query $writer 'SELECT @@global.super_read_only;') -ne '1') { throw 'The isolated writer was not fenced.' }
    Wait-ForPosition $replica $writer
    Stop-DrillNode $writer
    if (Get-NetTCPConnection -State Listen -LocalPort $writer -ErrorAction SilentlyContinue) { throw 'The old writer remains reachable.' }
    Query $replica 'STOP SLAVE; SET GLOBAL super_read_only=OFF; SET GLOBAL read_only=OFF; INSERT INTO sre_promotion_drill.markers VALUES (2);' | Out-Null
    $promotionSeconds = [math]::Round($timer.Elapsed.TotalSeconds,2)

    [IO.File]::WriteAllText((Join-Path $root 'mysql-1/replica'), 'read-only')
    & (Join-Path $PSScriptRoot 'start-mamp-mysql.ps1') -MampMySql $MampMySql -DataRoot $root -Nodes 1 -PortBase 33210
    Follow $writer $replica
    Wait-ForPosition $writer $replica
    if ((Query $writer 'SELECT @@global.super_read_only;') -ne '1' -or (Query $writer 'SELECT COUNT(*) FROM sre_promotion_drill.markers;') -ne '2') {
        throw 'The former writer did not rejoin read-only and receive the promoted write.'
    }

    $report = [ordered]@{
        drillId = $id
        backupId = $proof.backupId
        verifiedAt = [DateTime]::UtcNow.ToString('o')
        oldWriterPort = $writer
        promotedWriterPort = $replica
        promotionSeconds = $promotionSeconds
        formerPrimaryRejoinedReadOnly = $true
    } | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $root 'verification.json'), $report, [Text.UTF8Encoding]::new($false))
    $report
} finally {
    foreach ($port in $ports) { Stop-DrillNode $port }
}
