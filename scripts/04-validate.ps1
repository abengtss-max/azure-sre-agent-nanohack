#Requires -Version 7.0
# Aetherion AirOps - validate the running environment end to end.

[CmdletBinding()]
param(
    [string]$ResourceGroup,
    # Provisioning passes this: the request logs behind the Grafana report can lag far behind the application (23 minutes was
    # measured after a deleted workspace was recovered). That is checked once; if it is not there yet the environment is still
    # ready to START, the status is recorded as pending and 04-validate.ps1 -TelemetryLogsOnly completes it later.
    [switch]$DeferTelemetryLogs,
    # Only check (and record) the request logs. Use -TelemetryLogsWaitMinutes to wait for them.
    [switch]$TelemetryLogsOnly,
    [double]$TelemetryLogsWaitMinutes = 20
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
# Validation uses two Azure CLI extensions. Install them up front, without a prompt, rather than let the first query wait on one.
Install-AetherionAzureExtensions
$expectedImage = Get-ExpectedAetherionApplicationImage $state

if (-not $ResourceGroup) {
    $ResourceGroup = $state.resourceGroup
}

if (-not [string]::IsNullOrWhiteSpace($ResourceGroup) -and -not [string]::IsNullOrWhiteSpace($state.resourceGroup)) {
    if ($ResourceGroup -ne $state.resourceGroup) {
        throw "Requested -ResourceGroup '$ResourceGroup' does not match state resource group '$($state.resourceGroup)' in .env.aetherion.json. Use the matching resource group or re-provision."
    }
}

# Do request rows exist where the attendee will look? The Application Insights blades and the Grafana panels read through
# two different query paths that were seen to become ready at different times, so both must return rows.
$script:workspaceCustomerId = $null
function Test-RequestLogsQueryable {
    $q = Invoke-AetherionAzBounded -Arguments @('monitor', 'app-insights', 'query', '-g', $ResourceGroup, '-a', $state.appInsightsName,
        '--analytics-query', 'requests | where timestamp > ago(60m) | summarize n=count()', '--subscription', $subscription, '-o', 'json', '--only-show-errors')
    if ($q.Exit -ne 0 -or -not $q.Output) { return $false }
    $rows = (($q.Output -join "`n") | ConvertFrom-Json).tables[0].rows
    if (-not ($rows -and [int]$rows[0][0] -gt 0)) { return $false }
    if (-not $script:workspaceCustomerId -and $state.logAnalyticsId) {
        $show = Invoke-AetherionAzBounded -Arguments @('monitor', 'log-analytics', 'workspace', 'show', '--ids', $state.logAnalyticsId, '--subscription', $subscription, '--query', 'customerId', '-o', 'tsv', '--only-show-errors')
        if ($show.Exit -eq 0) { $script:workspaceCustomerId = "$($show.Output -join '')".Trim() }
    }
    if (-not $script:workspaceCustomerId) { return $true }   # no workspace id recorded: the Application Insights path is all that can be checked
    $w = Invoke-AetherionAzBounded -Arguments @('monitor', 'log-analytics', 'query', '-w', $script:workspaceCustomerId,
        '--analytics-query', 'AppRequests | where TimeGenerated > ago(60m) | summarize n=count()', '--subscription', $subscription, '-o', 'json', '--only-show-errors')
    if ($w.Exit -ne 0 -or -not $w.Output) { return $false }
    $wr = @((($w.Output -join "`n") | ConvertFrom-Json))
    return [bool]($wr.Count -gt 0 -and [int]$wr[0].n -gt 0)
}

if ($TelemetryLogsOnly) {
    $until = (Get-Date).AddMinutes($TelemetryLogsWaitMinutes)
    $began = Get-Date; $lastBeat = $began
    $ready = Test-RequestLogsQueryable
    while (-not $ready -and (Get-Date) -lt $until) {
        Start-Sleep -Seconds 15
        $ready = Test-RequestLogsQueryable
        if (-not $ready -and ((Get-Date) - $lastBeat).TotalSeconds -ge 60) {
            $lastBeat = Get-Date
            Write-Host ("  Still waiting for request logs: {0:N0} min so far (Azure can take up to {1} min)." -f ($lastBeat - $began).TotalMinutes, $TelemetryLogsWaitMinutes) -ForegroundColor DarkGray
        }
    }
    $state | Add-Member -NotePropertyName telemetryLogsReady -NotePropertyValue $ready -Force
    if ($ready -and -not $state.telemetryLogsReadyUtc) { $state | Add-Member -NotePropertyName telemetryLogsReadyUtc -NotePropertyValue ([DateTime]::UtcNow.ToString('o')) -Force }
    Save-AetherionState $state
    if ($ready) { Write-Host 'Request telemetry logs are available: the Grafana report and the Application Insights blades have data.' -ForegroundColor Green; exit 0 }
    Write-Host 'Request telemetry logs are not available yet. A new Application Insights can take from a few minutes to about 25 minutes. Run this command again in a few minutes.' -ForegroundColor Yellow
    exit 2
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

# The Sev1 alert is a metric alert on the Application Insights standard metric requests/count/failed. Without request
# telemetry arriving there, challenge 5 would silently never auto-trigger. This metric path is separate from the logs path
# and appears about a minute after the first request (measured 1-2 Dec), so it is part of "ready to start".
Check "Request telemetry is reaching Application Insights (the Sev1 alert signal)" {
    $resourceId = "/subscriptions/$subscription/resourceGroups/$ResourceGroup/providers/microsoft.insights/components/$($state.appInsightsName)"
    for ($i = 0; $i -lt 40; $i++) {
        $m = az monitor metrics list --resource $resourceId --metric 'requests/count' --aggregation Count --interval PT1M --offset 30m `
            --subscription $subscription --output json --only-show-errors
        if ($LASTEXITCODE -eq 0 -and $m) {
            $total = 0
            foreach ($series in @(($m | ConvertFrom-Json).value.timeseries)) { foreach ($point in @($series.data)) { if ($point.count) { $total += $point.count } } }
            if ($total -gt 0) { return $true }
        }
        if ($i -eq 0) { Write-Host '        waiting for the first request telemetry...' -ForegroundColor DarkGray }
        Start-Sleep -Seconds 10
    }
    return $false
}

# The request LOGS (Log Analytics) feed the Grafana report panels and the Application Insights blades. A brand-new workspace
# usually has them within 3 minutes of the first request, but Azure has taken 23 minutes. Nothing the attendee does to START
# the MicroHack needs them (the first use is the live report in Challenge 1), so provisioning checks once and records the
# result; the check is never dropped: -TelemetryLogsOnly completes it, and standalone runs wait for it.
$logsReady = $false
if ($DeferTelemetryLogs) {
    $logsReady = Test-RequestLogsQueryable
    if ($logsReady) { Write-Host '  [PASS] Request logs are queryable (Grafana report and Application Insights blades)' -ForegroundColor Green }
    else { Write-Host '  [PENDING] Request logs are not queryable yet. You can start; this is confirmed later with .\scripts\04-validate.ps1 -TelemetryLogsOnly' -ForegroundColor Yellow }
}
else {
    $until = (Get-Date).AddMinutes($TelemetryLogsWaitMinutes)
    $began = Get-Date; $lastBeat = $began
    $logsReady = Test-RequestLogsQueryable
    if (-not $logsReady) { Write-Host '        waiting for request logs...' -ForegroundColor DarkGray }
    while (-not $logsReady -and (Get-Date) -lt $until) {
        Start-Sleep -Seconds 10
        $logsReady = Test-RequestLogsQueryable
        if (-not $logsReady -and ((Get-Date) - $lastBeat).TotalSeconds -ge 60) {
            $lastBeat = Get-Date
            Write-Host ("        still waiting for request logs: {0:N0} min so far (Azure can take up to {1} min)." -f ($lastBeat - $began).TotalMinutes, $TelemetryLogsWaitMinutes) -ForegroundColor DarkGray
        }
    }
    if ($logsReady) { Write-Host '  [PASS] Request logs are queryable (Grafana report and Application Insights blades)' -ForegroundColor Green }
    # The environment itself is healthy without them, so a late log path does not mark it failed or force a rebuild on the next run.
    else { Write-Host "  [PENDING] Request logs are still not queryable after $TelemetryLogsWaitMinutes minutes. The environment works; check again with .\scripts\04-validate.ps1 -TelemetryLogsOnly" -ForegroundColor Yellow }
}
$state | Add-Member -NotePropertyName telemetryLogsReady -NotePropertyValue ([bool]$logsReady) -Force
if ($logsReady -and -not $state.telemetryLogsReadyUtc) { $state | Add-Member -NotePropertyName telemetryLogsReadyUtc -NotePropertyValue ([DateTime]::UtcNow.ToString('o')) -Force }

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
