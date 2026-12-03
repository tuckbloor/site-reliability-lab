param(
    [Parameter(Mandatory)]
    [ValidateSet('start', 'stop', 'restart', 'rolling_restart')]
    [string]$Action,

    [ValidateSet('web-1', 'web-2', 'web-3', 'web-4', 'lb-1', 'lb-2')]
    [string]$Target
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$ports = [ordered]@{ 'web-1'=38181; 'web-2'=38182; 'web-3'=38183; 'web-4'=38184; 'lb-1'=38081; 'lb-2'=38082 }

function Test-Ready([int]$Port) {
    try {
        $response = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/ready" -TimeoutSec 3
        return $response.ready -eq $true
    } catch {
        return $false
    }
}

function Assert-Ready([int]$Port) {
    for ($i = 0; $i -lt 16; $i++) {
        if (Test-Ready $Port) { return }
        Start-Sleep -Seconds 1
    }
    throw "Readiness failed at lab port $Port."
}

function Assert-Capacity([string]$Server) {
    $otherWeb = @($ports.Keys | Where-Object { $_.StartsWith('web-') -and $_ -ne $Server -and (Test-Ready $ports[$_]) })
    $otherBalancers = @($ports.Keys | Where-Object { $_.StartsWith('lb-') -and $_ -ne $Server -and (Test-Ready $ports[$_]) })
    if ($otherWeb.Count -lt 2 -or $otherBalancers.Count -lt 1) {
        throw 'Guardrail: at least two other ready web replicas and one ready load balancer must remain.'
    }
}

function Invoke-ServerAction([string]$Verb, [string]$Server) {
    if ($Server -notin $ports.Keys) { throw 'The server is outside the lab allowlist.' }
    Assert-Ready 38080
    if ($Verb -in @('stop', 'restart')) { Assert-Capacity $Server }

    switch ($Verb) {
        'start' { docker compose start $Server }
        'stop' { docker compose stop -t 10 $Server }
        'restart' { docker compose restart -t 10 $Server }
    }
    if ($LASTEXITCODE) { throw "Compose could not $Verb $Server." }

    if ($Verb -eq 'stop') {
        $running = @(docker compose ps --status running --services)
        if ($LASTEXITCODE -or $Server -in $running) { throw "$Server did not stop." }
    } else {
        Assert-Ready $ports[$Server]
    }

    Assert-Ready 38080
    Write-Output "$Verb $Server verified through the gateway."
}

if ($Action -eq 'rolling_restart') {
    if ($Target) { throw 'Rolling restart targets all four web replicas.' }
    foreach ($node in 1..4) { Assert-Ready $ports["web-$node"] }
    foreach ($node in 1..4) { Invoke-ServerAction 'restart' "web-$node" }
} else {
    if (!$Target) { throw 'Select one lab server.' }
    Invoke-ServerAction $Action $Target
}
