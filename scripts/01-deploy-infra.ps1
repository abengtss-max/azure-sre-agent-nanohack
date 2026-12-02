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

# A deleted Log Analytics workspace is kept for 14 days and is recovered, with its old data, when a workspace of the same
# name is created again in the same group. Measured on 2 Dec 2026: after a second delete and rebuild of the same group name
# no new data reached the recovered workspace for over 30 minutes, so telemetry validation could not pass.
if (-not $state.logAnalyticsId) {
    try {
        $deletedWorkspaces = Invoke-AetherionAz -MaxAttempts 2 -Arguments @('monitor', 'log-analytics', 'workspace', 'list-deleted-workspaces', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId, '--query', "[?name == '$NamePrefix-law'].name", '--output', 'json', '--only-show-errors')
        if ($deletedWorkspaces.Exit -eq 0 -and $deletedWorkspaces.Output -and @(($deletedWorkspaces.Output | ConvertFrom-Json)).Count -gt 0) {
            Write-Warning "A Log Analytics workspace named '$NamePrefix-law' was deleted from '$ResourceGroup' less than 14 days ago and will be recovered with its old data. Request logs can then take about 30 minutes to appear (measured twice); setup does not wait for them and the environment works meanwhile. To avoid the delay, build again with a new group name (for example -ResourceGroup $ResourceGroup-2)."
        }
    }
    catch { Write-Verbose "Deleted workspaces could not be listed: $($_.Exception.Message)" }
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
    "databaseImage=$($state.databaseImage)", "loadGeneratorImage=$($state.loadGeneratorImage)",
    # The server takes its settings one at a time; they are applied in the background right after the deployment (01c-pg-query-store.ps1).
    "configurePgInTemplate=false"
)
# The deployment is watched: a capacity failure stops the wait at once (no retry in a region that
# cannot supply the resource) so provision-environment.ps1 can offer to relocate. Losing contact with
# Azure never starts a second deployment: the watcher reconnects to the running one, or stops and
# tells the attendee to rerun, and the rerun reconnects (see Invoke-AetherionInfraDeployment).
$monitoringScript = Join-Path $PSScriptRoot '01b-aks-monitoring.ps1'
$controllersScript = Join-Path $PSScriptRoot '03a-preinstall-controllers.ps1'
$script:controllersJob = $null
$infraStarted = Get-Date
$script:monitoringJob = $null
# Called on every poll: once ARM has finished the cluster, start the monitoring add-ons in the background.
$onProgress = {
    param($runningDeployment, $runningState)
    if ($script:monitoringJob) { return }
    $aksOperation = Invoke-AetherionAz -MaxAttempts 1 -FaultPoint 'ops' -Arguments @('deployment', 'operation', 'group', 'list', '--name', $runningDeployment, '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
        '--query', "length([?properties.targetResource.resourceType=='Microsoft.ContainerService/managedClusters' && properties.provisioningState=='Succeeded'])", '--output', 'tsv', '--only-show-errors')
    $aksReady = 0
    if ($aksOperation.Exit -ne 0 -or -not [int]::TryParse("$($aksOperation.Output)".Trim(), [ref]$aksReady) -or $aksReady -lt 1) { return }
    Write-Host 'The cluster is ready. Starting its monitoring add-ons now, while the rest is still being created.' -ForegroundColor Cyan
    $jobArguments = @{ ResourceGroup = $ResourceGroup; SubscriptionId = $SubscriptionId; AksName = "$NamePrefix-aks" }
    $script:monitoringJob = Start-ThreadJob -ScriptBlock { param($path, $arguments) & $path @arguments *>&1 } -ArgumentList $monitoringScript, $jobArguments
    # The HTTPS controllers only need the cluster as well; 03b-setup-https.ps1 later finds them installed.
    $script:controllersJob = Start-ThreadJob -ScriptBlock { param($path, $arguments) & $path @arguments *>&1 } -ArgumentList $controllersScript, $jobArguments
}
for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
        $outputsJson = Invoke-AetherionInfraDeployment -Name $deploymentName -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId `
            -TemplateFile $bicep -Parameters $deployParameters -OnProgress $onProgress
        break
    }
    catch {
        $message = $_.Exception.Message
        if ($message -match 'AETHERION-CAPACITY\[CapacityDefinitive\]|AETHERION-NETWORK') { throw }
        $failureKind = Get-AetherionFailureKind $message
        # Policy and permission problems do not change on a retry, and are never a reason to move.
        if ($failureKind.Kind -in 'Policy', 'Authorization') { throw }
        if ($attempt -eq 2) {
            if ($message -match 'AETHERION-CAPACITY\[') { throw }
            Write-Host $message -ForegroundColor Red
            throw 'Infrastructure deployment failed twice. Review the error above; no ready result is recorded. Soft-deleted names without saved ownership require facilitator review.'
        }
        Write-Host $message -ForegroundColor Red
        Write-Warning 'Deployment failed; reconciling the same environment once more in 20 seconds.'
        $null = Wait-AetherionInfraDeploymentIdle -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId
        Start-Sleep -Seconds 20
        $deploymentName = "aetherion-infra-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
    }
}
if ([string]::IsNullOrWhiteSpace(($outputsJson -join "`n"))) { throw 'Deployment returned no infrastructure outputs.' }
$deploymentSeconds = ((Get-Date) - $infraStarted).TotalSeconds
$infraStep = 'Reconciling infrastructure in the same resource group'
Add-AetherionTiming 'Azure deployment (all resources, in parallel)' $deploymentSeconds -Group $infraStep
if ($script:AetherionLastDeploymentName) {
    $slowest = @(Get-AetherionDeploymentTimings -Name $script:AetherionLastDeploymentName -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId)
    foreach ($row in ($slowest | Select-Object -First 6)) { Add-AetherionTiming "  $($row.Type -replace '^Microsoft\.', '')" $row.Seconds $row.Name -Group $infraStep }
    Write-AetherionProvisionLog 'deployment-timings' @{ seconds = [int]$deploymentSeconds; slowest = @($slowest | Select-Object -First 8 | ForEach-Object { "$($_.Type) $($_.Name)=$($_.Seconds)s" }) }
}
$outputs = ($outputsJson -join "`n") | ConvertFrom-Json
foreach ($property in $outputs.PSObject.Properties) {
    $state | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value.value -Force
}
Save-AetherionState $state

