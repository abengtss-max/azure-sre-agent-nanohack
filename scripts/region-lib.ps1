#Requires -Version 7.0
# Region selection, deployment watching and guarded relocation for provision-environment.ps1.
#
# Design (see edition/provisioning-region-fallback-design.md):
#   1. Choose the region BEFORE anything is created, per subscription, inside the EU and EFTA.
#   2. Watch the infrastructure deployment and stop at the first capacity failure.
#   3. Relocate the WHOLE environment, and only after a person types the resource group name.
# This is a new file on purpose: the shared MicroHack scripts only get small call-outs.
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

# Ordered preference, EU and EFTA only, and only regions where the SRE Agent is offered.
$script:AetherionRegionCandidates = @(
    [pscustomobject]@{ Name = 'swedencentral';   Label = 'Sweden Central' }
    [pscustomobject]@{ Name = 'francecentral';   Label = 'France Central' }
    [pscustomobject]@{ Name = 'switzerlandnorth'; Label = 'Switzerland North' }
    [pscustomobject]@{ Name = 'italynorth';      Label = 'Italy North' }
    [pscustomobject]@{ Name = 'spaincentral';    Label = 'Spain Central' }
)
$script:AetherionMaxRelocations = 2

function Get-AetherionRegionLabel {
    param([Parameter(Mandatory)][string]$Name)
    $known = $script:AetherionRegionCandidates | Where-Object { $_.Name -eq $Name.ToLowerInvariant() } | Select-Object -First 1
    if ($known) { return $known.Label }
    return $Name
}

function Get-AetherionRegionCandidates {
    param([string]$Preferred = 'swedencentral', [string[]]$Exclude = @())
    $names = @($script:AetherionRegionCandidates.Name)
    $preferredName = $Preferred.ToLowerInvariant()
    $ordered = @()
    if ($preferredName -in $names) { $ordered += $preferredName }
    $ordered += @($names | Where-Object { $_ -ne $preferredName })
    return @($ordered | Where-Object { $_.ToLowerInvariant() -notin @($Exclude | ForEach-Object { $_.ToLowerInvariant() }) })
}

# Runs several read-only az calls, in parallel when az is the real executable. A test double
# for az (a PowerShell function) lives in this runspace only, so it is called serially.
function Invoke-AetherionAzBatch {
    param([Parameter(Mandatory)][object[]]$Calls)
    $isTestDouble = (Get-Command az -ErrorAction SilentlyContinue).CommandType -ne 'Application'
    $run = {
        param($call)
        $azArguments = @($call.Arguments)
        $out = & az @azArguments --only-show-errors --output json 2>$null
        [pscustomobject]@{ Key = $call.Key; Exit = $LASTEXITCODE; Text = ($out -join "`n") }
    }
    if ($isTestDouble -or $Calls.Count -le 1) { return @($Calls | ForEach-Object { & $run $_ }) }
    $text = $run.ToString()
    return @($Calls | ForEach-Object -ThrottleLimit 6 -Parallel { & ([scriptblock]::Create($using:text)) $_ })
}

function ConvertFrom-AetherionFact {
    param($Fact)
    if (-not $Fact -or $Fact.Exit -ne 0 -or [string]::IsNullOrWhiteSpace($Fact.Text)) { return $null }
    try { return ,($Fact.Text | ConvertFrom-Json -NoEnumerate) } catch { return $null }
}

function ConvertTo-AetherionRegionName { param([string]$Value) return ($Value -replace '[^a-zA-Z0-9]', '').ToLowerInvariant() }

# Locations Azure advertises for the services the environment needs. Read once, used for every region.
function Get-AetherionRegionProviderFacts {
    param([Parameter(Mandatory)][string]$SubscriptionId)
    $targets = @(
        @{ Key = 'agent';   Namespace = 'Microsoft.App';               Type = 'agents' }
        @{ Key = 'apim';    Namespace = 'Microsoft.ApiManagement';     Type = 'service' }
        @{ Key = 'grafana'; Namespace = 'Microsoft.Dashboard';         Type = 'grafana' }
        @{ Key = 'aci';     Namespace = 'Microsoft.ContainerInstance'; Type = 'containerGroups' }
    )
    $calls = foreach ($target in $targets) {
        @{ Key = $target.Key; Arguments = @('provider', 'show', '--namespace', $target.Namespace, '--subscription', $SubscriptionId,
            '--query', "resourceTypes[?resourceType=='$($target.Type)'].locations | [0]") }
    }
    $facts = @{}
    foreach ($result in (Invoke-AetherionAzBatch -Calls @($calls))) {
        $parsed = ConvertFrom-AetherionFact $result
        if ($null -eq $parsed) { throw "Could not read where $($result.Key) is offered." }
        $facts[$result.Key] = @(@($parsed) | ForEach-Object { ConvertTo-AetherionRegionName ([string]$_) })
    }
    return $facts
}

