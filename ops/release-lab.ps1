param(
    [switch]$Rollback,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$statePath = Join-Path (Get-Location) 'infrastructure/local/release.json'
$compose = @('compose', '-f', 'compose.yaml', '-f', 'compose.k8s.yaml')

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE) { throw "Docker operation failed: $($args[0])." }
}

function Test-LabHttp([int]$Port, [string]$Path, [string]$Instance = '') {
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        try {
            $r = Invoke-WebRequest -Uri "http://127.0.0.1:$Port$Path" -UseBasicParsing -TimeoutSec 3
            $servedBy = [string]($r.Headers['X-Lab-Instance'] | Select-Object -First 1)
            if ($r.StatusCode -eq 200 -and (!$Instance -or $servedBy -eq $Instance)) { return }
        } catch {
            # A starting replica may not accept requests immediately.
        }
        Start-Sleep -Seconds 1
    }
    throw "HTTP verification failed on port $Port for $Path."
}

$previous = (Invoke-Docker inspect --format '{{.Image}}' site-reliability-web-1-1).Trim()
if ($previous -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Could not identify the current application image.' }

if ($Rollback) {
    if (!(Test-Path -LiteralPath $statePath)) { throw 'No previous verified release is recorded.' }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    if ($state.current -ne $previous -or $state.previous -notmatch '^sha256:[a-f0-9]{64}$') {
        throw 'The running image differs from the last recorded release.'
    }
    Invoke-Docker tag $state.previous site-reliability-lab:local
} elseif (!$SkipBuild) {
    Invoke-Docker build -t site-reliability-lab:local .
}
$next = (Invoke-Docker image inspect --format '{{.Id}}' site-reliability-lab:local).Trim()
if ($next -notmatch '^sha256:[a-f0-9]{64}$') { throw 'The target image is unavailable.' }

Invoke-Docker tag $previous ('site-reliability-lab:retained-' + $previous.Substring(7,16))
Invoke-Docker tag $next ('site-reliability-lab:retained-' + $next.Substring(7,16))

function Deploy-Lab {
    & (Join-Path $PSScriptRoot 'deploy-k8s.ps1')
    if ($LASTEXITCODE) { throw 'Kubernetes deployment failed.' }

    foreach ($node in 1..4) {
        Invoke-Docker @compose up -d --no-deps "web-$node"
        Test-LabHttp (38180 + $node) '/up' "web-$node"
    }

    foreach ($node in 1..2) {
        Invoke-Docker @compose restart "lb-$node"
        Test-LabHttp (38080 + $node) '/up'
    }

    Invoke-Docker @compose up -d observer
    Test-LabHttp 38080 '/'
}

try {
    Deploy-Lab
} catch {
    if ($next -ne $previous) {
        Write-Warning 'Release verification failed. Restoring the previously running image.'
        Invoke-Docker tag $previous site-reliability-lab:local
        Deploy-Lab
    }
    throw
}

if ($next -ne $previous) {
    [ordered]@{
        current = $next
        previous = $previous
        verifiedAt = [DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding utf8NoBOM
}
Write-Output "Verified lab release $($next.Substring(7,16))"
