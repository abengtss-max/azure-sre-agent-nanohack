#Requires -Version 7.0
# Import the telemetry dashboard, not the attendee-created SRE Agent Live Report.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'dashboard-lib.ps1')
$state = Read-AetherionState
$account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading Grafana dashboard subscription and tenant'
Assert-AetherionSubscription $state $account.id
$rg = $state.resourceGroup
$grafanaName = $state.grafanaName
if (-not $state.grafanaEndpoint) { throw 'State has no Managed Grafana endpoint.' }
$endpoint = $state.grafanaEndpoint.TrimEnd('/')

$extensions = Invoke-AetherionAzJson -Arguments @('extension', 'list') -Operation 'Reading installed Azure CLI extensions'
if (-not @($extensions | Where-Object { $_.name -eq 'amg' }).Count) {
    az extension add --name amg --only-show-errors | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Installing the required Grafana CLI extension'
}

Write-Host 'Locating the Managed Grafana Azure Monitor datasource...' -ForegroundColor Cyan
$dsUid = ''
# A newly created Managed Grafana answers 401 until the deployer's Grafana Admin role has propagated
# (seen on 2 Dec 2026: more than 50 seconds in one of two fresh builds), so wait up to about three minutes.
$grafanaAttempts = 18
for ($attempt = 1; $attempt -le $grafanaAttempts; $attempt++) {
    $sources = az grafana data-source list --name $grafanaName --resource-group $rg --subscription $account.id --only-show-errors -o json 2>$null
    if ($LASTEXITCODE -eq 0 -and $sources) {
        $azureMonitor = ($sources -join "`n" | ConvertFrom-Json) | Where-Object { $_.type -eq 'grafana-azure-monitor-datasource' } | Select-Object -First 1
        if ($azureMonitor.uid) { $dsUid = $azureMonitor.uid; break }
    }
    if ($attempt -lt $grafanaAttempts) {
        Write-Host "  Grafana access is still becoming active (attempt $attempt/$grafanaAttempts). Waiting 10 seconds..." -ForegroundColor Gray
        Start-Sleep -Seconds 10
    }
}
if (-not $dsUid) { throw 'The required Azure Monitor datasource is not available. Check Grafana permissions and rerun provisioning.' }
$dashboard = ConvertTo-AetherionDashboard -State $state -DataSourceUid $dsUid -TenantId $account.tenantId
$temporary = New-AetherionTemporaryPath -Prefix 'aetherion-report'
try {
    $dashboard | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $temporary -Encoding utf8
    $created = Invoke-AetherionAzJson -Arguments @('grafana', 'dashboard', 'create', '--name', $grafanaName, '--resource-group', $rg,
        '--subscription', $account.id, '--definition', $temporary, '--overwrite', 'true') -Operation 'Importing all 13 Grafana data panels'
    if (-not $created.uid -or -not $created.url) { throw 'Grafana did not return the imported dashboard UID and URL; the dashboard is not verified.' }
}
finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force } }
$reportUrl = [uri]::new([uri]"$endpoint/", $created.url).AbsoluteUri
# Keep legacy liveReport* state fields for Grafana; native agent reports are created in C1.
$state | Add-Member -NotePropertyName managedLiveReportUrl -NotePropertyValue $reportUrl -Force
$state | Add-Member -NotePropertyName liveReportUrl -NotePropertyValue $reportUrl -Force
$state | Add-Member -NotePropertyName liveReportReady -NotePropertyValue $true -Force
Save-AetherionState $state

try {
    $token = Invoke-AetherionAzJson -Arguments @('account', 'get-access-token', '--resource', 'ce34e7e5-485f-4d76-964f-b3d2b16d1e4f') -Operation 'Reading a Grafana preferences token'
    $headers = @{ Authorization = "Bearer $($token.accessToken)" }
    $body = @{ homeDashboardUID = $created.uid } | ConvertTo-Json
    Invoke-RestMethod -Method Put -Uri "$endpoint/api/org/preferences" -Headers $headers -Body $body -ContentType 'application/json' -TimeoutSec 30 | Out-Null
}
catch { Write-Warning "Optional Grafana home preference was not applied: $($_.Exception.Message). Open the direct Grafana dashboard link instead." }

if ($state.useAzureMonitorDashboard) {
    if (-not $state.liveReportId -or -not $state.portalDatasourceUid) { throw 'The Portal pilot needs a deployed dashboard and a datasource UID from an actual Portal export. No UID is guessed.' }
    $portalDashboard = ConvertTo-AetherionDashboard -State $state -DataSourceUid $state.portalDatasourceUid -TenantId $account.tenantId
    $parameters = @{ parameters = @{
        dashboardName = @{ value = $state.liveReportId.Split('/')[-1] }
        serializedData = @{ value = ($portalDashboard | ConvertTo-Json -Depth 100 -Compress) }
    } }
    $temporary = New-AetherionTemporaryPath -Prefix 'aetherion-portal-report'
    try {
        $parameters | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $temporary -Encoding utf8
        az deployment group create --resource-group $rg --subscription $account.id --name 'aetherion-live-report' `
            --template-file (Join-Path (Split-Path $PSScriptRoot -Parent) 'infra\live-report.bicep') --parameters "@$temporary" --only-show-errors --output none
        Assert-AetherionCommand $LASTEXITCODE 'Deploying the pilot Portal Grafana definition'
    }
    finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force } }
    $state | Add-Member -NotePropertyName liveReportUrl -NotePropertyValue "https://portal.azure.com/#@/resource$($state.liveReportId)/overview" -Force
    $state | Add-Member -NotePropertyName liveReportPilotRequired -NotePropertyValue $true -Force
    Save-AetherionState $state
    Write-Warning 'Portal Grafana dashboard deployed for comparison only, not an SRE Agent Live Report. Data/refresh/permissions parity remains unverified; Managed Grafana is retained.'
}
Write-Host "Grafana dashboard: $($state.liveReportUrl)" -ForegroundColor Green
exit 0
