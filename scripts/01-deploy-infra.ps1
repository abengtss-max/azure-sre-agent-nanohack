#Requires -Version 7.0
# Reconcile infrastructure and retain credentials before any deployment attempt.
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [string]$SubscriptionId = '',
    [string]$Location = 'swedencentral',
    [string]$NamePrefix = 'aetherion',
    [ValidateRange(1, 5)][int]$AksNodeCount = 2,
    [string]$AksNodeVmSize = 'Standard_D4s_v5',
    [string]$KubernetesVersion = '1.35',
    [ValidateSet('Consumption', 'Developer')][string]$ApimSkuName = 'Consumption',
    [string]$PgSkuName = 'Standard_D2ds_v5',
    [ValidateSet('Burstable', 'GeneralPurpose')][string]$PgSkuTier = 'GeneralPurpose',
    [bool]$CreateRegistry = $true,
    [switch]$UseAzureMonitorDashboard
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
. (Join-Path $PSScriptRoot 'region-lib.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
$bicep = Join-Path $repoRoot 'infra\main.bicep'
$account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading the selected subscription'
if ($SubscriptionId -and $SubscriptionId -ne $account.id) { throw 'Select the assigned subscription before deploying infrastructure.' }
$SubscriptionId = ConvertTo-AetherionSubscriptionId $account.id
$state = Read-AetherionState -AllowMissing
if ($state) {
    Assert-AetherionSubscription $state $SubscriptionId
    foreach ($setting in 'Location', 'NamePrefix', 'KubernetesVersion', 'ApimSkuName', 'PgSkuName', 'PgSkuTier', 'AksNodeCount', 'AksNodeVmSize') {
        if (-not $PSBoundParameters.ContainsKey($setting) -and $state.$setting) { Set-Variable -Name $setting -Value $state.$setting }
    }
    if (-not $PSBoundParameters.ContainsKey('UseAzureMonitorDashboard')) { $UseAzureMonitorDashboard = [bool]$state.useAzureMonitorDashboard }
    if (-not $PSBoundParameters.ContainsKey('CreateRegistry') -and $state.imageSource -eq 'release') { $CreateRegistry = $false }
    if ($state.resourceGroup -ne $ResourceGroup) { throw "State belongs to '$($state.resourceGroup)', not '$ResourceGroup'." }
    if ($state.location -and $state.location -ne $Location) { throw 'Do not move an existing environment to a different region.' }
    if ($state.namePrefix -and $state.namePrefix -ne $NamePrefix) { throw 'Keep the existing name prefix when resuming.' }
    if ($state.pgServerName -and -not $state.pgAdminPassword) { throw 'Existing PostgreSQL credentials are missing. Reattach with access to the cluster secret; do not rotate a password during retry.' }
    if ($state.pgServerName -and (-not $state.pgSkuName -or -not $state.pgSkuTier)) {
        $server = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'show', '--resource-group', $ResourceGroup,
            '--name', $state.pgServerName, '--subscription', $SubscriptionId) -Operation 'Preserving the existing PostgreSQL tier'
        if (-not $PSBoundParameters.ContainsKey('PgSkuName')) { $PgSkuName = $server.sku.name }
        if (-not $PSBoundParameters.ContainsKey('PgSkuTier')) { $PgSkuTier = $server.sku.tier }
    }
} else {
    $exists = az group exists --name $ResourceGroup --subscription $SubscriptionId --only-show-errors --output tsv
    Assert-AetherionCommand $LASTEXITCODE 'Checking ownership before a new deployment'
    if ($exists -notin 'true', 'false') { throw 'Unknown resource-group existence state. Do not create resources or credentials until ownership can be checked.' }
    if ($exists -eq 'true') { throw 'The resource group exists without local state. Reattach explicitly; do not silently replace PostgreSQL credentials.' }
    $state = [pscustomobject]@{}
}

