#Requires -Version 7.0
# Recovery path for an existing environment, not the normal attendee setup.
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$ResourceGroup,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$SubscriptionId = ConvertTo-AetherionSubscriptionId $SubscriptionId
$path = Join-Path $PSScriptRoot '.env.aetherion.json'
if ((Test-Path -LiteralPath $path) -and -not $Force) { throw 'Local state already exists. Use -Force only to explicitly replace it with this subscription/environment.' }
az account set --subscription $SubscriptionId --only-show-errors
Assert-AetherionCommand $LASTEXITCODE 'Selecting the explicitly assigned subscription'
$group = Invoke-AetherionAzJson -Arguments @('group', 'show', '--name', $ResourceGroup, '--subscription', $SubscriptionId) -Operation 'Reading the explicitly assigned resource group'
$deployments = Invoke-AetherionAzJson -Arguments @('deployment', 'group', 'list', '--resource-group', $ResourceGroup,
    '--subscription', $SubscriptionId) -Operation 'Reading existing environment deployments'
$deployment = $deployments | Where-Object { $_.name -like 'aetherion-infra-*' -and $_.properties.provisioningState -eq 'Succeeded' } |
    Sort-Object { $_.properties.timestamp } -Descending | Select-Object -First 1
if (-not $deployment) { throw 'No successful environment deployment exists here. Resume provisioning rather than attaching to an unfinished environment.' }
$deployment = Invoke-AetherionAzJson -Arguments @('deployment', 'group', 'show', '--resource-group', $ResourceGroup,
    '--name', $deployment.name, '--subscription', $SubscriptionId) -Operation 'Reading saved environment deployment outputs'
$state = [pscustomobject]@{
    subscriptionId = $SubscriptionId; resourceGroup = $ResourceGroup
    location = $(if ($deployment.properties.parameters.location.value) { $deployment.properties.parameters.location.value } else { $group.location })
    edition = 'nanohack'; provisioningStatus = 'unverified'
    namePrefix = $deployment.properties.parameters.namePrefix.value
    useAzureMonitorDashboard = [bool]$deployment.properties.parameters.useAzureMonitorDashboard.value
}
foreach ($setting in 'kubernetesVersion', 'aksNodeCount', 'aksNodeVmSize', 'apimSkuName', 'pgSkuName', 'pgSkuTier') {
    $value = $deployment.properties.parameters.$setting.value
    if ($null -ne $value) { $state | Add-Member -NotePropertyName $setting -NotePropertyValue $value -Force }
}
foreach ($property in $deployment.properties.outputs.PSObject.Properties) {
    $state | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value.value -Force
}
Save-AetherionState $state
Connect-AetherionCluster $state -RefreshCredentials
$ns = 'aetherion'
$secret = kubectl get secret aetherion-secrets -n $ns -o json
Assert-AetherionCommand $LASTEXITCODE 'Reading credentials from the attached application secret'
$credentials = ($secret -join "`n" | ConvertFrom-Json).data
if (-not $credentials.PGPASSWORD) { throw 'The attached application has no PostgreSQL credential. Do not attempt a password-rotating retry.' }
$state | Add-Member -NotePropertyName pgAdminPassword -NotePropertyValue ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($credentials.PGPASSWORD))) -Force
Save-AetherionState $state
if (-not $state.applicationImage) {
    $image = kubectl get deploy gateway -n $ns -o jsonpath='{.spec.template.spec.containers[0].image}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading the unchanged legacy gateway baseline image'
    if (-not $image) { throw 'No healthy application reference was recovered. Ask the facilitator to restore the release metadata.' }
    $state | Add-Member -NotePropertyName applicationImage -NotePropertyValue $image -Force
}
$registry = ($state.applicationImage -split '/')[0]
$source = if ($registry -like '*.azurecr.io') { 'legacy' } elseif ($state.applicationImage -match '@sha256:[a-fA-F0-9]{64}$') { 'release' } else { throw 'The recovered image is neither an explicit legacy ACR image nor an immutable release. Restore the approved baseline metadata before proceeding.' }
$state | Add-Member -NotePropertyName imageSource -NotePropertyValue $source -Force
foreach ($name in 'redisImage', 'databaseImage', 'loadGeneratorImage') {
    if (-not $state.$name) {
        if ($source -eq 'release') { throw "The attached release has no '$name' output. Restore its approved release metadata; do not invent a baseline." }
        $legacy = [pscustomobject]@{ imageSource = 'legacy' }
        $image = switch ($name) {
            'redisImage' {
                $value = kubectl get deploy redis -n $ns -o jsonpath='{.spec.template.spec.containers[0].image}'
                Assert-AetherionCommand $LASTEXITCODE 'Recovering the actual legacy Redis image'
                $value
            }
            'loadGeneratorImage' {
                $load = Invoke-AetherionAzJson -Arguments @('container', 'show', '--resource-group', "$ResourceGroup-loadgen",
                    '--name', 'aetherion-k6', '--subscription', $SubscriptionId) -Operation 'Recovering the actual legacy load-generator image'
                $load.containers[0].image
            }
            'databaseImage' { Get-AetherionSupportingImage $legacy $name }
        }
        if (-not $image) { throw "Cannot recover '$name' from the attached environment." }
        $state | Add-Member -NotePropertyName $name -NotePropertyValue $image -Force
    }
}
$ip = kubectl get svc gateway -n $ns -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
Assert-AetherionCommand $LASTEXITCODE 'Reading the attached gateway IP'
if (-not $ip) { throw 'The attached gateway has no public IP.' }
$state | Add-Member -NotePropertyName gatewayIp -NotePropertyValue $ip -Force
$route = kubectl get httproute gateway-route -n $ns --ignore-not-found -o json
Assert-AetherionCommand $LASTEXITCODE 'Reading the attached HTTPS route'
if ($route) {
    $hostname = ($route -join "`n" | ConvertFrom-Json).spec.hostnames[0]
    $state | Add-Member -NotePropertyName gatewayFqdn -NotePropertyValue $hostname -Force
    $state | Add-Member -NotePropertyName httpsUrl -NotePropertyValue "https://$hostname/" -Force
}
$key = az rest --method post --uri "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.ApiManagement/service/$($state.apimName)/subscriptions/aetherion-ops-sub/listSecrets?api-version=2022-08-01" --query primaryKey --only-show-errors -o tsv
Assert-AetherionCommand $LASTEXITCODE 'Reading the attached APIM subscription key'
if (-not $key) { throw 'APIM returned no subscription key.' }
$state | Add-Member -NotePropertyName apimSubscriptionKey -NotePropertyValue $key -Force
Save-AetherionState $state
$report = Invoke-AetherionAzJson -Arguments @('grafana', 'dashboard', 'show', '--name', $state.grafanaName,
    '--resource-group', $ResourceGroup, '--dashboard', 'aetherion-overview', '--subscription', $SubscriptionId) -Operation 'Verifying the existing Grafana dashboard definition'