# Raw, read-only facts for one region and this subscription.
function Get-AetherionRegionFacts {
    param(
        [Parameter(Mandatory)][string]$Location,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [string]$AksNodeVmSize = 'Standard_D4s_v5'
    )
    $calls = @(
        @{ Key = 'pg';    Arguments = @('postgres', 'flexible-server', 'list-skus', '--location', $Location, '--subscription', $SubscriptionId) }
        @{ Key = 'vmsku'; Arguments = @('vm', 'list-skus', '--location', $Location, '--size', $AksNodeVmSize, '--resource-type', 'virtualMachines', '--subscription', $SubscriptionId) }
        @{ Key = 'usage'; Arguments = @('vm', 'list-usage', '--location', $Location, '--subscription', $SubscriptionId) }
        @{ Key = 'aks';   Arguments = @('aks', 'get-versions', '--location', $Location, '--subscription', $SubscriptionId) }
        @{ Key = 'aci';   Arguments = @('rest', '--method', 'get', '--uri', "https://management.azure.com/subscriptions/$SubscriptionId/providers/Microsoft.ContainerInstance/locations/$Location/usages?api-version=2023-05-01") }
    )
    $facts = @{}
    foreach ($result in (Invoke-AetherionAzBatch -Calls $calls)) { $facts[$result.Key] = $result }
    return $facts
}

# Rehearsal only: AETHERION_SIMULATE_UNAVAILABLE="postgres@swedencentral,agent@francecentral".
function Get-AetherionSimulatedShortages {
    $raw = $env:AETHERION_SIMULATE_UNAVAILABLE
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    return @($raw -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ -match '^(postgres|vm|quota|aks|agent|apim|grafana|aci)@[a-z0-9]+$' })
}

