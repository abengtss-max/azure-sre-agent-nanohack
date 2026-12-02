#Requires -Version 7.0
# Aetherion AirOps - one-shot environment provisioning wrapper.
# Runs the full environment build end to end so attendees only run ONE command:
#
#   ./provision-environment.ps1
#
# Steps: preflight -> register providers -> deploy infra/app -> HTTPS/Grafana -> validate.
# Safe to re-run: each underlying step is idempotent.
# On success it opens the tabs attendees need (Operations Center, Grafana, Azure portal
# resource group). Pass -NoLaunch to skip opening browser tabs.

param(
    [string]$ResourceGroup = "rg-aetherion",
    [string]$SubscriptionId = "",
    [string]$Location = "swedencentral",
    [string]$NamePrefix = "aetherion",
    [ValidateRange(1, 5)][int]$AksNodeCount = 2,
    [string]$AksNodeVmSize = "Standard_D4s_v5",
    # Resolve the latest available patch of the event's supported minor version.
    [string]$KubernetesVersion = "1.35",
    [ValidateSet("Consumption", "Developer")]
    [string]$ApimSkuName = "Consumption",
    [string]$PgSkuName = "Standard_D2ds_v5",
    [ValidateSet("Burstable", "GeneralPurpose")]
    [string]$PgSkuTier = "GeneralPurpose",
    [string]$ReleaseFile = "",
    [switch]$BuildImage,
    [switch]$PreflightOnly,
    [switch]$UseAzureMonitorDashboard,
    [ValidatePattern('^$|^[a-zA-Z0-9_-]{1,40}$')][string]$PortalDatasourceUid = '',
    [switch]$SkipProviders,
    [switch]$SkipValidate,
    [switch]$NoBanner,
    [switch]$NoLaunch,
    # Delete a failed attempt (after you confirm) and start again in another EU region.
    [switch]$Relocate,
    # Rehearsal only: start in -Location without the capacity checks, to see a real regional failure.
    [switch]$RehearseRegionFailure,
    [ValidateRange(0, 2)][int]$RelocationCount = 0,
    [string[]]$AvoidRegion = @()
)

$ErrorActionPreference = "Stop"
$start = Get-Date
$here = $PSScriptRoot
. (Join-Path $here 'environment-lib.ps1')
. (Join-Path $here 'preflight-lib.ps1')
. (Join-Path $here 'region-lib.ps1')
$script:BoundParameters = @{} + $PSBoundParameters
$existing = Read-AetherionState -AllowMissing
if ($existing) {
    if ($SubscriptionId -and $SubscriptionId -ne (Get-AetherionStateSubscriptionId $existing)) {
        throw 'Existing state belongs to another subscription. Use a separate lab clone or attach to the intended environment explicitly.'
    }
    if (-not $PSBoundParameters.ContainsKey('ResourceGroup')) { $ResourceGroup = $existing.resourceGroup }
    if ($existing.resourceGroup -ne $ResourceGroup) { throw "Existing state belongs to '$($existing.resourceGroup)', not '$ResourceGroup'." }
    foreach ($setting in 'Location', 'NamePrefix', 'KubernetesVersion', 'ApimSkuName', 'PgSkuName', 'PgSkuTier', 'AksNodeCount', 'AksNodeVmSize') {
        if (-not $PSBoundParameters.ContainsKey($setting) -and $existing.$setting) {
            Set-Variable -Name $setting -Value $existing.$setting
        }
    }
    if ($existing.location -and $existing.location -ne $Location) { throw 'An existing environment cannot be moved to another region by rerunning provisioning.' }
    if ($existing.namePrefix -and $existing.namePrefix -ne $NamePrefix) { throw 'Keep the existing name prefix when resuming this environment.' }
    if (-not $PSBoundParameters.ContainsKey('UseAzureMonitorDashboard')) { $UseAzureMonitorDashboard = [bool]$existing.useAzureMonitorDashboard }
    if (-not $PSBoundParameters.ContainsKey('PortalDatasourceUid') -and $existing.portalDatasourceUid) { $PortalDatasourceUid = $existing.portalDatasourceUid }
}
if ($UseAzureMonitorDashboard -and -not $PortalDatasourceUid) {
    throw 'The Portal dashboard pilot needs -PortalDatasourceUid from an actual Portal dashboard export. Do not guess it; the normal Managed Grafana path remains supported.'
}

