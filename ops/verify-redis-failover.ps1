$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$origin = [uri]'http://127.0.0.1:38080'
$nodes = @{ '10.253.251.11' = 'redis'; '10.253.251.12' = 'redis-replica-1'; '10.253.251.13' = 'redis-replica-2' }
$env:LAB_SMOKE_EMAIL = "redis-drill-$([guid]::NewGuid().ToString('N'))@example.test"
$env:LAB_SMOKE_PASSWORD = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))

function Current-Writer {
    $address = @(docker compose exec -T redis-sentinel-1 redis-cli --raw -p 26379 SENTINEL get-master-addr-by-name sre-cache)
    if ($LASTEXITCODE -or $address.Count -ne 2 -or !$nodes.ContainsKey([string] $address[0]) -or $address[1] -ne '6379') {
        throw 'Sentinel did not name a known lab Redis writer.'
    }
    return $nodes[[string] $address[0]]
}

function Wait-Ready {
    for ($attempt = 0; $attempt -lt 36; $attempt++) {
        try {
            $r = Invoke-RestMethod -Uri ([uri]::new($origin, '/ready')) -TimeoutSec 2
            if ($r.ready) { return }
        } catch {
            # The writer router fails closed until a replicated primary is ready.
        }
        Start-Sleep -Milliseconds 800
    }
    throw 'The gateway did not recover after the Redis failover.'
}

Wait-Ready
$oldWriter = Current-Writer
$quorum = docker compose exec -T redis-sentinel-1 redis-cli -p 26379 SENTINEL CKQUORUM sre-cache
if ($LASTEXITCODE -or $quorum -notmatch '^OK 3 usable Sentinels') { throw 'Expected three healthy Sentinel voters.' }
$stopped = $false
try {
    docker compose exec -T -e LAB_SMOKE_EMAIL -e LAB_SMOKE_PASSWORD web-1 php artisan tinker --no-interaction --execute 'App\Models\User::query()->create(["name" => "Redis failover verification", "email" => env("LAB_SMOKE_EMAIL"), "password" => env("LAB_SMOKE_PASSWORD")]);'
    if ($LASTEXITCODE) { throw 'Could not create the temporary verification account.' }

    $loginUri = [uri]::new($origin, '/login')
    $statusUri = [uri]::new($origin, '/monitoring/status')
    $null = Invoke-WebRequest -Uri $loginUri -UseBasicParsing -SessionVariable drillSession -TimeoutSec 8
    $token = $drillSession.Cookies.GetCookies($origin)['XSRF-TOKEN']
    if (!$token) { throw 'The login page did not issue a CSRF cookie.' }
    $login = Invoke-WebRequest -Uri $loginUri -Method Post -UseBasicParsing -WebSession $drillSession -Headers @{
        'X-XSRF-TOKEN' = [uri]::UnescapeDataString($token.Value)
    } -Body @{ email = $env:LAB_SMOKE_EMAIL; password = $env:LAB_SMOKE_PASSWORD } -TimeoutSec 8
    if ($login.BaseResponse.RequestMessage.RequestUri.AbsolutePath -ne '/dashboard') { throw 'The temporary account did not reach the dashboard.' }

    $before = Invoke-RestMethod -Uri $statusUri -WebSession $drillSession -Headers @{ Accept = 'application/json' } -TimeoutSec 12
    if ($before.visitor.name -ne 'Redis failover verification' -or !$before.services.redis.online) { throw 'The baseline signed-in Redis check failed.' }
    Start-Sleep -Seconds 2
    $timer = [Diagnostics.Stopwatch]::StartNew()
    docker compose stop -t 2 $oldWriter | Out-Null
    if ($LASTEXITCODE) { throw 'Could not stop the known Redis writer.' }
    $stopped = $true
    Wait-Ready
    $elapsed = [math]::Round($timer.Elapsed.TotalSeconds, 2)
    $newWriter = Current-Writer
    if ($newWriter -eq $oldWriter) { throw 'Sentinel did not promote a new writer.' }
    $after = Invoke-RestMethod -Uri $statusUri -WebSession $drillSession -Headers @{ Accept = 'application/json' } -TimeoutSec 12
    if ($after.visitor.id -ne $before.visitor.id -or $after.visitor.name -ne $before.visitor.name -or !$after.services.redis.online) {
        throw 'The same authenticated Redis session did not survive the promotion.'
    }

    docker compose start $oldWriter | Out-Null
    if ($LASTEXITCODE) { throw 'Could not bring back the former writer.' }
    $stopped = $false
    $rejoined = $false
    for ($i = 0; $i -lt 35; $i++) {
        $role = @(docker compose exec -T redis-sentinel-1 redis-cli -h $oldWriter --raw ROLE 2>$null)
        if ($role.Count -ge 4 -and $role[0] -eq 'slave' -and $role[3] -eq 'connected') {
            $rejoined = $true
            break
        }
        Start-Sleep -Seconds 1
    }
    if (!$rejoined -or (Current-Writer) -ne $newWriter) { throw 'The former writer did not rejoin the promoted writer as a replica.' }

    $report = [ordered]@{
        checkedAt = [DateTime]::UtcNow.ToString('o')
        previousWriter = $oldWriter
        promotedWriter = $newWriter
        secondsUntilGatewayReady = $elapsed
        sameSignedInSession = $true
        formerWriterRejoinedAsReplica = $true
    } | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path (Get-Location) 'infrastructure/local/redis-failover.json'), $report, [Text.UTF8Encoding]::new($false))
    $report
} finally {
    if ($stopped) { docker compose start $oldWriter | Out-Null }
    docker compose exec -T -e LAB_SMOKE_EMAIL web-1 php artisan tinker --no-interaction --execute 'App\Models\User::query()->where("email", env("LAB_SMOKE_EMAIL"))->delete();' | Out-Null
}
