#Requires -Version 7.0
# Aetherion AirOps - validate the running environment end to end.

[CmdletBinding()]
param(
    [string]$ResourceGroup
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$envFile = Join-Path $PSScriptRoot ".env.aetherion.json"
if (-not (Test-Path $envFile)) {
    if ($ResourceGroup) {
        throw "State file not found at '$envFile'. Re-provision this environment first (resource group: '$ResourceGroup')."
    }
    throw "State file not found at '$envFile'. Run provision-environment.ps1 for your assigned subscription first."
}
$state = Read-AetherionState
$subscription = Get-AetherionStateSubscriptionId $state
$expectedImage = Get-ExpectedAetherionApplicationImage $state

if (-not $ResourceGroup) {
    $ResourceGroup = $state.resourceGroup
}

if (-not [string]::IsNullOrWhiteSpace($ResourceGroup) -and -not [string]::IsNullOrWhiteSpace($state.resourceGroup)) {
    if ($ResourceGroup -ne $state.resourceGroup) {
        throw "Requested -ResourceGroup '$ResourceGroup' does not match state resource group '$($state.resourceGroup)' in .env.aetherion.json. Use the matching resource group or re-provision."
    }
}

Connect-AetherionCluster $state
$ns = "aetherion"
$fail = 0

function Check($name, [scriptblock]$test) {
    try {
        $result = & $test
        if ($result -isnot [bool]) { throw 'The probe returned an invalid result instead of a boolean.' }
        if ($result) { Write-Host "  [PASS] $name" -ForegroundColor Green }
        else { Write-Host "  [FAIL] $name" -ForegroundColor Red; $script:fail++ }
    } catch {
        Write-Host "  [FAIL] $name ($($_.Exception.Message))" -ForegroundColor Red; $script:fail++
    }
}

Write-Host "Validating Aetherion AirOps environment..." -ForegroundColor Cyan
if (-not [string]::IsNullOrWhiteSpace($ResourceGroup)) {
    Write-Host "  Resource group: $ResourceGroup" -ForegroundColor Gray
}

Check "All app deployments available" {
    $svcs = @("gateway", "flight-ops", "crew-scheduling", "booking", "baggage", "telemetry-ingest")
    foreach ($s in $svcs) {
        $ready = kubectl get deploy $s -n $ns -o jsonpath='{.status.availableReplicas}'
        Assert-AetherionCommand $LASTEXITCODE "Reading deployment '$s' availability"
        if ([string]::IsNullOrWhiteSpace($ready) -or [int]$ready -lt 1) { return $false }
    }
    return $true
}

Check 'All app images match the saved healthy release' {
    foreach ($service in 'gateway', 'flight-ops', 'crew-scheduling', 'booking', 'baggage', 'telemetry-ingest') {
        $image = kubectl get deploy $service -n $ns -o jsonpath='{.spec.template.spec.containers[0].image}'
        Assert-AetherionCommand $LASTEXITCODE "Reading deployment '$service' image"
        if ($image -ne $expectedImage) { return $false }
    }
    return $true
}

Check "k6 load generator running (ACI, external RG)" {
    $lgRg = "$($state.resourceGroup)-loadgen"
    $st = az container show -g $lgRg -n aetherion-k6 --query 'containers[0].instanceView.currentState.state' --subscription $subscription --only-show-errors -o tsv
    Assert-AetherionCommand $LASTEXITCODE 'Reading the baseline load-generator state'
    return ($st -eq 'Running')
}

Check 'Redis and k6 use the saved supporting images' {
    $redis = kubectl get deploy redis -n $ns -o jsonpath='{.spec.template.spec.containers[0].image}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading the Redis image'
    $load = Invoke-AetherionAzJson -Arguments @('container', 'show', '--resource-group', "$($state.resourceGroup)-loadgen",
        '--name', 'aetherion-k6', '--subscription', $subscription) -Operation 'Reading the load-generator image'
    return $redis -eq (Get-AetherionSupportingImage $state 'redisImage') -and
        $load.containers[0].image -eq (Get-AetherionSupportingImage $state 'loadGeneratorImage')
}

Check 'The Operations Center answers over HTTPS with a trusted certificate' {
    if (-not $state.httpsUrl) { return $false }
    $response = Invoke-WebRequest -Uri "$($state.httpsUrl.TrimEnd('/'))/api/status" -TimeoutSec 30
    return $response.StatusCode -eq 200
}

Check 'Baseline service health is sustained across two windows' {
    for ($read = 0; $read -lt 2; $read++) {
        $status = Invoke-RestMethod -Uri "http://$($state.gatewayIp)/api/status" -TimeoutSec 15
        if (-not (Test-AllAetherionServicesServing $status) -or $status.overall -ne 'operational') { return $false }
        if ($read -eq 0) { Start-Sleep -Seconds 10 }
    }
    return $true
}

Check 'Required Container Insights and managed Prometheus are enabled' {
    $cluster = Invoke-AetherionAzJson -Arguments @('aks', 'show', '--resource-group', $ResourceGroup, '--name',
        $state.aksName, '--subscription', $subscription) -Operation 'Reading the required monitoring configuration'
    return $cluster.addonProfiles.omsagent.enabled -and $cluster.azureMonitorProfile.metrics.enabled
}

Check 'The Grafana dashboard is set up' { return $state.liveReportReady -and -not [string]::IsNullOrWhiteSpace($state.liveReportUrl) }

Check "Gateway reachable directly (HTTP 200 on /api/status)" {
    $r = Invoke-WebRequest -Uri "http://$($state.gatewayIp)/api/status" -UseBasicParsing -TimeoutSec 15
    return $r.StatusCode -eq 200
}

Check "APIM routes to backend (HTTP 200 on /aetherion/api/status)" {
    $headers = @{ "Ocp-Apim-Subscription-Key" = $state.apimSubscriptionKey }
    $r = Invoke-WebRequest -Uri "$($state.apimGatewayUrl)/aetherion/api/status" -Headers $headers -UseBasicParsing -TimeoutSec 20
    return $r.StatusCode -eq 200
}

Check "PostgreSQL reachable from booking pod (readiness ok)" {
    $ready = kubectl get deploy booking -n $ns -o jsonpath='{.status.readyReplicas}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading booking readiness'
    return (-not [string]::IsNullOrWhiteSpace($ready) -and [int]$ready -ge 1)
}

Check "App Insights connection string wired into the app" {
    $b64 = kubectl get secret aetherion-secrets -n $ns `
        -o jsonpath='{.data.APPLICATIONINSIGHTS_CONNECTION_STRING}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading the telemetry connection configuration'
    if ([string]::IsNullOrWhiteSpace($b64)) { return $false }
    $conn = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
    return ($conn -match 'InstrumentationKey=')
}

Check "Sev1 major-incident alert rule exists and is enabled" {
    $rule = $state.incidentAlertName
    if ([string]::IsNullOrWhiteSpace($rule)) { throw 'State has no incident rule name. Reattach to recover the actual rule; do not guess one.' }
    $a = Invoke-AetherionAzJson -Arguments @('monitor', 'metrics', 'alert', 'show', '--resource-group', $ResourceGroup,
        '--name', $rule, '--subscription', $subscription) -Operation 'Reading the actual incident alert'
    return ($a.enabled -eq $true -and [int]$a.severity -eq 1)
}

# These used to be set by the infrastructure template; they are now applied in the background right after it,
# so the environment is only ready once they are confirmed on.
Check "PostgreSQL Query Store and wait sampling are on" {
    if ([string]::IsNullOrWhiteSpace($state.pgServerName)) { throw 'State has no PostgreSQL server name.' }
    foreach ($setting in @(@{ Name = 'pg_qs.query_capture_mode'; Value = 'TOP' }, @{ Name = 'pgms_wait_sampling.query_capture_mode'; Value = 'ALL' })) {
        $value = az postgres flexible-server parameter show --resource-group $ResourceGroup --server-name $state.pgServerName --name $setting.Name `
            --subscription $subscription --query value --output tsv --only-show-errors
        Assert-AetherionCommand $LASTEXITCODE "Reading $($setting.Name)"
        if ("$value".Trim() -ne $setting.Value) { return $false }
    }
    return $true
}