# Pure decision: does this region offer everything, for this subscription?
function Test-AetherionRegionFacts {
    param(
        [Parameter(Mandatory)]$Facts,
        [Parameter(Mandatory)]$ProviderFacts,
        [Parameter(Mandatory)][string]$Location,
        [int]$AksNodeCount = 2,
        [string]$AksNodeVmSize = 'Standard_D4s_v5',
        [string]$PgSkuName = 'Standard_D2ds_v5',
        [string]$PgSkuTier = 'GeneralPurpose',
        [string]$KubernetesVersion = '1.35'
    )
    $region = $Location.ToLowerInvariant()
    $label = Get-AetherionRegionLabel $region
    $failures = [Collections.Generic.List[string]]::new()

    foreach ($pair in @(@('agent', 'The SRE Agent'), @('apim', 'API Management'), @('grafana', 'Managed Grafana'), @('aci', 'Container Instances'))) {
        if ($region -notin @($ProviderFacts[$pair[0]])) { $failures.Add("$($pair[1]) is not offered in $label.") }
    }

    $pg = ConvertFrom-AetherionFact $Facts.pg
    if ($null -eq $pg) { $failures.Add('PostgreSQL capabilities could not be read.') }
    elseif (-not (Test-AetherionPgSku -Capabilities $pg -SkuName $PgSkuName -Tier $PgSkuTier)) { $failures.Add("PostgreSQL $PgSkuTier $PgSkuName is not offered in $label.") }

    $vm = ConvertFrom-AetherionFact $Facts.vmsku
    $vmEntry = if ($null -eq $vm) { $null } else { @($vm) | Where-Object { $_.name -eq $AksNodeVmSize } | Select-Object -First 1 }
    if ($null -eq $vm) { $failures.Add('VM sizes could not be read.') }
    elseif (-not $vmEntry) { $failures.Add("VM size $AksNodeVmSize is not offered in $label.") }
    elseif (@($vmEntry.restrictions | Where-Object { $_.type -eq 'Location' }).Count -gt 0) { $failures.Add("VM size $AksNodeVmSize is restricted for this subscription in $label.") }

    $usage = ConvertFrom-AetherionFact $Facts.usage
    if ($null -eq $usage) { $failures.Add('VM quota could not be read.') }
    elseif ($AksNodeVmSize -match '^Standard_D(\d+)(a?)s_v5$') {
        $cores = [int]$Matches[1]
        $familyName = if ($Matches[2]) { 'standardDASv5Family' } else { 'standardDSv5Family' }
        $total = @($usage) | Where-Object { $_.name.value -eq 'cores' } | Select-Object -First 1
        $family = @($usage) | Where-Object { $_.name.value -eq $familyName } | Select-Object -First 1
        if (-not $total -or -not $family) { $failures.Add("VM quota for $familyName was not returned.") }
        else {
            $available = [math]::Min([int]$total.limit - [int]$total.currentValue, [int]$family.limit - [int]$family.currentValue)
            $required = ($AksNodeCount + 2) * $cores
            if ($available -lt $required) { $failures.Add("Only $available vCPU of quota left in $label; $required needed at the autoscale ceiling.") }
        }
    }
    else { $failures.Add("VM size $AksNodeVmSize is not supported by the region check.") }

    $aks = ConvertFrom-AetherionFact $Facts.aks
    if ($null -eq $aks) { $failures.Add('AKS versions could not be read.') }
    else {
        try { $null = Resolve-AetherionKubernetesVersion -Available $aks -Requested $KubernetesVersion -CurrentVersion $null }
        catch { $failures.Add("AKS $KubernetesVersion is not offered in $label.") }
    }

    $aci = ConvertFrom-AetherionFact $Facts.aci
    $aciGroups = if ($null -eq $aci) { $null } else { @($aci.value) | Where-Object { $_.name.value -eq 'ContainerGroups' } | Select-Object -First 1 }
    if (-not $aciGroups) { $failures.Add('Container Instances quota could not be read.') }
    elseif (([int]$aciGroups.limit - [int]$aciGroups.currentValue) -lt 1) { $failures.Add("No Container Instances group quota left in $label.") }

    foreach ($shortage in (Get-AetherionSimulatedShortages)) {
        $service, $where = $shortage -split '@'
        if ($where -eq $region) { $failures.Add("Simulated shortage (rehearsal): $service in $label.") }
    }
    return [pscustomobject]@{ Region = $region; Label = $label; Pass = ($failures.Count -eq 0); Failures = $failures.ToArray() }
}

# Probe the preferred region first, then the others in order. Nothing is created.
function Select-AetherionRegion {
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [string]$Preferred = 'swedencentral',
        [string[]]$Exclude = @(),
        [int]$AksNodeCount = 2,
        [string]$AksNodeVmSize = 'Standard_D4s_v5',
        [string]$PgSkuName = 'Standard_D2ds_v5',
        [string]$PgSkuTier = 'GeneralPurpose',
        [string]$KubernetesVersion = '1.35'
    )
    $order = Get-AetherionRegionCandidates -Preferred $Preferred -Exclude $Exclude
    if ($order.Count -eq 0) { throw 'AETHERION-NO-REGION: No EU or EFTA region is left to try. Tell your facilitator.' }
    if ((Get-AetherionSimulatedShortages).Count -gt 0) { Write-Warning "REHEARSAL: simulated shortages are active ($($env:AETHERION_SIMULATE_UNAVAILABLE))." }
    $providerFacts = Get-AetherionRegionProviderFacts -SubscriptionId $SubscriptionId
    $results = [Collections.Generic.List[object]]::new()
    $readable = 0
    foreach ($region in $order) {
        try {
            $facts = Get-AetherionRegionFacts -Location $region -SubscriptionId $SubscriptionId -AksNodeVmSize $AksNodeVmSize
            $result = Test-AetherionRegionFacts -Facts $facts -ProviderFacts $providerFacts -Location $region -AksNodeCount $AksNodeCount `
                -AksNodeVmSize $AksNodeVmSize -PgSkuName $PgSkuName -PgSkuTier $PgSkuTier -KubernetesVersion $KubernetesVersion
            $readable++
        }
        catch { $result = [pscustomobject]@{ Region = $region; Label = (Get-AetherionRegionLabel $region); Pass = $false; Failures = @("Could not be checked: $($_.Exception.Message)") } }
        $results.Add($result)
        if ($result.Pass) {
            Write-Host "  [PASS] $($result.Label)" -ForegroundColor Green
            return [pscustomobject]@{ Region = $result.Region; Label = $result.Label; Switched = ($result.Region -ne $Preferred.ToLowerInvariant()); Results = $results.ToArray() }
        }
        Write-Host "  [FAIL] $($result.Label): $($result.Failures -join ' ')" -ForegroundColor Yellow
    }
    if ($readable -eq 0) { throw 'AETHERION-PROBE-UNAVAILABLE: The region check could not read Azure capacity data.' }
    throw ("AETHERION-NO-REGION: No EU or EFTA region can host the environment for this subscription right now. Tell your facilitator.`n" +
        (($results | ForEach-Object { "  $($_.Label): $($_.Failures -join ' ')" }) -join "`n"))
}

