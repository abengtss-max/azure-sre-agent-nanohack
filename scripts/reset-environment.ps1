#Requires -Version 7.0
# Restore the saved release, infrastructure paths and baseline capacity.
param([switch]$ResetProgress)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib-apim.ps1')
. (Join-Path $PSScriptRoot 'lib-dbjob.ps1')
$state = Read-AetherionState
Connect-AetherionCluster $state
$subscription = Get-AetherionStateSubscriptionId $state
$ns = 'aetherion'
$services = @('flight-ops', 'crew-scheduling', 'booking', 'baggage', 'telemetry-ingest', 'gateway')
$goodImage = Get-ExpectedAetherionApplicationImage $state

Write-Host 'Restoring the database path and API front door...' -ForegroundColor Cyan
$rules = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'firewall-rule', 'list', '--resource-group',
    $state.resourceGroup, '--server-name', $state.pgServerName, '--subscription', $subscription) -Operation 'Reading PostgreSQL firewall rules'
if (-not @($rules | Where-Object { $_.name -eq 'AllowAllAzureServices' }).Count) {
    az postgres flexible-server firewall-rule create -g $state.resourceGroup --server-name $state.pgServerName `
        --name AllowAllAzureServices --start-ip-address 0.0.0.0 --end-ip-address 0.0.0.0 --subscription $subscription --only-show-errors | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Restoring the PostgreSQL firewall rule'
    foreach ($service in 'crew-scheduling', 'booking', 'flight-ops', 'baggage') {
        kubectl delete pod -n $ns -l app=$service --wait=$false | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Reconnecting '$service' to PostgreSQL"
    }
}
$policy = '<policies><inbound><base /></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>'
if (-not (Set-AetherionApimProductPolicy -ResourceGroup $state.resourceGroup -ApimName $state.apimName -PolicyXml $policy)) {
    throw 'APIM reset failed. The backend override may persist; the environment is not healthy.'
}

Write-Host 'Restoring releases, limits and autoscaler headroom...' -ForegroundColor Cyan
foreach ($service in $services) {
    kubectl set image deploy/$service -n $ns "$service=$goodImage" | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Restoring the '$service' image"
    kubectl set resources deploy/$service -n $ns -c $service --requests=cpu=100m,memory=128Mi --limits=cpu=500m,memory=256Mi | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Restoring '$service' resource limits"
    kubectl delete deploy "$service-v2" -n $ns --ignore-not-found | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Removing the '$service' canary"
}
foreach ($override in @(@{ Service = 'crew-scheduling'; Name = 'PG_POOL_MAX' }, @{ Service = 'booking'; Name = 'REDIS_HOST' })) {
    kubectl set env deploy/$($override.Service) -n $ns "$($override.Name)-" | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Clearing the '$($override.Name)' override"
}
foreach ($hpa in @(@{ Name = 'booking'; Maximum = 6 }, @{ Name = 'crew-scheduling'; Maximum = 3 })) {
    $patch = @{ spec = @{ minReplicas = 2; maxReplicas = $hpa.Maximum } } | ConvertTo-Json -Compress
    kubectl patch hpa $hpa.Name -n $ns --type=merge -p $patch | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Restoring the '$($hpa.Name)' autoscaler"
}
foreach ($service in $services) {
    kubectl rollout status deploy/$service -n $ns --timeout=180s | Out-Null
    Assert-AetherionCommand $LASTEXITCODE "Waiting for '$service' recovery"
}
if (-not (Invoke-AetherionDbSql -State $state -Sql 'CREATE INDEX IF NOT EXISTS idx_crew_roster_duty ON crew_roster (assigned, flight_no, crew_member);' -Name 'reset-crew-index')) {
    throw 'The crew roster index was not restored. Reset is incomplete.'
}
& (Join-Path $PSScriptRoot 'deploy-loadgen.ps1') -Mode normal
Assert-AetherionCommand $LASTEXITCODE 'Returning load to normal'

if ($ResetProgress) {
    kubectl delete configmap aetherion-progress -n $ns --ignore-not-found | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Clearing challenge progress'
    kubectl create configmap aetherion-progress -n $ns --from-literal=unlocked=1 | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Starting a fresh progress record'
}

Write-Host 'Verifying recovery across consecutive health windows...' -ForegroundColor Cyan
$deadline = (Get-Date).AddSeconds(120)
$streak = 0
do {
    try { $status = Invoke-RestMethod -Uri "http://$($state.gatewayIp)/api/status" -TimeoutSec 15 }
    catch { Write-Warning "Health read unavailable: $($_.Exception.Message)"; $status = $null }
    if ((Test-AllAetherionServicesServing $status) -and $status.overall -eq 'operational') { $streak++ } else { $streak = 0 }
    if ($streak -ge 2) { break }
    Start-Sleep -Seconds 10
} while ((Get-Date) -lt $deadline)
if ($streak -lt 2) { throw 'Reset was applied, but sustained healthy status is not verified. Run 04-validate.ps1 after resolving the reported failures.' }
Write-Host "Environment reset to the saved healthy release: $goodImage" -ForegroundColor Green
exit 0