$model = if ($report.dashboard) { $report.dashboard } else { $report }
if (-not $model.uid -or @($model.panels | Where-Object { $_.type -notin 'row', 'text' }).Count -ne 13) {
    throw 'The existing Grafana dashboard is incomplete. Run 03c-setup-grafana.ps1 before validating.'
}
if (-not $state.grafanaEndpoint) { throw 'The deployment has no Managed Grafana endpoint. Restore its deployment outputs before attaching the report.' }
$reportUrl = "$($state.grafanaEndpoint.TrimEnd('/'))/d/$($model.uid)"
$state | Add-Member -NotePropertyName managedLiveReportUrl -NotePropertyValue $reportUrl -Force
$state | Add-Member -NotePropertyName liveReportUrl -NotePropertyValue $reportUrl -Force
$state | Add-Member -NotePropertyName liveReportReady -NotePropertyValue $true -Force
if ($state.useAzureMonitorDashboard) {
    $definition = Invoke-AetherionAzJson -Arguments @('rest', '--method', 'get', '--uri',
        "https://management.azure.com$($state.liveReportId)/dashboardDefinitions/default?api-version=2025-09-01-preview") -Operation 'Reading the existing Portal Grafana pilot dashboard'
    $portal = $definition.properties.serializedData | ConvertFrom-Json
    $uids = @($portal.panels | Where-Object { $_.type -notin 'row', 'text' } | ForEach-Object { $_.datasource.uid } | Select-Object -Unique)
    if ($uids.Count -ne 1 -or -not $uids[0]) { throw 'The Portal Grafana dashboard does not have a single verified datasource UID.' }
    $state | Add-Member -NotePropertyName portalDatasourceUid -NotePropertyValue $uids[0] -Force
    $state | Add-Member -NotePropertyName liveReportUrl -NotePropertyValue "https://portal.azure.com/#@/resource$($state.liveReportId)/overview" -Force
}
$server = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'show', '--resource-group', $ResourceGroup,
    '--name', $state.pgServerName, '--subscription', $SubscriptionId) -Operation 'Reading the attached PostgreSQL configuration'
$state | Add-Member -NotePropertyName pgSkuName -NotePropertyValue $server.sku.name -Force
$state | Add-Member -NotePropertyName pgSkuTier -NotePropertyValue $server.sku.tier -Force
Save-AetherionState $state
Write-Host 'Attached without renaming resources. Run 04-validate.ps1 before Challenge 1; attachment alone is not readiness.' -ForegroundColor Green
Write-Host "Subscription: $SubscriptionId | Resource group: $ResourceGroup"
Write-Host "Ops Center: $($state.httpsUrl) | Grafana dashboard: $($state.liveReportUrl)"
Write-Host "Alert: $($state.incidentAlertName)"
Write-Warning 'Local state includes credentials. Never commit or share it.'