# --- Deployment failures ----------------------------------------------------------------
function Get-AetherionDeploymentFailureKind {
    param([AllowEmptyString()][string]$Text)
    $policy = 'RequestDisallowedByPolicy|PolicyViolation|AuthorizationFailed|LinkedAuthorizationFailed'
    $definitive = 'SkuNotAvailable|SkuNotSupported|NotAvailableForSubscription|LocationNotAvailableForResourceType|LocationIsOfflineForProvisioning|RegionIsOffline|ProvisioningDisabled|InsufficientVCPUQuota|QuotaExceeded|SubscriptionIsOverQuotaForSku|ServerSkuNotSupported|UnsupportedLocation|is not available in location|not available in this region|We do not have sufficient capacity|should be in: \[\]'
    $transient = 'AllocationFailed|ZonalAllocationFailed|OverconstrainedAllocationRequest|OverconstrainedZonalAllocationRequest'
    # Evidence (Norway East, 1 Dec 2026): AKS reported AllocationFailed with "We do not have sufficient capacity for the
    # requested VM size in this region", and PostgreSQL ParameterOutOfRange "The value of the 'Version' should be in: []".
    # Both are definitive: waiting and retrying in the same region does not help.
    # A policy error wins: moving region would not help.
    if ($Text -match $policy) { return [pscustomobject]@{ Kind = 'Policy'; Code = $Matches[0] } }
    if ($Text -match $definitive) { return [pscustomobject]@{ Kind = 'CapacityDefinitive'; Code = $Matches[0] } }
    if ($Text -match $transient) { return [pscustomobject]@{ Kind = 'CapacityTransient'; Code = $Matches[0] } }
    return [pscustomobject]@{ Kind = 'Other'; Code = '' }
}