$script:stepLog = [Collections.Generic.List[object]]::new()
$script:stepName = $null
$script:stepStart = Get-Date
function Close-Step {
    if ($script:stepName) { $script:stepLog.Add([pscustomobject]@{ Step = $script:stepName; Seconds = [int]((Get-Date) - $script:stepStart).TotalSeconds }) }
    $script:stepName = $null
}

function Write-Step($n, $total, $text) {
    Close-Step
    $script:stepName = $text
    $script:stepStart = Get-Date
    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host " STEP $n/$total  $text" -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan
}

function Show-Banner {
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
    $art = @(
        " █████╗  ██╗ ██████╗   ██████╗  ██████╗  ███████╗",
        "██╔══██╗ ██║ ██╔══██╗ ██╔═══██╗ ██╔══██╗ ██╔════╝",
        "███████║ ██║ ██████╔╝ ██║   ██║ ██████╔╝ ███████╗",
        "██╔══██║ ██║ ██╔══██╗ ██║   ██║ ██╔═══╝  ╚════██║",
        "██║  ██║ ██║ ██║  ██║ ╚██████╔╝ ██║      ███████║",
        "╚═╝  ╚═╝ ╚═╝ ╚═╝  ╚═╝  ╚═════╝  ╚═╝      ╚══════╝"
    )
    Write-Host ""
    foreach ($line in $art) { Write-Host "   $line" -ForegroundColor Cyan }
    Write-Host ""
    Write-Host "        ✈  A E T H E R I O N   A I R O P S  ✈" -ForegroundColor White
    Write-Host ""
    Write-Host "   ╔══════════════════════════════════════════════════════════╗" -ForegroundColor DarkCyan
    Write-Host "   ║  AZURE SRE AGENT NANOHACK   ·  OPERATION CLEAR SKIES      ║" -ForegroundColor DarkCyan
    Write-Host "   ║                                                          ║" -ForegroundColor DarkCyan
    Write-Host "   ║  Mission   : Keep a Tier-0 aviation platform flying      ║" -ForegroundColor DarkCyan
    Write-Host "   ║  Stack     : AKS · APIM · PostgreSQL · Redis · Grafana   ║" -ForegroundColor DarkCyan
    Write-Host "   ║  Agent     : Reader → Contributor → Autonomous           ║" -ForegroundColor DarkCyan
    Write-Host "   ║  Status    : PROVISIONING FLIGHT DECK...                 ║" -ForegroundColor DarkCyan
    Write-Host "   ╚══════════════════════════════════════════════════════════╝" -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "   🛫 Spinning up runways ......... AKS cluster"       -ForegroundColor Gray
    Write-Host "   📡 Raising control tower ....... API Management"    -ForegroundColor Gray
    Write-Host "   🗄  Fueling data systems ........ PostgreSQL + Redis" -ForegroundColor Gray
    Write-Host "   📊 Lighting the dashboards ..... Grafana + Monitor" -ForegroundColor Gray
    Write-Host "   🧠 Prepping the SRE Agent ...... Knowledge base ready" -ForegroundColor Gray
    Write-Host ""
}

# --- Preflight: make sure the tools we need are present -----------------------
if (-not $NoBanner) { Show-Banner }
Write-Host "Resource group : $ResourceGroup (auto-created)" -ForegroundColor Gray
Write-Host "Location       : $Location" -ForegroundColor Gray
Write-Host ""