Write-Host 'Resolving the signed-in ARM identity without a Microsoft Graph dependency...' -ForegroundColor Cyan
$deployerObjectId = Get-AetherionSignedInObjectId
$principalType = if ($account.user.type -eq 'servicePrincipal') { 'ServicePrincipal' } else { 'User' }
$pgPassword = if ($state.pgAdminPassword) { $state.pgAdminPassword } else { 'Aeth!' + [guid]::NewGuid().ToString('N') + '9x' }
if ($state.apimName) {
    # Azure cannot change an existing APIM tier; fail before any state is rewritten.
    $liveApimSku = az apim show --name $state.apimName --resource-group $ResourceGroup --subscription $SubscriptionId --query sku.name --output tsv --only-show-errors 2>$null
    if ($LASTEXITCODE -eq 0 -and $liveApimSku -and $liveApimSku.Trim() -ne $ApimSkuName) {
        throw "The existing API Management service '$($state.apimName)' is '$($liveApimSku.Trim())' and Azure cannot change its tier. Rerun without -ApimSkuName, or with -ApimSkuName $($liveApimSku.Trim()). Nothing was changed."
    }
}
foreach ($entry in @{
    resourceGroup = $ResourceGroup; subscriptionId = $SubscriptionId; location = $Location; namePrefix = $NamePrefix
    pgAdminPassword = $pgPassword; pgSkuName = $PgSkuName; pgSkuTier = $PgSkuTier
    aksNodeCount = $AksNodeCount; aksNodeVmSize = $AksNodeVmSize
    apimSkuName = $ApimSkuName; createRegistry = $CreateRegistry
    edition = 'nanohack'
    useAzureMonitorDashboard = [bool]$UseAzureMonitorDashboard; provisioningStatus = 'building'
}.GetEnumerator()) { $state | Add-Member -NotePropertyName $entry.Key -NotePropertyValue $entry.Value -Force }
Save-AetherionState $state

Write-Host "Reconciling resource group '$ResourceGroup' in $Location..." -ForegroundColor Cyan
# The run id marks this group as created by this provisioning run; relocation only ever deletes such groups.
$groupTags = @('aetherionEdition=nanohack')
if ($state.provisionRunId) { $groupTags += "aetherionRunId=$($state.provisionRunId)" }
az group create --name $ResourceGroup --location $Location --subscription $SubscriptionId --tags @groupTags --only-show-errors | Out-Null
Assert-AetherionCommand $LASTEXITCODE 'Creating the environment resource group'

if ($state.apimName) {
    $deleted = Invoke-AetherionAzJson -Arguments @('apim', 'deletedservice', 'list', '--subscription', $SubscriptionId) -Operation 'Checking the saved APIM name for soft deletion'
    foreach ($service in @($deleted | Where-Object { $_.name -eq $state.apimName -and ($_.location -replace '\s', '').ToLowerInvariant() -eq $Location })) {
        Write-Warning "Purging only this environment's saved soft-deleted APIM '$($service.name)' before retry."
        az apim deletedservice purge --service-name $service.name --location $Location --subscription $SubscriptionId --only-show-errors | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Purging this environment's APIM '$($service.name)'"
    }
}

$clusters = Invoke-AetherionAzJson -Arguments @('aks', 'list', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId) -Operation 'Reading the existing environment cluster'
$cluster = $clusters | Where-Object { $_.name -eq "$NamePrefix-aks" } | Select-Object -First 1
$currentVersion = if ($cluster.currentKubernetesVersion) { $cluster.currentKubernetesVersion } else { $cluster.kubernetesVersion }
$versions = Invoke-AetherionAzJson -Arguments @('aks', 'get-versions', '--location', $Location, '--subscription', $SubscriptionId) -Operation 'Reading supported AKS patch versions'
$aksVersion = Resolve-AetherionKubernetesVersion -Available $versions -Requested $KubernetesVersion -CurrentVersion $currentVersion
$state | Add-Member -NotePropertyName kubernetesVersion -NotePropertyValue $aksVersion -Force
Save-AetherionState $state
Write-Host "AKS version: $aksVersion (available stable patch; existing clusters are never downgraded)." -ForegroundColor Gray

