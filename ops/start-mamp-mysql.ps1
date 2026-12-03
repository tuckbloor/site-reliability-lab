param(
    [string]$MampMySql = 'C:\MAMP\bin\mysql',
    [string]$DataRoot = (Join-Path $PSScriptRoot '..\infrastructure\local\mysql'),
    [ValidateRange(1, 4)]
    [int[]]$Nodes = (1..4),
    [ValidateRange(1023, 65531)]
    [int]$PortBase = 33100
)

$ErrorActionPreference = 'Stop'
$mysql = Join-Path $MampMySql 'bin\mysql.exe'
$mysqld = Join-Path $MampMySql 'bin\mysqld.exe'
if (!(Test-Path -LiteralPath $mysql) -or !(Test-Path -LiteralPath $mysqld)) {
    throw 'MAMP MySQL binaries are missing.'
}
$root = (New-Item -ItemType Directory -Path $DataRoot -Force).FullName
$clientConfig = Join-Path $root 'client.ini'
if (!(Test-Path -LiteralPath $clientConfig)) {
    $password = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
    [IO.File]::WriteAllLines($clientConfig, @('[client]', 'user=root', "password=$password", 'host=127.0.0.1', 'protocol=tcp'))
} else {
    $password = ((Get-Content -LiteralPath $clientConfig | Select-String '^password=').Line -split '=', 2)[1]
}
if ($password -notmatch '^[0-9A-F]{48}$') {
    throw 'The local MySQL credentials file has an unexpected format.'
}

foreach ($node in $Nodes) {
    $port = $PortBase + $node
    $instance = (New-Item -ItemType Directory -Path (Join-Path $root "mysql-$node") -Force).FullName
    $data = Join-Path $instance 'data'
    $config = Join-Path $instance 'my.ini'
    $ready = Join-Path $instance 'initialized'
    $init = Join-Path $instance 'initialize.sql'

    $listener = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($listener) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
        if ($process.CommandLine -notlike "*$config*") {
            throw "Port $port is already used by another process."
        }
    } else {
        if (!(Test-Path -LiteralPath (Join-Path $data 'mysql'))) {
            $initialize = Start-Process -FilePath $mysqld -ArgumentList @('--no-defaults', '--initialize-insecure', "--basedir=""$MampMySql""", "--datadir=""$data""", "--log-error=""$instance\initialize.log""") -WindowStyle Hidden -Wait -PassThru
            if ($initialize.ExitCode) { throw "MySQL $node initialization failed. See $instance\initialize.log." }
        }
        $options = @(
            '[mysqld]', ('basedir=' + $MampMySql.Replace('\','/')),
            ('datadir=' + $data.Replace('\','/')), 'bind-address=127.0.0.1',
            "port=$port", "server-id=$node", 'skip-name-resolve',
            'log-bin=lab-bin', 'binlog-format=ROW', 'gtid-mode=ON',
            'enforce-gtid-consistency=ON', 'log-slave-updates=ON',
            ('log-error=' + $instance.Replace('\','/') + '/server.log')
        )
        if (Test-Path -LiteralPath (Join-Path $instance 'replica')) {
            $options += @('read-only=ON', 'super-read-only=ON')
        }
        if (!(Test-Path -LiteralPath $ready)) {
            [IO.File]::WriteAllLines($init, @(
                'SET SQL_LOG_BIN=0;',
                "ALTER USER 'root'@'localhost' IDENTIFIED BY '$password';",
                "CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED BY '$password';",
                "GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION;"
            ))
            $options += 'init-file=' + $init.Replace('\','/')
        }
        [IO.File]::WriteAllLines($config, $options)
        Start-Process -FilePath $mysqld -ArgumentList @("--defaults-file=""$config""") -WindowStyle Hidden
    }

    $connected = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        $output = & $mysql "--defaults-extra-file=$clientConfig" "--port=$port" '--connect-timeout=1' '--batch' '--skip-column-names' '--execute=SELECT 1' 2>$null
        if ($LASTEXITCODE -eq 0 -and $output -eq '1') {
            $connected = $true
            break
        }
        Start-Sleep -Seconds 1
    }
    if (!$connected) { throw "MySQL $node did not become ready. See $instance\server.log." }

    [IO.File]::WriteAllText($ready, 'ready')
    if (Test-Path -LiteralPath $init) {
        $normalOptions = Get-Content -LiteralPath $config | Where-Object { $_ -notmatch '^init-file=' }
        [IO.File]::WriteAllLines($config, [string[]]$normalOptions)
        Remove-Item -LiteralPath $init
    }
    Write-Output "MAMP MySQL $node passed SELECT 1 on port $port"
}