foreach ($tool in @("az", "kubectl", "helm")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required tool '$tool' is not installed or not on PATH. Install it and retry."
    }
}

if ($SubscriptionId) {
    az account set --subscription $SubscriptionId
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Selecting the assigned subscription'
}
$account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading the account; run az login first'
if ($existing) { Assert-AetherionSubscription -State $existing -SubscriptionId $account.id }
$SubscriptionId = $account.id
if ($existing.pgServerName -and (-not $existing.pgSkuName -or -not $existing.pgSkuTier)) {
    $server = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'show', '--resource-group', $ResourceGroup,
        '--name', $existing.pgServerName, '--subscription', $SubscriptionId) -Operation 'Reading the attached PostgreSQL tier before a retry'
    if (-not $PSBoundParameters.ContainsKey('PgSkuName')) { $PgSkuName = $server.sku.name }
    if (-not $PSBoundParameters.ContainsKey('PgSkuTier')) { $PgSkuTier = $server.sku.tier }
}
Write-Host "Subscription   : $($account.name) ($($account.id))" -ForegroundColor Gray

# Deletes a failed attempt after the person confirms, picks the next EU region that really has capacity,
# and starts the whole provisioning again there. Returns $false when nothing was changed.
function Invoke-Relocation {
    param([Parameter(Mandatory)][pscustomobject]$State, [Parameter(Mandatory)][string]$FailedRegion, [string]$Reason = '')
    if ($RelocationCount -ge $script:AetherionMaxRelocations) {
        Write-Host "Setup already moved your environment $RelocationCount times. Tell your facilitator." -ForegroundColor Yellow
        return $false
    }
    $avoid = @($AvoidRegion) + $FailedRegion | Select-Object -Unique
    $removed = Invoke-AetherionRelocationCleanup -State $State -SubscriptionId $SubscriptionId -FailedRegion $FailedRegion -Reason $Reason
    if (-not $removed) { return $false }
    Write-Host 'Choosing the next region...' -ForegroundColor Cyan
    $choice = Select-AetherionRegion -SubscriptionId $SubscriptionId -Exclude $avoid -AksNodeCount $AksNodeCount -AksNodeVmSize $AksNodeVmSize `
        -PgSkuName $PgSkuName -PgSkuTier $PgSkuTier -KubernetesVersion $KubernetesVersion
    Write-AetherionProvisionLog 'relocating' @{ from = $FailedRegion; to = $choice.Region; count = $RelocationCount + 1 }
    Write-Host "Starting again in $($choice.Label)..." -ForegroundColor Cyan
    $forward = @{}
    foreach ($key in $script:BoundParameters.Keys) {
        if ($key -notin 'Relocate', 'Location', 'RelocationCount', 'AvoidRegion', 'RehearseRegionFailure') { $forward[$key] = $script:BoundParameters[$key] }
    }
    $forward.SubscriptionId = $SubscriptionId; $forward.ResourceGroup = $ResourceGroup; $forward.Location = $choice.Region
    $forward.RelocationCount = $RelocationCount + 1; $forward.AvoidRegion = $avoid; $forward.NoBanner = $true
    & $PSCommandPath @forward
    exit $LASTEXITCODE
}

if ($Relocate) {
    if (-not $existing) { throw 'There is no failed environment to relocate. Run provisioning without -Relocate.' }
    if (-not (Invoke-Relocation -State $existing -FailedRegion $existing.location -Reason 'Relocation was requested with -Relocate.')) { return }
}

# Choose the region BEFORE anything is created, for this subscription. An explicit -Location is respected as given.
if (-not $existing -and -not $PSBoundParameters.ContainsKey('Location') -and -not $RehearseRegionFailure) {
    Write-Host 'Choosing the region for your subscription (EU and EFTA only)...' -ForegroundColor Cyan
    # Probe for the AKS version the release will actually use: a pinned patch must exist in the region too.
    $probeKubernetesVersion = $KubernetesVersion
    if (-not $BuildImage -and -not $PSBoundParameters.ContainsKey('KubernetesVersion')) {
        $previewFile = if ($ReleaseFile) { $ReleaseFile } else { Join-Path $here 'release-images.json' }
        try { $preview = Read-AetherionImageRelease $previewFile; if ($preview.kubernetesVersion) { $probeKubernetesVersion = $preview.kubernetesVersion } } catch { Write-Verbose 'No release pin is available yet; probing the default AKS version.' }
    }
    try {
        $choice = Select-AetherionRegion -SubscriptionId $SubscriptionId -Preferred $Location -Exclude $AvoidRegion -AksNodeCount $AksNodeCount `
            -AksNodeVmSize $AksNodeVmSize -PgSkuName $PgSkuName -PgSkuTier $PgSkuTier -KubernetesVersion $probeKubernetesVersion
        if ($choice.Switched) { Write-Host "Using $($choice.Label): $(Get-AetherionRegionLabel $Location) cannot host everything for your subscription." -ForegroundColor Yellow }
        $Location = $choice.Region
        Write-AetherionProvisionLog 'region-chosen' @{ region = $Location; switched = [bool]$choice.Switched }
    }
    catch {
        if ($_.Exception.Message -match 'AETHERION-PROBE-UNAVAILABLE') { Write-Warning "The region check could not read Azure capacity data. Continuing with $Location and the normal preflight." }
        else { throw ($_.Exception.Message -replace '^AETHERION-NO-REGION: ', '') }
    }
}
if ($RehearseRegionFailure) { Write-Warning "REHEARSAL: capacity checks are skipped and $Location is used as given, to show a real regional failure." }
Write-Host "Region         : $(Get-AetherionRegionLabel $Location)" -ForegroundColor Gray
$preflightArguments = @{
    SubscriptionId = $SubscriptionId; ResourceGroup = $ResourceGroup; Location = $Location
    AksNodeCount = $AksNodeCount; AksNodeVmSize = $AksNodeVmSize; PgSkuName = $PgSkuName; PgSkuTier = $PgSkuTier
}
$prerequisites = Invoke-AetherionPreflight @preflightArguments -PrerequisitesOnly
if (-not $prerequisites.Pass) { throw 'Resolve the prerequisite failures before provisioning.' }
if ($PreflightOnly) {
    $result = Invoke-AetherionPreflight @preflightArguments
    if (-not $result.Pass) { throw 'Read-only preflight failed. Resolve the red checks before provisioning.' }
    return
}