# Without request telemetry the Sev1 failed-requests alert can never fire, so
# challenge 5 would silently never auto-trigger. Ingestion lags a few minutes.
Check "Request telemetry reaching Application Insights" {
    $q = 'requests | where timestamp > ago(30m) | summarize n=count()'
    # Measured 1-2 Dec: the first request telemetry of a brand-new Application Insights appears 7 to 12 minutes after the app starts.
    # Poll often, and allow up to 20 minutes before calling it a failure.
    for ($i = 0; $i -lt 100; $i++) {
        $j = az monitor app-insights query -g $ResourceGroup -a $state.appInsightsName `
            --analytics-query $q --subscription $subscription -o json --only-show-errors
        Assert-AetherionCommand $LASTEXITCODE 'Reading request telemetry'
        if ($j) {
            $rows = ($j | ConvertFrom-Json).tables[0].rows
            if ($rows -and [int]$rows[0][0] -gt 0) { return $true }
        }
        if ($i -eq 0) { Write-Host "        waiting for telemetry ingestion..." -ForegroundColor DarkGray }
        elseif ($i % 12 -eq 0) { Write-Host "        still waiting for telemetry ingestion ($([int]($i / 6)) min)..." -ForegroundColor DarkGray }
        Start-Sleep -Seconds 10
    }
    return $false
}

Write-Host ""
if ($fail -eq 0) {
    $state | Add-Member -NotePropertyName provisioningStatus -NotePropertyValue 'ready' -Force
    $state | Add-Member -NotePropertyName validatedAtUtc -NotePropertyValue ([DateTime]::UtcNow.ToString('o')) -Force
    Save-AetherionState $state
    Write-Host "All checks passed. Environment is healthy." -ForegroundColor Green
    exit 0
} else {
    $state | Add-Member -NotePropertyName provisioningStatus -NotePropertyValue 'failed' -Force
    Save-AetherionState $state
    Write-Host "$fail check(s) failed. Inspect with: kubectl get pods -n $ns" -ForegroundColor Red
    exit 1
}
