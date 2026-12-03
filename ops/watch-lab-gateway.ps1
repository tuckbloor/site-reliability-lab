param(
    [uri]$ReadinessUrl = 'http://127.0.0.1:38080/ready',
    [ValidateRange(5, 300)]
    [int]$IntervalSeconds = 15,
    [string]$StateDirectory = (Join-Path $PSScriptRoot '..\infrastructure\local\watchdog'),
    [switch]$Once
)

$ErrorActionPreference = 'Stop'
if (!$ReadinessUrl.IsAbsoluteUri -or $ReadinessUrl.Scheme -notin @('http','https') -or $ReadinessUrl.UserInfo) {
    throw 'Provide an absolute HTTP(S) readiness URL without credentials.'
}
$root = (New-Item -ItemType Directory -Path $StateDirectory -Force).FullName
$lock = [IO.File]::Open((Join-Path $root 'watchdog.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$previous = $null
$streak = 0
$incident = $false

try {
    do {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $now = [DateTime]::UtcNow
        $http = 0
        $ready = $false
        try {
            $result = Invoke-WebRequest -Uri $ReadinessUrl -UseBasicParsing -SkipHttpErrorCheck -MaximumRedirection 0 -TimeoutSec 4
            $http = [int]$result.StatusCode
            $ready = $http -eq 200 -and ($result.Content | ConvertFrom-Json).ready -eq $true
        } catch {
            # Connection and non-JSON response failures count as unavailable.
        }

        $streak = if ($previous -eq $ready) { $streak + 1 } else { 1 }
        $previous = $ready
        $event = $null
        if (!$ready -and !$incident -and $streak -ge 2) { $incident = $true; $event = 'opened' }
        if ($ready -and $incident -and $streak -ge 2) { $incident = $false; $event = 'resolved' }

        $sample = [ordered]@{
            checkedAt = $now.ToString('o')
            ready = $ready
            status = $http
            elapsedMs = $timer.ElapsedMilliseconds
            incident = $incident
            event = $event
        } | ConvertTo-Json -Compress

        [IO.File]::AppendAllText((Join-Path $root ('samples-' + $now.ToString('yyyy-MM-dd') + '.jsonl')), $sample + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        if ($event) {
            [IO.File]::AppendAllText((Join-Path $root 'incidents.jsonl'), $sample + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        }
        if ($Once) { $sample; break }
        Start-Sleep -Seconds $IntervalSeconds
    } while ($true)
} finally {
    $lock.Dispose()
}