if (-not $ReleaseFile) { $ReleaseFile = Join-Path $here 'release-images.json' }
$release = if (-not $BuildImage) { Read-AetherionImageRelease $ReleaseFile } else { $null }
if ($release) { Assert-AetherionPublicRelease $release }
if ($release.kubernetesVersion) {
    if (-not $PSBoundParameters.ContainsKey('KubernetesVersion') -and -not $existing.kubernetesVersion) { $KubernetesVersion = $release.kubernetesVersion }
    if ($KubernetesVersion -ne $release.kubernetesVersion) { Write-Warning "Using AKS '$KubernetesVersion' instead of release pin '$($release.kubernetesVersion)'. Existing clusters are never downgraded; certify this choice before event delivery." }
}
if (-not $existing) {
    foreach ($group in $ResourceGroup, "$ResourceGroup-loadgen") {
        $exists = az group exists --name $group --subscription $SubscriptionId --only-show-errors --output tsv
        Assert-AetherionCommand $LASTEXITCODE 'Checking that a new local environment cannot overwrite an existing resource group'
        if ($exists -notin 'true', 'false') { throw "Unknown existence state for '$group'. Resolve the Azure response before creating or attaching an environment." }
        if ($exists -eq 'true') { throw "Resource group '$group' already exists but no local state is available. Recover the existing environment explicitly with attach-environment.ps1; do not rotate its database password or overwrite it." }
    }
}
if ($BuildImage) {
    Write-Warning 'Explicit legacy ACR build selected. This builds in your subscription; use the approved prebuilt release for attendee delivery.'
}
$initial = if ($existing) { $existing } else { [pscustomobject]@{} }
foreach ($entry in @{
    edition = 'nanohack'; subscriptionId = $SubscriptionId; resourceGroup = $ResourceGroup
    location = $Location; namePrefix = $NamePrefix; kubernetesVersion = $KubernetesVersion
    pgSkuName = $PgSkuName; pgSkuTier = $PgSkuTier; aksNodeCount = $AksNodeCount
    aksNodeVmSize = $AksNodeVmSize; useAzureMonitorDashboard = [bool]$UseAzureMonitorDashboard
    portalDatasourceUid = $PortalDatasourceUid
    provisionRunId = $(if ($existing.provisionRunId) { $existing.provisionRunId } else { [guid]::NewGuid().ToString('D') })
    provisioningStatus = 'building'; imageSource = $(if ($BuildImage) { 'acr-build' } else { 'release' })
}.GetEnumerator()) { $initial | Add-Member -NotePropertyName $entry.Key -NotePropertyValue $entry.Value -Force }
if ($release) {
    foreach ($name in 'applicationImage', 'redisImage', 'databaseImage', 'loadGeneratorImage') {
        $initial | Add-Member -NotePropertyName $name -NotePropertyValue $release.$name -Force
    }
}
Save-AetherionState $initial