$alertName = if ($state.incidentAlertName) { $state.incidentAlertName } else { 'aetherion-major-incident' }
$deploymentName = "aetherion-infra-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
Write-Host 'Deploying infrastructure...' -ForegroundColor Cyan
$outputsJson = $null
$deployParameters = @(
    "namePrefix=$NamePrefix", "location=$Location", "pgAdminPassword=$pgPassword", "deployerObjectId=$deployerObjectId",
    "deployerPrincipalType=$principalType", "aksNodeCount=$AksNodeCount", "aksNodeVmSize=$AksNodeVmSize", "kubernetesVersion=$aksVersion",
    "apimSkuName=$ApimSkuName", "pgSkuName=$PgSkuName", "pgSkuTier=$PgSkuTier", "createRegistry=$($CreateRegistry.ToString().ToLowerInvariant())",
    "useAzureMonitorDashboard=$($UseAzureMonitorDashboard.IsPresent.ToString().ToLowerInvariant())", "incidentAlertName=$alertName",
    "applicationImage=$($state.applicationImage)", "redisImage=$($state.redisImage)",
    "databaseImage=$($state.databaseImage)", "loadGeneratorImage=$($state.loadGeneratorImage)"
)
# The deployment is watched: a capacity failure stops the wait at once (no retry in a region that
# cannot supply the resource) so provision-environment.ps1 can offer to relocate.
for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
        $outputsJson = Invoke-AetherionInfraDeployment -Name $deploymentName -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId `
            -TemplateFile $bicep -Parameters $deployParameters
        break
    }
    catch {
        $message = $_.Exception.Message
        if ($message -match 'AETHERION-CAPACITY\[CapacityDefinitive\]') { throw }
        if ($attempt -eq 2) {
            if ($message -match 'AETHERION-CAPACITY\[') { throw }
            Write-Host $message -ForegroundColor Red
            throw 'Infrastructure deployment failed twice. Review the error above; no ready result is recorded. Soft-deleted names without saved ownership require facilitator review.'
        }
        Write-Host $message -ForegroundColor Red
        Write-Warning 'Deployment failed; reconciling the same environment once more in 20 seconds.'
        Start-Sleep -Seconds 20
    }
}
if ([string]::IsNullOrWhiteSpace(($outputsJson -join "`n"))) { throw 'Deployment returned no infrastructure outputs.' }
$outputs = ($outputsJson -join "`n") | ConvertFrom-Json
foreach ($property in $outputs.PSObject.Properties) {
    $state | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value.value -Force
}
Save-AetherionState $state

foreach ($addon in 'Container Insights', 'managed Prometheus') {
    if ($addon -eq 'Container Insights') {
        $monitoring = Invoke-AetherionAzJson -Arguments @('aks', 'show', '--resource-group', $ResourceGroup,
            '--name', $state.aksName, '--subscription', $SubscriptionId) -Operation 'Reading required Container Insights configuration'
        if ($monitoring.addonProfiles.omsagent.enabled -eq $true) {
            if ($monitoring.addonProfiles.omsagent.config.logAnalyticsWorkspaceResourceID -ne $state.logAnalyticsId) {
                throw 'Container Insights is already enabled with a different or missing Log Analytics workspace. Refusing to disable or redirect existing monitoring during retry.'
            }
            Write-Host 'Container Insights is already enabled for this environment workspace.' -ForegroundColor Green
            continue
        }
    }
    Write-Host "Enabling required $addon..." -ForegroundColor Cyan
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        if ($addon -eq 'Container Insights') {
            az aks enable-addons --resource-group $ResourceGroup --name $state.aksName --subscription $SubscriptionId `
                --addons monitoring --workspace-resource-id $state.logAnalyticsId --only-show-errors | Out-Null
        } else {
            az aks update --resource-group $ResourceGroup --name $state.aksName --subscription $SubscriptionId `
                --enable-azure-monitor-metrics --azure-monitor-workspace-resource-id $state.azureMonitorWorkspaceId --only-show-errors | Out-Null
        }
        if ($LASTEXITCODE -eq 0) { break }
        if ($attempt -lt 3) { Start-Sleep -Seconds 30 }
    }
    Assert-AetherionCommand $LASTEXITCODE "Enabling required $addon; rerun the same provisioning command"
}
Write-Host 'Infrastructure reconciled and required monitoring enabled.' -ForegroundColor Green
Write-Warning 'The git-ignored state contains credentials. Do not commit or share it.'
exit 0