# Work that only needs what ARM has already created runs in the background and is joined before validation, so
# the application steps never wait for it: the monitoring add-ons (cluster) and the PostgreSQL Query Store
# settings (server). Started jobs are registered; provision-environment.ps1 joins them.
$monitoringArguments = @{ ResourceGroup = $ResourceGroup; SubscriptionId = $SubscriptionId; AksName = $state.aksName; LogAnalyticsId = $state.logAnalyticsId; AzureMonitorWorkspaceId = $state.azureMonitorWorkspaceId }
$monitoringStage = Get-Date
if ($script:monitoringJob) { Register-AetherionBackgroundJob -Job $script:monitoringJob -Name 'Monitoring add-ons (overlapped with the app steps)' -Group $infraStep -Retry ({ & $monitoringScript @monitoringArguments }.GetNewClosure()) }
else {
    # The cluster was ready before the first poll saw it (for example on a rerun): run them now.
    & $monitoringScript @monitoringArguments
    if (-not $?) { throw 'Enabling the required monitoring add-ons failed; rerun the same provisioning command.' }
    Add-AetherionTiming 'Monitoring add-ons (after the deployment)' ((Get-Date) - $monitoringStage).TotalSeconds -Group $infraStep
}
$pgScript = Join-Path $PSScriptRoot '01c-pg-query-store.ps1'
$pgArguments = @{ ResourceGroup = $ResourceGroup; SubscriptionId = $SubscriptionId }
# A background thread cannot see a test double for az (a PowerShell function), so offline tests run it inline.
if ((Get-Command az -ErrorAction SilentlyContinue).CommandType -ne 'Application') {
    & $pgScript @pgArguments
    if (-not $?) { throw 'Applying the PostgreSQL Query Store settings failed; rerun the same provisioning command.' }
}
else {
    $pgJob = Start-ThreadJob -ScriptBlock { param($path, $arguments) & $path @arguments *>&1 } -ArgumentList $pgScript, $pgArguments
    Register-AetherionBackgroundJob -Job $pgJob -Name 'PostgreSQL Query Store (overlapped with the app steps)' -Group $infraStep -Retry ({ & $pgScript @pgArguments }.GetNewClosure())
}
if ($global:AetherionJoinMonitoringLater) {
    Write-Host 'Monitoring and database settings are still being applied in the background; setup carries on and checks them before validation.' -ForegroundColor Cyan
}
else { Complete-AetherionBackgroundJobs }
# The controller head start is an optimisation only: if it did not finish or failed, 03b installs them.
if ($script:controllersJob) {
    $null = Wait-Job $script:controllersJob -Timeout 600
    $controllerSeconds = if ($script:controllersJob.PSEndTime) { ($script:controllersJob.PSEndTime - $script:controllersJob.PSBeginTime).TotalSeconds } else { ((Get-Date) - $infraStarted).TotalSeconds }
    if ($script:controllersJob.State -ne 'Completed') {
        Write-Warning 'The HTTPS controller head start did not complete; the HTTPS step will install them.'
        Stop-Job $script:controllersJob -ErrorAction SilentlyContinue
    }
    else { Add-AetherionTiming 'HTTPS controllers (overlapped with the database)' $controllerSeconds -Group $infraStep }
    $null = Receive-Job $script:controllersJob -ErrorAction SilentlyContinue
    Remove-Job $script:controllersJob -Force -ErrorAction SilentlyContinue
}
Write-Host 'Infrastructure reconciled and required monitoring enabled.' -ForegroundColor Green
Write-Warning 'The git-ignored state contains credentials. Do not commit or share it.'
exit 0
