param([string]$MampMySql = 'C:\MAMP\bin\mysql')

$ErrorActionPreference = 'Stop'
$mysql = Join-Path $MampMySql 'bin\mysql.exe'
$client = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\infrastructure\local\mysql\client.ini')).FullName

function Invoke-LabQuery([int]$Port, [string]$Sql) {
    $result = & $mysql "--defaults-extra-file=$client" "--port=$Port" '--connect-timeout=3' '--batch' '--raw' '--skip-column-names' "--execute=$Sql" 2>$null
    if ($LASTEXITCODE) { throw "MySQL query failed on port $Port." }
    return $result
}

$primary = Invoke-LabQuery 33101 'SELECT @@server_id, @@global.super_read_only'
if ($primary -ne ('1' + [char]9 + '0')) { throw 'Expected MySQL 1 to be the writable primary.' }
$gtid = ((Invoke-LabQuery 33101 'SELECT @@global.gtid_executed') -join '') -replace '\s', ''
if (!$gtid -or $gtid -notmatch '^[0-9a-fA-F,:-]+$') { throw 'Unexpected or empty primary GTID set.' }

foreach ($node in 2..4) {
    $port = 33100 + $node
    $replica = Invoke-LabQuery $port 'SELECT @@server_id, @@global.super_read_only'
    if ($replica -ne ("$node" + [char]9 + '1')) { throw "MySQL $node is not the expected read-only replica." }
    $wait = Invoke-LabQuery $port "SELECT WAIT_FOR_EXECUTED_GTID_SET('$gtid', 4)"
    if ($wait -ne '0') { throw "MySQL $node did not apply the captured primary position." }
    Write-Output "MySQL $node (port $port) applied the captured primary GTID set and remains read-only."
}
Write-Output 'Promotion preflight passed. No roles or application endpoints changed.'
