param(
    [string]$MampMySql = 'C:\MAMP\bin\mysql',
    [string]$DataRoot = (Join-Path $PSScriptRoot '..\infrastructure\local\mysql')
)

$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath $DataRoot).FullName
$mysql = Join-Path $MampMySql 'bin\mysql.exe'
$clientConfig = Join-Path $root 'client.ini'
$replicationSecret = Join-Path $root 'replication-password'
if (!(Test-Path -LiteralPath $replicationSecret)) {
    [IO.File]::WriteAllText($replicationSecret, [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24)))
}
$password = [IO.File]::ReadAllText($replicationSecret).Trim()
if ($password -notmatch '^[0-9A-F]{48}$') { throw 'Unexpected replication password format.' }

$password = $password.Substring(0, 32)

function Get-ReplicaStatus([int]$Port) {
    $lines = & $mysql "--defaults-extra-file=$clientConfig" "--port=$Port" '--connect-timeout=2' '--vertical' '--execute=SHOW SLAVE STATUS' 2>$null
    if ($LASTEXITCODE) { throw "Unable to read replication status on port $Port." }
    return $lines
}

function Invoke-LabSql([int]$Port, [string]$Sql) {
    $result = $Sql | & $mysql "--defaults-extra-file=$clientConfig" "--port=$Port" '--connect-timeout=2' '--batch' '--skip-column-names' 2>&1
    if ($LASTEXITCODE) { throw ("MySQL command failed on lab port $Port. " + (($result | Out-String) -replace "[0-9A-Fa-f]{24,}", "[redacted]")) }
    return $result
}

foreach ($node in 1..4) {
    $serverId = Invoke-LabSql (33100 + $node) 'SELECT @@server_id;'
    if ($serverId -ne "$node") { throw "Unexpected MySQL instance on lab port $(33100 + $node)." }
}

Invoke-LabSql 33101 @"
SET SESSION sql_log_bin=0;
CREATE USER IF NOT EXISTS 'sre_replica'@'127.0.0.1' IDENTIFIED BY '$password';
ALTER USER 'sre_replica'@'127.0.0.1' IDENTIFIED BY '$password';
GRANT REPLICATION SLAVE ON *.* TO 'sre_replica'@'127.0.0.1';
"@ | Out-Null
Invoke-LabSql 33101 'CREATE DATABASE IF NOT EXISTS site_reliability_lab CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | Out-Null

foreach ($node in 2..4) {
    $port = 33100 + $node
    $status = @(Get-ReplicaStatus $port)
    $configured = $status -match '^\s*Master_Host:\s+'
    if ($configured) {
        if (!($status -match '^\s*Master_Host:\s+127\.0\.0\.1\s*$') -or !($status -match '^\s*Master_Port:\s+33101\s*$')) {
            throw "MySQL $node already replicates from a different primary."
        }
        if (!($status -match '^\s*Slave_IO_Running:\s+Yes\s*$') -or !($status -match '^\s*Slave_SQL_Running:\s+Yes\s*$')) {
            Invoke-LabSql $port 'START SLAVE;' | Out-Null
        }
    } else {
        Invoke-LabSql $port @"
CHANGE MASTER TO MASTER_HOST='127.0.0.1', MASTER_PORT=33101, MASTER_USER='sre_replica', MASTER_PASSWORD='$password', MASTER_AUTO_POSITION=1;
START SLAVE;
"@ | Out-Null
    }

    $replicating = $false
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        $status = @(Get-ReplicaStatus $port)
        if (($status -match '^\s*Slave_IO_Running:\s+Yes\s*$') -and ($status -match '^\s*Slave_SQL_Running:\s+Yes\s*$')) {
            $schema = Invoke-LabSql $port "SHOW DATABASES LIKE 'site_reliability_lab';"
            if ($schema -eq 'site_reliability_lab') { $replicating = $true; break }
        }
        Start-Sleep -Seconds 1
    }
    if (!$replicating) { throw "MySQL $node did not replicate the primary schema." }

    Invoke-LabSql $port 'SET GLOBAL super_read_only=ON;' | Out-Null
    $instance = Join-Path $root "mysql-$node"
    $config = Join-Path $instance 'my.ini'
    [IO.File]::WriteAllText((Join-Path $instance 'replica'), 'read-only')
    if (!(Select-String -LiteralPath $config -Pattern '^super-read-only=ON$' -Quiet)) {
        [IO.File]::AppendAllLines($config, [string[]]@('read-only=ON', 'super-read-only=ON'))
    }
    Write-Output "MAMP MySQL $node is replicating from MySQL 1 and is read-only."
}

$monitorSecret = Join-Path $root 'monitor-password'
if (!(Test-Path -LiteralPath $monitorSecret)) {
    [IO.File]::WriteAllText($monitorSecret, [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24)))
}
$monitorPassword = [IO.File]::ReadAllText($monitorSecret).Trim()
if ($monitorPassword -notmatch '^[0-9A-F]{48}$') { throw 'Unexpected monitoring password format.' }
Invoke-LabSql 33101 @"
CREATE USER IF NOT EXISTS 'sre_monitor'@'127.0.0.1' IDENTIFIED BY '$monitorPassword';
GRANT REPLICATION CLIENT ON *.* TO 'sre_monitor'@'127.0.0.1';
"@ | Out-Null