$totalSteps = 7
if (-not $SkipProviders) { $totalSteps++ }
if (-not $BuildImage) { $totalSteps-- }
if ($SkipValidate) { $totalSteps-- }

$step = 0
try {

# --- Step 1: providers --------------------------------------------------------
if (-not $SkipProviders) {
    $step++
    Write-Step $step $totalSteps "Registering resource providers"
    & (Join-Path $here "00-check-providers.ps1") -SubscriptionId $account.id
    if ($LASTEXITCODE -ne 0) { throw "Provider registration failed." }
}

if (-not $RehearseRegionFailure) {
    $step++
    Write-Step $step $totalSteps 'Checking capacity and agent prerequisites'
    $capacity = Invoke-AetherionPreflight @preflightArguments
    if (-not $capacity.Pass) { throw 'Capacity preflight failed. Resolve the red checks before infrastructure deployment. To let setup choose another EU region, run it again without -Location.' }
}

# --- Step 2: infrastructure ---------------------------------------------------
$step++
Write-Step $step $totalSteps "Reconciling infrastructure in the same resource group"
& (Join-Path $here "01-deploy-infra.ps1") `
    -ResourceGroup $ResourceGroup `
    -SubscriptionId $SubscriptionId `
    -Location $Location `
    -NamePrefix $NamePrefix `
    -AksNodeCount $AksNodeCount `
    -AksNodeVmSize $AksNodeVmSize `
    -KubernetesVersion $KubernetesVersion `
    -ApimSkuName $ApimSkuName `
    -PgSkuName $PgSkuName `
    -PgSkuTier $PgSkuTier `
    -CreateRegistry:$BuildImage `
    -UseAzureMonitorDashboard:$UseAzureMonitorDashboard
if ($LASTEXITCODE -ne 0) { throw "Infrastructure deployment failed." }

# --- Step 3: build & push image ----------------------------------------------
if ($BuildImage) {
$step++
Write-Step $step $totalSteps "Building and pushing the container image"
& (Join-Path $here "02-build-push-images.ps1")
if ($LASTEXITCODE -ne 0) { throw "Image build/push failed." }
}

# --- Step 4: deploy app + wire APIM + start load ------------------------------
$step++
Write-Step $step $totalSteps "Deploying the application and starting load"
& (Join-Path $here "03-deploy-app.ps1")
if ($LASTEXITCODE -ne 0) { throw "Application deployment failed." }

# --- Step 5: enable HTTPS on the domain (cert-manager + Let's Encrypt) --------
$step++
Write-Step $step $totalSteps "Enabling HTTPS on the gateway domain"
& (Join-Path $here "03b-setup-https.ps1")
if ($LASTEXITCODE -ne 0) { throw "HTTPS setup failed." }

# --- Step 6: pin the Grafana overview dashboard (home) ------------------------
$step++
Write-Step $step $totalSteps "Pinning the Grafana overview dashboard"
& (Join-Path $here "03c-setup-grafana.ps1")
if ($LASTEXITCODE -ne 0) { throw 'The Grafana dashboard could not be provisioned.' }

# --- Step 7: validate ---------------------------------------------------------
if (-not $SkipValidate) {
    $step++
    Write-Step $step $totalSteps "Validating the environment"
    $validationStarted = [DateTime]::UtcNow
    & (Join-Path $here "04-validate.ps1")
    if ($LASTEXITCODE -ne 0) {
        throw 'Validation failed. The environment is not ready; inspect the failed checks and rerun the same provisioning command.'
    }
    $validated = Read-AetherionState
    if ($validated.provisioningStatus -ne 'ready' -or -not $validated.httpsUrl -or -not $validated.liveReportReady -or
        -not $validated.validatedAtUtc -or ([DateTimeOffset]$validated.validatedAtUtc).UtcDateTime -lt $validationStarted) {
        throw 'Validation returned without a fresh ready record, trusted HTTPS and Grafana dashboard. The environment is not ready.'
    }
}

# --- Summary ------------------------------------------------------------------
$elapsed = (Get-Date) - $start
$envFile = Join-Path $here ".env.aetherion.json"
$state = Read-AetherionState
$state | Add-Member -NotePropertyName provisioningStatus -NotePropertyValue $(if ($SkipValidate) { 'unverified' } else { 'ready' }) -Force
$state | Add-Member -NotePropertyName agentRegion -NotePropertyValue $Location -Force
Save-AetherionState $state
Close-Step
Write-AetherionProvisionLog 'provisioned' @{ region = $Location; seconds = [int]$elapsed.TotalSeconds; steps = @($script:stepLog | ForEach-Object { "$($_.Step)=$($_.Seconds)s" }) }

if ($SkipValidate) {
    Write-Warning 'Provisioning finished without validation. This environment is not ready yet. Run .\scripts\04-validate.ps1 before Challenge 1.'
}
else {
Write-Host ""
Write-Host "   ██████╗ ███████╗ █████╗ ██████╗ ██╗   ██╗" -ForegroundColor Green
Write-Host "   ██╔══██╗██╔════╝██╔══██╗██╔══██╗╚██╗ ██╔╝" -ForegroundColor Green
Write-Host "   ██████╔╝█████╗  ███████║██║  ██║ ╚████╔╝ " -ForegroundColor Green
Write-Host "   ██╔══██╗██╔══╝  ██╔══██║██║  ██║  ╚██╔╝  " -ForegroundColor Green
Write-Host "   ██║  ██║███████╗██║  ██║██████╔╝   ██║   " -ForegroundColor Green
Write-Host "   ╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═════╝    ╚═╝   " -ForegroundColor Green
Write-Host ""
Write-Host "   🛬 AETHERION AIROPS IS AIRBORNE  ·  cleared for the NanoHack" -ForegroundColor Green
Write-Host "   ⏱  Total provisioning time: $([int]$elapsed.TotalMinutes) min" -ForegroundColor Green
Write-Host ""
}
if (Test-Path $envFile) {
    $state = Get-Content $envFile -Raw | ConvertFrom-Json
    $opsCenter = if ($state.httpsUrl) { $state.httpsUrl } else { "http://$($state.gatewayIp)/" }
    Write-Host "  Operations Center: $opsCenter" -ForegroundColor Gray
    Write-Host "  API Management:    $($state.apimGatewayUrl)/aetherion/api/status" -ForegroundColor Gray
    Write-Host "  Grafana:           $($state.liveReportUrl)" -ForegroundColor Gray
    Write-Host "  Resource group:    $($state.resourceGroup)" -ForegroundColor Gray
    Write-Host "  Agent region:      choose $(Get-AetherionRegionLabel $state.location) as the Region when you create your SRE Agent" -ForegroundColor Gray
    Write-Host "  Alert name:        $(if ($state.incidentAlertName) { $state.incidentAlertName } else { 'aetherion-major-incident' })" -ForegroundColor Gray
    Write-Host '  Copy these into your shift log. You create your live report in Challenge 1.' -ForegroundColor Gray
}

# --- Open the tabs the attendee needs to be successful ------------------------
if (-not $NoLaunch -and (Test-Path $envFile)) {
    $opsUrl = if ($state.httpsUrl) { $state.httpsUrl } else { "http://$($state.gatewayIp)/" }
    $subId = Get-AetherionStateSubscriptionId $state

    $tabs = [ordered]@{}
    if ($opsUrl)                 { $tabs["Operations Center"] = $opsUrl }
    if ($state.liveReportUrl) { $tabs['Grafana dashboard'] = $state.liveReportUrl }
    if ($subId -and $state.resourceGroup) {
        $tabs["Azure portal (resource group + SRE Agent)"] =
            "https://portal.azure.com/#@/resource/subscriptions/$subId/resourceGroups/$($state.resourceGroup)/overview"
    }

    if ($tabs.Count -gt 0) {
        Write-Host ""
        Write-Host "Opening your NanoHack tabs..." -ForegroundColor Cyan
        foreach ($name in $tabs.Keys) {
            Write-Host "  → $name" -ForegroundColor Gray
            try { Start-Process $tabs[$name] | Out-Null } catch { Write-Host "    (could not open automatically: $($tabs[$name]))" -ForegroundColor DarkYellow }
            Start-Sleep -Milliseconds 500
        }
        Write-Host "  (Skip this next time with -NoLaunch.)" -ForegroundColor DarkGray
    }
}

Write-Host ""
Write-Host 'Your facilitator removes the environment and agent after the event. Do not run teardown yourself.' -ForegroundColor Yellow
exit 0
}
catch {
    $failure = $_
    try {
        $lastState = Read-AetherionState -AllowMissing
        if ($lastState) {
            $lastState | Add-Member -NotePropertyName provisioningStatus -NotePropertyValue 'failed' -Force
            Save-AetherionState $lastState
        }
    }
    catch {
        Write-Warning "Could not save failed provisioning status: $($_.Exception.Message)"
    }
    if ($failure.Exception.Message -match 'AETHERION-CAPACITY\[(?<kind>\w+)\]') {
        Write-AetherionProvisionLog 'capacity-failure' @{ region = $Location; kind = $Matches.kind }
        $failedState = Read-AetherionState -AllowMissing
        $why = ($failure.Exception.Message -replace '^.*?AETHERION-CAPACITY\[\w+\]:\s*', '')
        if ($why.Length -gt 400) { $why = $why.Substring(0, 400) + '...' }
        if ($failedState -and (Invoke-Relocation -State $failedState -FailedRegion $Location -Reason $why)) { return }
        Write-Host "When you are ready, run it again with -Relocate to move to another EU region: .\scripts\provision-environment.ps1 -SubscriptionId $SubscriptionId -Relocate" -ForegroundColor Yellow
    }
    $imageArgument = if ($BuildImage) { ' -BuildImage' } else { " -ReleaseFile `"$ReleaseFile`"" }
    Write-Host "Not ready. Run it again: .\scripts\provision-environment.ps1 -SubscriptionId $SubscriptionId -ResourceGroup $ResourceGroup$imageArgument" -ForegroundColor Yellow
    throw $failure
}
