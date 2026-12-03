$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$context = 'kind-sre-lab'
$namespace = 'site-reliability-lab'

function Invoke-Kube {
    & kubectl --context $context @args
    if ($LASTEXITCODE) { throw 'Kubernetes command failed.' }
}

Invoke-Kube get --raw /readyz | Out-Null
Invoke-Kube create namespace $namespace --dry-run=client -o yaml | kubectl --context $context apply -f -
if ($LASTEXITCODE) { throw 'Could not apply the local lab namespace.' }

Invoke-Kube -n $namespace create secret generic sre-lab-runtime --from-env-file=infrastructure/local/runtime.env --dry-run=client -o yaml | kubectl --context $context apply -f -
if ($LASTEXITCODE) { throw 'Could not apply the Laravel runtime secret.' }

Invoke-Kube -n $namespace create secret generic sre-lab-mysql-monitor --from-file=password=infrastructure/local/mysql/monitor-password --dry-run=client -o yaml | kubectl --context $context apply -f -
if ($LASTEXITCODE) { throw 'Could not apply the database monitor secret.' }

$kind = Join-Path (Get-Location) 'infrastructure/local/tools/kind.exe'
if (!(Test-Path -LiteralPath $kind)) {
    $kind = (Get-Command kind -ErrorAction Stop).Source
}
$imageId = docker image inspect --format '{{.Id}}' site-reliability-lab:local
if ($LASTEXITCODE -or $imageId -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Build the local Laravel image before deployment.' }
$release = 'site-reliability-lab:' + $imageId.Substring(7, 16)
docker tag site-reliability-lab:local $release
if ($LASTEXITCODE) { throw 'Could not tag the Kubernetes release.' }
& $kind load docker-image $release --name sre-lab
if ($LASTEXITCODE) { throw 'Could not load the release into the lab cluster.' }
(Get-Content -LiteralPath 'ops/k8s/app.yaml' -Raw).Replace('site-reliability-lab:local', $release) |
    kubectl --context $context apply -f -
if ($LASTEXITCODE) { throw 'Could not deploy the Kubernetes release.' }
Invoke-Kube -n $namespace rollout status deployment/sre-lab --timeout=65s
Invoke-Kube -n $namespace get pods -l app=sre-lab
