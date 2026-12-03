$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')

$env:GH_PROMPT_DISABLED = '1'
$env:GIT_TERMINAL_PROMPT = '0'
$env:GCM_INTERACTIVE = 'Never'
$repository = 'tuckbloor/site-reliability-lab'
$comment = ([string]$env:LAB_RELEASE_COMMENT).Trim()
if (!$comment -or $comment.Length -gt 160 -or $comment -match '[\x00-\x1f\x7f]') {
    Write-Output 'Release result: Enter a one-line comment up to 160 characters.'
    exit 1
}

function Invoke-Git {
    & git @args
    if ($LASTEXITCODE) { throw 'A Git operation failed; see the worker log.' }
}

if ((Invoke-Git branch --show-current) -ne 'main' -or
    (Invoke-Git remote get-url --push origin) -notmatch '^https://github\.com/tuckbloor/site-reliability-lab(?:\.git)?$') {
    Write-Output 'Release result: Publish requires main in the approved private lab repository.'
    exit 1
}
$private = gh api "repos/$repository" --jq '.private'
if ($LASTEXITCODE -or $private -ne 'true') {
    Write-Output 'Release result: The worker could not verify the approved private GitHub repository.'
    exit 1
}

$local = (New-Item -ItemType Directory -Path 'infrastructure/local/ci-releases' -Force).FullName
$pending = Join-Path $local 'pending-push.json'
$head = Invoke-Git rev-parse HEAD
$remote = ((Invoke-Git ls-remote --exit-code origin refs/heads/main) -split '\s+')[0]
if ($head -ne $remote) {
    $retry = if (Test-Path -LiteralPath $pending) { Get-Content -LiteralPath $pending -Raw | ConvertFrom-Json }
    if (!$retry -or $retry.commit -ne $head -or $retry.base -ne $remote -or
        $retry.comment -ne $comment -or @(Invoke-Git status --porcelain).Count -gt 0) {
        Write-Output 'Release result: Local main differs from GitHub. Sync the checkout before publishing.'
        exit 1
    }
    $commit = $head
} else {
    if (@(Invoke-Git diff --cached --name-only).Count -gt 0) {
        Write-Output 'Release result: Git already has staged changes. Clear or commit them before publishing.'
        exit 1
    }

    $paths = @((Invoke-Git ls-files --modified --deleted --others --exclude-standard) | Sort-Object -Unique)
    foreach ($path in $paths) {
        if ($path -notmatch '^[A-Za-z0-9_.@/-]+$' -or
            ($path -notmatch '^(\.github/|app/|bootstrap/|config/|database/|docs/|ops/|public/|resources/|routes/|tests/)' -and
            $path -notmatch '^(\.env\.example|\.dockerignore|\.editorconfig|\.gitattributes|\.gitignore|\.npmrc|Dockerfile|README\.md|artisan|compose(?:\.k8s)?\.yaml|composer\.(json|lock)|components\.json|package(?:-lock)?\.json|phpstan\.neon|phpunit\.xml|pint\.json|pnpm-workspace\.yaml|tsconfig\.json|vite\.config\.ts)$') -or
            $path -match '(?i)(^|/)(\.env($|\.(?!example$))|auth\.json|id_rsa|id_ed25519)|\.(sql|sqlite|sqlite3|pem|key|pfx|p12|ini|exe)$') {
            Write-Output 'Release result: The checkout includes a file outside the approved source set.'
            exit 1
        }
    }

    $committed = $false
    try {
        if ($paths.Count -gt 0) { Invoke-Git add -A -- @paths }
        Invoke-Git diff --cached --check
        $secrets = @(git grep --cached -I -l -E '(-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----|^APP_KEY=base64:[A-Za-z0-9+/=]+|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})' -- .)
        if ($LASTEXITCODE -gt 1 -or $secrets.Count -gt 0) { throw 'Source credential check failed.' }
        Invoke-Git commit --allow-empty -m $comment
        $committed = $true
    } finally {
        if (!$committed -and $paths.Count -gt 0) { Invoke-Git restore --staged -- @paths }
    }

    $commit = Invoke-Git rev-parse HEAD
    [ordered]@{ base = $remote; commit = $commit; comment = $comment } |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $pending -Encoding utf8NoBOM
}

if ($commit -notmatch '^[a-f0-9]{40}$') { throw 'Unexpected release commit.' }
Invoke-Git push origin main
if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending }
Write-Output "Published commit $commit"
$run = $null
for ($i = 0; $i -lt 24; $i++) {
    $payload = gh run list --repo $repository --workflow tests.yml --branch main --event push --commit $commit --limit 1 --json databaseId,headSha
    if ($LASTEXITCODE) { throw 'GitHub CI lookup failed.' }
    $run = @($payload | ConvertFrom-Json) | Where-Object { $_.headSha -eq $commit } | Select-Object -First 1
    if ($run) { break }
    Start-Sleep -Seconds 5
}
if (!$run -or [string]$run.databaseId -notmatch '^\d+$') {
    Write-Output 'Release result: GitHub did not start CI for this commit.'
    exit 1
}
Write-Output "GitHub CI run $($run.databaseId)"
gh run watch $run.databaseId --repo $repository --interval 8 --compact --exit-status
if ($LASTEXITCODE) {
    Write-Output 'Release result: GitHub CI failed. The running lab was not redeployed.'
    exit 1
}

if ((Invoke-Git rev-parse HEAD) -ne $commit -or @(Invoke-Git status --porcelain).Count -gt 0) {
    Write-Output 'Release result: The checkout changed during CI. Deployment was skipped.'
    exit 1
}
$context = (New-Item -ItemType Directory -Path (Join-Path $local $commit) -Force).FullName
$archive = Join-Path $local "$commit.tar"
Invoke-Git archive --format=tar --output=$archive $commit
tar.exe -xf $archive -C $context
if ($LASTEXITCODE) { throw 'Could not materialize the verified source.' }
docker build -q --label "org.opencontainers.image.revision=$commit" -t site-reliability-lab:local $context
if ($LASTEXITCODE) { throw 'The verified release image could not be built.' }
& (Join-Path $PSScriptRoot 'release-lab.ps1') -SkipBuild
exit $LASTEXITCODE