# Starts the infrastructure deployment and watches it. The first failed operation is classified at
# once: a capacity failure cancels the deployment and stops the wait, instead of waiting for the
# whole deployment to fail. Returns the outputs JSON.
function Invoke-AetherionInfraDeployment {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$ResourceGroup,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$TemplateFile,
        [Parameter(Mandatory)][string[]]$Parameters,
        [int]$PollSeconds = 20,
        [int]$TimeoutMinutes = 90
    )
    # Azure can reject the template at once (for example a SKU that does not exist in the region):
    # that arrives on stderr with a non-zero exit, and is classified like any later failure.
    $startOutput = az deployment group create --name $Name --resource-group $ResourceGroup --subscription $SubscriptionId `
        --template-file $TemplateFile --parameters @Parameters --no-wait --only-show-errors 2>&1
    if ($LASTEXITCODE -ne 0) {
        $startText = ($startOutput | ForEach-Object { "$_" }) -join ' '
        $startKind = Get-AetherionDeploymentFailureKind $startText
        if ($startKind.Kind -like 'Capacity*') { throw "AETHERION-CAPACITY[$($startKind.Kind)]: $($startKind.Code). Azure rejected the deployment in this region. $startText" }
        throw "Starting the infrastructure deployment failed ($($startKind.Kind)): $startText"
    }
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $provisioningState = az deployment group show --name $Name --resource-group $ResourceGroup --subscription $SubscriptionId `
            --query properties.provisioningState --output tsv --only-show-errors
        Assert-AetherionCommand $LASTEXITCODE 'Reading the infrastructure deployment state'
        $provisioningState = "$provisioningState".Trim()
        $failedJson = az deployment operation group list --name $Name --resource-group $ResourceGroup --subscription $SubscriptionId `
            --query "[?properties.provisioningState=='Failed'].properties.statusMessage" --only-show-errors --output json 2>$null
        $failedText = if ($LASTEXITCODE -eq 0 -and $failedJson) { (($failedJson -join "`n") | ConvertFrom-Json | ConvertTo-Json -Depth 12 -Compress) } else { '' }
        if ($failedText -and $failedText -ne '[]') {
            $kind = Get-AetherionDeploymentFailureKind $failedText
            if ($kind.Kind -like 'Capacity*') {
                az deployment group cancel --name $Name --resource-group $ResourceGroup --subscription $SubscriptionId --only-show-errors 2>$null | Out-Null
                throw "AETHERION-CAPACITY[$($kind.Kind)]: $($kind.Code). Azure cannot provide a resource in this region. $failedText"
            }
            if ($provisioningState -in 'Failed', 'Canceled') { throw "Infrastructure deployment failed ($($kind.Kind)): $failedText" }
        }
        if ($provisioningState -eq 'Succeeded') {
            $outputs = az deployment group show --name $Name --resource-group $ResourceGroup --subscription $SubscriptionId `
                --query properties.outputs --output json --only-show-errors
            Assert-AetherionCommand $LASTEXITCODE 'Reading the infrastructure outputs'
            return $outputs
        }
        if ($provisioningState -in 'Failed', 'Canceled') { throw "Infrastructure deployment $provisioningState. $failedText" }
        if ((Get-Date) -gt $deadline) { throw "Infrastructure deployment did not finish within $TimeoutMinutes minutes." }
        Start-Sleep -Seconds $PollSeconds
    }
}

# --- Log (no secrets) ---------------------------------------------------------------------
function Write-AetherionProvisionLog {
    param([Parameter(Mandatory)][string]$Event, [hashtable]$Data = @{}, [string]$Path = $(if ($env:AETHERION_PROVISION_LOG) { $env:AETHERION_PROVISION_LOG } else { Join-Path $PSScriptRoot '.provision-log.jsonl' }))
    $entry = [ordered]@{ utc = [DateTime]::UtcNow.ToString('o'); event = $Event }
    foreach ($key in $Data.Keys) { $entry[$key] = $Data[$key] }
    try { Add-Content -LiteralPath $Path -Value ($entry | ConvertTo-Json -Compress -Depth 5) -Encoding utf8 } catch { Write-Verbose "Provision log not written: $($_.Exception.Message)" }
}

# --- Relocation ---------------------------------------------------------------------------
# Only groups this run created are ever candidates: tagged aetherionEdition=nanohack, and the main
# group also carries this run's id. An environment already marked ready is never relocated.
function Get-AetherionRelocationPlan {
    param([Parameter(Mandatory)][pscustomobject]$State, [Parameter(Mandatory)][string]$SubscriptionId)
    if ($State.provisioningStatus -eq 'ready') { throw 'Refusing to relocate an environment that is already ready.' }
    if ($State.edition -ne 'nanohack') { throw 'Refusing to relocate: the local state is not a NanoHack environment.' }
    if (-not $State.resourceGroup -or -not $State.provisionRunId) { throw 'Refusing to relocate: the state does not record which run created the environment.' }
    $groups = [Collections.Generic.List[object]]::new()
    foreach ($name in $State.resourceGroup, "$($State.resourceGroup)-loadgen") {
        $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $name, '--subscription', $SubscriptionId) -Operation "Checking resource group $name"
        if (-not $exists) { continue }
        $group = Invoke-AetherionAzJson -Arguments @('group', 'show', '--name', $name, '--subscription', $SubscriptionId) -Operation "Reading resource group $name"
        if ($group.tags.aetherionEdition -ne 'nanohack') { throw "Refusing to delete '$name': it is not tagged aetherionEdition=nanohack, so this setup did not create it." }
        if ($name -eq $State.resourceGroup -and $group.tags.aetherionRunId -ne $State.provisionRunId) { throw "Refusing to delete '$name': it was not created by this provisioning run." }
        $resources = Invoke-AetherionAzJson -Arguments @('resource', 'list', '--resource-group', $name, '--subscription', $SubscriptionId) -Operation "Listing resources in $name"
        $groups.Add([pscustomobject]@{ Name = $name; Location = $group.location; Resources = @(@($resources) | ForEach-Object { "$($_.type) $($_.name)" }) })
    }
    return [pscustomobject]@{ Groups = $groups.ToArray() }
}

function Wait-AetherionGroupGone {
    param([string]$Name, [string]$SubscriptionId, [int]$TimeoutMinutes = 45)
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $Name, '--subscription', $SubscriptionId) -Operation "Checking whether $Name is gone"
        if (-not $exists) { return }
        if ((Get-Date) -gt $deadline) { throw "Deleting '$Name' has not finished within $TimeoutMinutes minutes. Nothing else was changed. Tell your facilitator." }
        Start-Sleep -Seconds 20
    }
}

# Returns $true when the attempt was removed and the state set aside, $false when a person declined.
function Invoke-AetherionRelocationCleanup {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$FailedRegion,
        [string]$Reason = '',
        [string]$StatePath = (Join-Path $PSScriptRoot '.env.aetherion.json'),
        [int]$TimeoutMinutes = 45
    )
    $plan = Get-AetherionRelocationPlan -State $State -SubscriptionId $SubscriptionId
    $label = Get-AetherionRegionLabel $FailedRegion
    Write-Host ''
    Write-Host "Setup could not finish in $label." -ForegroundColor Yellow
    if ($Reason) { Write-Host "  Reason: $Reason" -ForegroundColor Gray }
    Write-Host 'To continue, setup must delete this failed attempt and start again in another EU region.' -ForegroundColor Yellow
    if ($plan.Groups.Count -eq 0) { Write-Host '  Nothing exists in Azure yet, so nothing needs deleting.' -ForegroundColor Gray }
    foreach ($group in $plan.Groups) {
        Write-Host "  Will delete resource group '$($group.Name)' ($($group.Resources.Count) resources)" -ForegroundColor Yellow
        foreach ($resource in ($group.Resources | Select-Object -First 12)) { Write-Host "    $resource" -ForegroundColor DarkGray }
        if ($group.Resources.Count -gt 12) { Write-Host "    ... and $($group.Resources.Count - 12) more" -ForegroundColor DarkGray }
    }
    Write-Host '  Setup never deletes anything else. Ask your facilitator if you are unsure.' -ForegroundColor Gray
    $main = $State.resourceGroup
    try { $typed = Read-Host "Type the resource group name ($main) to delete it and continue, or press Enter to stop" }
    catch { Write-AetherionProvisionLog 'relocation-refused' @{ region = $FailedRegion; why = 'no keyboard' }; throw 'Relocation needs a person to confirm at the keyboard. Nothing was deleted.' }
    if ($typed -cne $main) {
        Write-AetherionProvisionLog 'relocation-declined' @{ region = $FailedRegion }
        Write-Host 'Nothing was deleted.' -ForegroundColor Yellow
        return $false
    }
    Write-AetherionProvisionLog 'relocation-confirmed' @{ region = $FailedRegion; groups = @($plan.Groups.Name) }
    foreach ($group in $plan.Groups) {
        Write-Host "Deleting '$($group.Name)'..." -ForegroundColor Cyan
        az group delete --name $group.Name --subscription $SubscriptionId --yes --no-wait --only-show-errors | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Deleting resource group $($group.Name)"
    }
    foreach ($group in $plan.Groups) { Wait-AetherionGroupGone -Name $group.Name -SubscriptionId $SubscriptionId -TimeoutMinutes $TimeoutMinutes }
    # A deleted API Management name stays reserved until purged: purge only this environment's own.
    $deleted = Invoke-AetherionAzJson -Arguments @('apim', 'deletedservice', 'list', '--subscription', $SubscriptionId) -Operation 'Checking soft-deleted API Management services'
    foreach ($service in @(@($deleted) | Where-Object { $_.serviceId -and $_.serviceId -match "/resourceGroups/$([regex]::Escape($main))/" -and (ConvertTo-AetherionRegionName $_.location) -eq $FailedRegion })) {
        Write-Host "Purging this attempt's soft-deleted API Management '$($service.name)'..." -ForegroundColor Cyan
        az apim deletedservice purge --service-name $service.name --location $service.location --subscription $SubscriptionId --only-show-errors | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Purging API Management $($service.name)"
    }
    if (Test-Path -LiteralPath $StatePath) {
        $aside = "$StatePath.failed-$FailedRegion-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
        Move-Item -LiteralPath $StatePath -Destination $aside -Force
        Write-Host "The old local state was kept as $(Split-Path $aside -Leaf). It holds credentials: do not share it." -ForegroundColor Gray
    }
    Write-AetherionProvisionLog 'relocation-cleaned' @{ region = $FailedRegion }
    return $true
}
