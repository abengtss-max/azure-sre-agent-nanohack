#Requires -Version 7.0
# Region selection, deployment watching and guarded relocation for provision-environment.ps1.
#
# Design (see edition/provisioning-region-fallback-design.md):
#   1. Choose the region BEFORE anything is created, per subscription, inside the EU and EFTA.
#   2. Watch the infrastructure deployment and stop at the first capacity failure.
#   3. Relocate the WHOLE environment, and only after a person types the resource group name.
# This is a new file on purpose: the shared MicroHack scripts only get small call-outs.
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
. (Join-Path $PSScriptRoot 'resilience-lib.ps1')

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
    # The built-in "Allowed locations" policies, read in the same batch. A policy that cannot be read is simply not known.
    $calls = @($calls) + @(@{ Key = 'policy'; Arguments = @('policy', 'assignment', 'list', '--subscription', $SubscriptionId, '--disable-scope-strict-match',
        '--query', "[?contains(policyDefinitionId, 'e56962a6-4747-49cd-b67b-bf8b01975c4c') || contains(policyDefinitionId, 'e765b5de-1225-4ba3-bd56-1ac6695af988')].{scope:scope,p:parameters,mode:enforcementMode}") })
    $facts = @{}
    foreach ($result in (Invoke-AetherionAzBatch -Calls @($calls))) {
        $parsed = ConvertFrom-AetherionFact $result
        if ($result.Key -eq 'policy') {
            # Only assignments that apply to the whole subscription (the subscription itself or a management group above it) and are enforced.
            $allowed = [Collections.Generic.List[object]]::new()
            foreach ($assignment in @($parsed)) {
                if (-not $assignment -or $assignment.mode -eq 'DoNotEnforce') { continue }
                if ($assignment.scope -ne "/subscriptions/$SubscriptionId" -and $assignment.scope -notmatch '^/providers/Microsoft\.Management/managementGroups/') { continue }
                $list = @($assignment.p.listOfAllowedLocations.value | ForEach-Object { ConvertTo-AetherionRegionName ([string]$_) })
                if ($list.Count -gt 0) { $allowed.Add($list) }
            }
            $facts['policy'] = $allowed.ToArray()
            continue
        }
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
# Ignored unless the rehearsal acknowledgement is set (see resilience-lib.ps1).
function Get-AetherionSimulatedShortages {
    $raw = $env:AETHERION_SIMULATE_UNAVAILABLE
    if ([string]::IsNullOrWhiteSpace($raw) -or -not (Test-AetherionFaultsEnabled)) { return @() }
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

    # Azure Policy "Allowed locations": a region outside an enforced list would be denied at deployment, so it is rejected up front.
    foreach ($allowedList in @($ProviderFacts['policy'] | Where-Object { $null -ne $_ })) {
        if (@($allowedList).Count -gt 0 -and $region -notin @($allowedList)) { $failures.Add("An Azure Policy on your subscription only allows: $((@($allowedList) | ForEach-Object { Get-AetherionRegionLabel $_ }) -join ', ').") }
    }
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
# The failure taxonomy (Get-AetherionFailureKind) lives in resilience-lib.ps1. Only the two Capacity kinds can
# lead to relocation; policy, permission and connectivity problems never do.

$script:AetherionInfraDeploymentPrefix = 'aetherion-infra-'

# Infrastructure deployments of this environment that Azure is still working on. If Azure cannot be asked,
# this throws: starting a second deployment because the answer is unknown is exactly what must not happen.
function Get-AetherionActiveInfraDeployment {
    param([Parameter(Mandatory)][string]$ResourceGroup, [Parameter(Mandatory)][string]$SubscriptionId)
    $result = Invoke-AetherionAz -FaultPoint 'list' -Arguments @('deployment', 'group', 'list', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
        '--query', "[?starts_with(name, '$script:AetherionInfraDeploymentPrefix')].{name:name,state:properties.provisioningState,at:properties.timestamp}", '--output', 'json', '--only-show-errors')
    if ($result.Exit -ne 0) {
        if ($result.Error -match 'ResourceGroupNotFound|could not be found') { return @() }
        if ($result.Kind -in 'Network', 'Throttle', 'TransientControlPlane') {
            throw "AETHERION-NETWORK: Setup could not ask Azure whether an earlier deployment is still running ($($result.Kind)), so it did not start another one. $($result.Error)"
        }
        throw "Asking Azure whether an earlier deployment is still running failed ($($result.Kind)), so no new deployment was started: $($result.Error)"
    }
    if ([string]::IsNullOrWhiteSpace($result.Output)) { return @() }
    $rows = @(($result.Output | ConvertFrom-Json))
    return @($rows | Where-Object { $_.state -in 'Accepted', 'Running', 'Creating', 'Updating' } | Sort-Object at -Descending)
}

# Waits until Azure no longer reports a running infrastructure deployment (for example after a cancel).
function Wait-AetherionInfraDeploymentIdle {
    param([Parameter(Mandatory)][string]$ResourceGroup, [Parameter(Mandatory)][string]$SubscriptionId, [int]$TimeoutSeconds = 180)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while (@(Get-AetherionActiveInfraDeployment -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId).Count -gt 0) {
        if ((Get-Date) -gt $deadline) { return $false }
        Start-Sleep -Seconds 5
    }
    return $true
}

# Starts the deployment without waiting. A connection error here is ambiguous (Azure may or may not have
# received the request), so it is resolved by asking Azure for this exact deployment before any retry.
function Start-AetherionInfraDeployment {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$ResourceGroup,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$TemplateFile,
        [Parameter(Mandatory)][string[]]$Parameters,
        [double]$OutageMinutes = (Get-AetherionOutageMinutes)
    )
    $outageStarted = $null
    for ($try = 1; $true; $try++) {
        $result = Invoke-AetherionAz -FaultPoint 'start' -NoRetry -Arguments (@('deployment', 'group', 'create', '--name', $Name, '--resource-group', $ResourceGroup,
            '--subscription', $SubscriptionId, '--template-file', $TemplateFile, '--parameters') + $Parameters + @('--no-wait', '--only-show-errors'))
        if ($result.Exit -eq 0) { return [pscustomobject]@{ Name = $Name; Attached = $false } }
        $text = "$($result.Error) $($result.Output)".Trim()
        $kind = Get-AetherionFailureKind $text
        # Azure can reject the template at once (for example a SKU that does not exist in the region).
        if ($kind.Kind -like 'Capacity*') { throw "AETHERION-CAPACITY[$($kind.Kind)]: $($kind.Code). Azure rejected the deployment in this region. $text" }
        if ($kind.Kind -eq 'DeploymentConflict') {
            $active = @(Get-AetherionActiveInfraDeployment -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId)
            if ($active.Count -gt 0) { return [pscustomobject]@{ Name = $active[0].name; Attached = $true } }
        }
        if ($kind.Kind -notin 'Network', 'Throttle', 'TransientControlPlane', 'DeploymentConflict') { throw "Starting the infrastructure deployment failed ($($kind.Kind)): $text" }
        if (-not $outageStarted) { $outageStarted = Get-Date }
        # Ask Azure whether this deployment exists before deciding anything.
        while ($true) {
            $check = Invoke-AetherionAz -FaultPoint 'list' -Arguments @('deployment', 'group', 'show', '--name', $Name, '--resource-group', $ResourceGroup,
                '--subscription', $SubscriptionId, '--query', 'properties.provisioningState', '--output', 'tsv', '--only-show-errors')
            if ($check.Exit -eq 0) { return [pscustomobject]@{ Name = $Name; Attached = $true } }
            if ($check.Error -match 'DeploymentNotFound|could not be found') { break }
            if (((Get-Date) - $outageStarted).TotalMinutes -ge $OutageMinutes) {
                throw "AETHERION-NETWORK: Setup could not confirm whether Azure received the deployment '$Name' within $OutageMinutes minutes, so it did not start another. Run the same command again."
            }
            Start-Sleep -Seconds (Get-AetherionBackoffSeconds -Attempt $try -Kind $check.Kind)
        }
        if ($try -ge 5 -or ((Get-Date) - $outageStarted).TotalMinutes -ge $OutageMinutes) { throw "AETHERION-NETWORK: Azure did not accept the deployment after $try tries ($($kind.Kind)): $text" }
        Start-Sleep -Seconds (Get-AetherionBackoffSeconds -Attempt $try -Kind $kind.Kind)
    }
}

# How long each resource took inside the deployment: the evidence for where provisioning time goes.
function Get-AetherionDeploymentTimings {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$ResourceGroup, [Parameter(Mandatory)][string]$SubscriptionId)
    $result = Invoke-AetherionAz -MaxAttempts 2 -FaultPoint 'ops' -Arguments @('deployment', 'operation', 'group', 'list', '--name', $Name, '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
        '--query', '[?properties.targetResource != null].{t:properties.targetResource.resourceType,n:properties.targetResource.resourceName,d:properties.duration}', '--output', 'json', '--only-show-errors')
    if ($result.Exit -ne 0 -or [string]::IsNullOrWhiteSpace($result.Output)) { return @() }
    $rows = foreach ($row in @(($result.Output | ConvertFrom-Json))) {
        if (-not $row.d) { continue }
        try { [pscustomobject]@{ Type = $row.t; Name = $row.n; Seconds = [int][Xml.XmlConvert]::ToTimeSpan($row.d).TotalSeconds } } catch { continue }
    }
    return @($rows | Sort-Object Seconds -Descending)
}

# Starts the infrastructure deployment (or reconnects to the one Azure is already running) and watches it.
# A capacity failure cancels the deployment and stops the wait at once. A failed poll is NOT a failed
# deployment: connectivity problems are retried, and only a long outage stops the watching, with the
# deployment left running in Azure. Returns the outputs JSON.
function Invoke-AetherionInfraDeployment {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$ResourceGroup,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$TemplateFile,
        [Parameter(Mandatory)][string[]]$Parameters,
        [int]$PollSeconds = 20,
        [int]$HeartbeatSeconds = 60,
        [int]$TimeoutMinutes = 90,
        [double]$OutageMinutes = (Get-AetherionOutageMinutes),
        [scriptblock]$OnProgress
    )
    $began = Get-Date
    $lastBeat = $began
    $active = @(Get-AetherionActiveInfraDeployment -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId)
    if ($active.Count -gt 0) {
        $Name = $active[0].name
        $attached = $true
        Write-Host "Azure is already running the deployment '$Name' for this environment. Reconnecting to it instead of starting another." -ForegroundColor Cyan
        Write-AetherionProvisionLog 'deployment-reattached' @{ name = $Name; found = 'running' }
    }
    else {
        $started = Start-AetherionInfraDeployment -Name $Name -ResourceGroup $ResourceGroup -SubscriptionId $SubscriptionId -TemplateFile $TemplateFile -Parameters $Parameters -OutageMinutes $OutageMinutes
        $Name = $started.Name
        $attached = [bool]$started.Attached
        Write-AetherionProvisionLog $(if ($attached) { 'deployment-reattached' } else { 'deployment-started' }) @{ name = $Name }
    }
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $unreachableSince = $null
    $misses = 0
    while ($true) {
        $poll = Invoke-AetherionAz -FaultPoint 'poll' -MaxAttempts 3 -Arguments @('deployment', 'group', 'show', '--name', $Name, '--resource-group', $ResourceGroup,
            '--subscription', $SubscriptionId, '--query', 'properties.provisioningState', '--output', 'tsv', '--only-show-errors')
        $justStarted = -not $attached -and ((Get-Date) - $began).TotalSeconds -lt 120
        if ($poll.Exit -ne 0) {
            $retryable = $poll.Kind -in 'Network', 'Throttle', 'TransientControlPlane' -or ($justStarted -and $poll.Error -match 'DeploymentNotFound')
            if (-not $retryable) { throw "Reading the infrastructure deployment state failed ($($poll.Kind)): $($poll.Error)" }
            $misses++
            if (-not $unreachableSince) {
                $unreachableSince = Get-Date
                Write-Host "Lost contact with Azure. The deployment '$Name' keeps running there; setup keeps trying for up to $OutageMinutes minutes." -ForegroundColor Yellow
                Write-AetherionProvisionLog 'poll-lost' @{ name = $Name; kind = $poll.Kind }
            }
            if (((Get-Date) - $unreachableSince).TotalMinutes -ge $OutageMinutes) {
                Write-AetherionProvisionLog 'poll-gave-up' @{ name = $Name; minutes = $OutageMinutes }
                throw "AETHERION-NETWORK: Lost contact with Azure for $OutageMinutes minutes. The deployment '$Name' may still be running in Azure and no second one was started. Run the same command again to reconnect to it."
            }
            Start-Sleep -Seconds (Get-AetherionBackoffSeconds -Attempt $misses -Kind $poll.Kind)
            continue
        }
        if ($unreachableSince) {
            Write-Host 'Azure answered again; continuing to watch the deployment.' -ForegroundColor Green
            Write-AetherionProvisionLog 'poll-recovered' @{ name = $Name; seconds = [int]((Get-Date) - $unreachableSince).TotalSeconds }
            $unreachableSince = $null; $misses = 0
        }
        $provisioningState = "$($poll.Output)".Trim()
        $ops = Invoke-AetherionAz -MaxAttempts 2 -FaultPoint 'ops' -Arguments @('deployment', 'operation', 'group', 'list', '--name', $Name, '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
            '--query', "[?properties.provisioningState=='Failed'].properties.statusMessage", '--only-show-errors', '--output', 'json')
        $failedText = if ($ops.Exit -eq 0 -and $ops.Output) { ($ops.Output | ConvertFrom-Json | ConvertTo-Json -Depth 12 -Compress) } else { '' }
        if ($failedText -and $failedText -ne '[]') {
            $kind = Get-AetherionFailureKind $failedText
            if ($kind.Kind -like 'Capacity*') {
                $null = Invoke-AetherionAz -MaxAttempts 2 -Arguments @('deployment', 'group', 'cancel', '--name', $Name, '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId, '--only-show-errors')
                throw "AETHERION-CAPACITY[$($kind.Kind)]: $($kind.Code). Azure cannot provide a resource in this region. $failedText"
            }
            if ($provisioningState -in 'Failed', 'Canceled') { throw "Infrastructure deployment failed ($($kind.Kind)): $failedText" }
        }
        if ($provisioningState -eq 'Succeeded') {
            $outputs = Invoke-AetherionAz -FaultPoint 'poll' -MaxAttempts 3 -Arguments @('deployment', 'group', 'show', '--name', $Name, '--resource-group', $ResourceGroup,
                '--subscription', $SubscriptionId, '--query', 'properties.outputs', '--output', 'json', '--only-show-errors')
            if ($outputs.Exit -ne 0) {
                if ($outputs.Kind -in 'Network', 'Throttle', 'TransientControlPlane') { $misses++; $unreachableSince = if ($unreachableSince) { $unreachableSince } else { Get-Date }; Start-Sleep -Seconds (Get-AetherionBackoffSeconds -Attempt $misses -Kind $outputs.Kind); continue }
                throw "Reading the infrastructure outputs failed ($($outputs.Kind)): $($outputs.Error)"
            }
            $script:AetherionLastDeploymentName = $Name
            return $outputs.Output
        }
        if ($provisioningState -in 'Failed', 'Canceled') { throw "Infrastructure deployment $provisioningState. $failedText" }
        if ((Get-Date) -gt $deadline) { throw "Infrastructure deployment did not finish within $TimeoutMinutes minutes." }
        # Azure takes 8 to 11 minutes here and nothing else prints, which looks like a hang: say that it is still working.
        if (((Get-Date) - $lastBeat).TotalSeconds -ge $HeartbeatSeconds) {
            $lastBeat = Get-Date
            $waited = (Get-Date) - $began
            Write-Host ('Still working: Azure is creating your environment. Waited {0}:{1:00} so far; this step usually takes 8 to 11 minutes in total.' -f [int][math]::Floor($waited.TotalMinutes), $waited.Seconds) -ForegroundColor DarkGray
        }
        if ($OnProgress) { & $OnProgress $Name $provisioningState }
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
# Resource types the setup itself creates (the template, Azure's own add-ons for the cluster and Application Insights, and the
# load generator). A group that holds anything else is not provably ours to delete as a whole.
$script:AetherionExpectedTypes = @(
    'microsoft.operationalinsights/workspaces', 'microsoft.insights/components', 'microsoft.monitor/accounts', 'microsoft.containerregistry/registries',
    'microsoft.containerservice/managedclusters', 'microsoft.dbforpostgresql/flexibleservers', 'microsoft.apimanagement/service', 'microsoft.dashboard/grafana',
    'microsoft.dashboard/dashboards', 'microsoft.insights/actiongroups', 'microsoft.insights/metricalerts', 'microsoft.alertsmanagement/smartdetectoralertrules',
    'microsoft.alertsmanagement/prometheusrulegroups', 'microsoft.insights/datacollectionrules', 'microsoft.insights/datacollectionendpoints',
    'microsoft.operationsmanagement/solutions', 'microsoft.containerinstance/containergroups'
)

function Get-AetherionRelocationPlan {
    param([Parameter(Mandatory)][pscustomobject]$State, [Parameter(Mandatory)][string]$SubscriptionId, [string]$FailedRegion = '')
    if ($State.provisioningStatus -eq 'ready') { throw 'Refusing to relocate an environment that is already ready.' }
    if ($State.edition -ne 'nanohack') { throw 'Refusing to relocate: the local state is not a MicroHack environment.' }
    if (-not $State.resourceGroup -or -not $State.provisionRunId) { throw 'Refusing to relocate: the state does not record which run created the environment.' }
    $groups = [Collections.Generic.List[object]]::new()
    foreach ($name in $State.resourceGroup, "$($State.resourceGroup)-loadgen") {
        $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $name, '--subscription', $SubscriptionId) -Operation "Checking resource group $name"
        if (-not $exists) { continue }
        $group = Invoke-AetherionAzJson -Arguments @('group', 'show', '--name', $name, '--subscription', $SubscriptionId) -Operation "Reading resource group $name"
        if ($group.tags.aetherionEdition -ne 'nanohack') { throw "Refusing to delete '$name': it is not tagged aetherionEdition=nanohack, so this setup did not create it." }
        if ($name -eq $State.resourceGroup -and $group.tags.aetherionRunId -ne $State.provisionRunId) { throw "Refusing to delete '$name': it was not created by this provisioning run." }
        # The paired load-generator group carries the run id too; an older one without it is accepted by its exact paired name.
        if ($name -ne $State.resourceGroup -and $group.tags.aetherionRunId -and $group.tags.aetherionRunId -ne $State.provisionRunId) { throw "Refusing to delete '$name': it belongs to a different provisioning run." }
        $resources = Invoke-AetherionAzJson -Arguments @('resource', 'list', '--resource-group', $name, '--subscription', $SubscriptionId) -Operation "Listing resources in $name"
        $unexpected = @(@($resources) | Where-Object { $_.type -and $_.type.ToLowerInvariant() -notin $script:AetherionExpectedTypes } | ForEach-Object { "$($_.type) $($_.name)" })
        if ($unexpected.Count -gt 0) { throw "Refusing to delete '$name': it holds resources this setup does not create ($(($unexpected | Select-Object -First 5) -join '; ')), so the whole group cannot be proven to belong to this attempt." }
        # Groups Azure manages on behalf of resources in this group (the AKS node group, the Azure Monitor workspace group) go with their owner.
        $managed = @()
        try {
            $all = Invoke-AetherionAzJson -Arguments @('group', 'list', '--subscription', $SubscriptionId, '--query', '[?managedBy!=null].{name:name,managedBy:managedBy}') -Operation 'Listing groups managed on behalf of this environment'
            $managed = @(@($all) | Where-Object { $_.managedBy -match "/resourceGroups/$([regex]::Escape($name))/" } | ForEach-Object { $_.name })
        }
        catch { Write-Verbose "Managed groups could not be listed: $($_.Exception.Message)" }
        $groups.Add([pscustomobject]@{ Name = $name; Location = $group.location; Resources = @(@($resources) | ForEach-Object { "$($_.type) $($_.name)" }); ManagedGroups = $managed })
    }
    # A deleted API Management name stays reserved until purged: only this environment's own is ever purged.
    $softDeleted = @()
    if ($groups.Count -gt 0 -and $FailedRegion) {
        try {
            $deleted = Invoke-AetherionAzJson -Arguments @('apim', 'deletedservice', 'list', '--subscription', $SubscriptionId) -Operation 'Checking soft-deleted API Management services'
            $main = $State.resourceGroup
            $softDeleted = @(@($deleted) | Where-Object { $_.serviceId -and $_.serviceId -match "/resourceGroups/$([regex]::Escape($main))/" -and (ConvertTo-AetherionRegionName $_.location) -eq $FailedRegion } | ForEach-Object { $_.name })
        }
        catch { Write-Verbose "Soft-deleted services could not be listed: $($_.Exception.Message)" }
    }
    return [pscustomobject]@{ Groups = $groups.ToArray(); SoftDeletedApim = $softDeleted }
}

# Returns $true when a person confirmed, Azure was asked to delete the attempt and the state was set aside; $false when declined.
function Invoke-AetherionRelocationCleanup {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$FailedRegion,
        [string]$Reason = '',
        [string]$StatePath = (Join-Path $PSScriptRoot '.env.aetherion.json'),
        [string]$PendingPath = (Get-AetherionPendingCleanupPath),
        [string]$NextRegionLabel = '',
        [string]$NewGroupName = ''
    )
    $plan = Get-AetherionRelocationPlan -State $State -SubscriptionId $SubscriptionId -FailedRegion $FailedRegion
    $label = Get-AetherionRegionLabel $FailedRegion
    Write-Host ''
    Write-Host "Setup could not finish in $label." -ForegroundColor Yellow
    if ($Reason) { Write-Host "  Reason: $Reason" -ForegroundColor Gray }
    $where = if ($NextRegionLabel) { "in $NextRegionLabel" } else { 'in another EU region' }
    $into = if ($NewGroupName) { " in the new resource group '$NewGroupName'" } else { ', in a new resource group' }
    Write-Host "To continue, setup deletes this failed attempt (Azure does that in the background) and starts again $where$into." -ForegroundColor Yellow
    if ($plan.Groups.Count -eq 0) { Write-Host '  Nothing exists in Azure yet, so nothing needs deleting.' -ForegroundColor Gray }
    foreach ($group in $plan.Groups) {
        Write-Host "  Will delete resource group '$($group.Name)' ($($group.Resources.Count) resources)" -ForegroundColor Yellow
        foreach ($resource in ($group.Resources | Select-Object -First 12)) { Write-Host "    $resource" -ForegroundColor DarkGray }
        if ($group.Resources.Count -gt 12) { Write-Host "    ... and $($group.Resources.Count - 12) more" -ForegroundColor DarkGray }
        if ($group.ManagedGroups.Count -gt 0) { Write-Host "    Azure also removes the group(s) it manages for these resources: $($group.ManagedGroups -join ', ')" -ForegroundColor DarkGray }
    }
    if ($plan.SoftDeletedApim.Count -gt 0) { Write-Host "  Will purge the soft-deleted API Management name(s) this attempt reserved: $($plan.SoftDeletedApim -join ', ')" -ForegroundColor Yellow }
    Write-Host '  Setup never deletes anything else. Ask your facilitator if you are unsure.' -ForegroundColor Gray
    $main = $State.resourceGroup
    Write-AetherionProvisionLog 'relocation-prompted' @{ region = $FailedRegion; next = $NextRegionLabel; newGroup = $NewGroupName }
    try { $typed = Read-Host "Type the resource group name ($main) to delete it and continue, or press Enter to stop" }
    catch { Write-AetherionProvisionLog 'relocation-refused' @{ region = $FailedRegion; why = 'no keyboard' }; throw 'Relocation needs a person to confirm at the keyboard. Nothing was deleted.' }
    if ($typed -cne $main) {
        Write-AetherionProvisionLog 'relocation-declined' @{ region = $FailedRegion }
        Write-Host 'Nothing was deleted.' -ForegroundColor Yellow
        return $false
    }
    Write-AetherionProvisionLog 'relocation-confirmed' @{ region = $FailedRegion; groups = @($plan.Groups.Name) }
    # A lock would make Azure refuse the deletion after the first group was already accepted. Look first.
    foreach ($group in $plan.Groups) {
        $locks = Invoke-AetherionAz -MaxAttempts 3 -Arguments @('lock', 'list', '--resource-group', $group.Name, '--subscription', $SubscriptionId, '--query', '[].{name:name,level:level}', '--output', 'json', '--only-show-errors')
        if ($locks.Exit -eq 0 -and $locks.Output -and @(($locks.Output | ConvertFrom-Json)).Count -gt 0) {
            $lockNames = (@($locks.Output | ConvertFrom-Json) | ForEach-Object { "$($_.name) ($($_.level))" }) -join ', '
            Write-AetherionProvisionLog 'relocation-blocked' @{ group = $group.Name; why = 'lock' }
            throw "Azure will not delete '$($group.Name)' because it has a lock: $lockNames. Nothing was deleted and your settings are unchanged. Ask your facilitator to remove the lock, then run the same command with -Relocate."
        }
    }
    # Deleting a failed attempt takes a long time (up to ~17 minutes) and is Azure's work, not ours: it is started
    # now and the rebuild starts at once in a NEW resource group, so the attendee does not wait for it. What is
    # being deleted is recorded BEFORE each request, so the end of the run (or any later run) can confirm it
    # finished and purge the soft-deleted API Management name this attempt reserved.
    $accepted = [Collections.Generic.List[string]]::new()
    foreach ($group in $plan.Groups) {
        $entry = [pscustomobject]@{ group = $group.Name; mainGroup = $main; region = $FailedRegion; runId = $State.provisionRunId; subscription = $SubscriptionId; startedUtc = [DateTime]::UtcNow.ToString('o') }
        Add-AetherionPendingCleanup -Entries @($entry) -Path $PendingPath
        Write-Host "Asking Azure to delete '$($group.Name)' in the background..." -ForegroundColor Cyan
        $delete = Invoke-AetherionAz -Arguments @('group', 'delete', '--name', $group.Name, '--subscription', $SubscriptionId, '--yes', '--no-wait', '--only-show-errors')
        if ($delete.Exit -ne 0) {
            Remove-AetherionPendingCleanup -Group $group.Name -Path $PendingPath
            Write-AetherionProvisionLog 'relocation-delete-refused' @{ group = $group.Name; kind = $delete.Kind; accepted = $accepted.ToArray() }
            $done = if ($accepted.Count -gt 0) { " Already asked to delete: $($accepted -join ', ')." } else { '' }
            throw "Azure did not accept the deletion of '$($group.Name)' ($($delete.Kind)).$done Your settings are unchanged and nothing was built. Resolve the cause, then run the same command with -Relocate. $($delete.Error)"
        }
        $accepted.Add($group.Name)
    }
    if (Test-Path -LiteralPath $StatePath) {
        $aside = "$StatePath.failed-$FailedRegion-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
        Move-Item -LiteralPath $StatePath -Destination $aside -Force
        Write-Host "The old local state was kept as $(Split-Path $aside -Leaf). It holds credentials: do not share it." -ForegroundColor Gray
    }
    Write-AetherionProvisionLog 'relocation-cleanup-started' @{ region = $FailedRegion }
    return $true
}

# --- Pending cleanup of failed attempts -------------------------------------------------------------
function Get-AetherionPendingCleanupPath {
    if ($env:AETHERION_PENDING_CLEANUP) { return $env:AETHERION_PENDING_CLEANUP }
    return (Join-Path $PSScriptRoot '.relocation-pending.json')
}

function Read-AetherionPendingCleanup {
    param([string]$Path = (Get-AetherionPendingCleanupPath))
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    try { return @((Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json)) } catch { return @() }
}

function Add-AetherionPendingCleanup {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Entries, [string]$Path = (Get-AetherionPendingCleanupPath))
    if (@($Entries).Count -eq 0) { return }
    $all = @(Read-AetherionPendingCleanup -Path $Path) + @($Entries)
    Set-Content -LiteralPath $Path -Value (ConvertTo-Json -InputObject @($all) -Depth 4) -Encoding utf8
}

function Remove-AetherionPendingCleanup {
    param([Parameter(Mandatory)][string]$Group, [string]$Path = (Get-AetherionPendingCleanupPath))
    $left = @(Read-AetherionPendingCleanup -Path $Path | Where-Object { $_.group -ne $Group })
    if ($left.Count -eq 0) { Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue }
    else { Set-Content -LiteralPath $Path -Value (ConvertTo-Json -InputObject @($left) -Depth 4) -Encoding utf8 }
}

# The new environment gets its own name, so its names cannot collide with the attempt Azure is still deleting.
# The name is never the current group, never one being deleted, and never one that already exists in Azure.
function Get-AetherionRelocatedGroupName {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][int]$Count,
        [scriptblock]$Exists = { param($group) $false },
        [string[]]$Avoid = @()
    )
    $base = $Name -replace '-r\d+$', ''
    for ($n = $Count; $n -lt $Count + 20; $n++) {
        $candidate = "$base-r$n"
        if ($candidate -ceq $Name -or $candidate -in $Avoid -or "$candidate-loadgen" -in $Avoid) { continue }
        if (& $Exists $candidate) { continue }
        if (& $Exists "$candidate-loadgen") { continue }
        return $candidate
    }
    throw "No free resource group name was found next to '$Name'. Tell your facilitator."
}

# Confirms that Azure finished removing earlier failed attempts and purges the soft-deleted API Management name
# each one reserved. Only groups recorded when a person confirmed the deletion are ever looked at.
function Complete-AetherionPendingCleanup {
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [double]$WaitMinutes = 0,
        [string]$Path = (Get-AetherionPendingCleanupPath),
        [int]$PollSeconds = 20
    )
    $entries = @(Read-AetherionPendingCleanup -Path $Path | Where-Object { $_.subscription -eq $SubscriptionId })
    $others = @(Read-AetherionPendingCleanup -Path $Path | Where-Object { $_.subscription -ne $SubscriptionId })
    if ($entries.Count -eq 0) { return [pscustomobject]@{ Completed = @(); Remaining = @() } }
    $deadline = (Get-Date).AddMinutes($WaitMinutes)
    $remaining = [Collections.Generic.List[object]]::new()
    $completed = [Collections.Generic.List[string]]::new()
    foreach ($entry in $entries) {
        while ($true) {
            $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $entry.group, '--subscription', $SubscriptionId) -Operation "Checking whether $($entry.group) is gone"
            if (-not $exists) { break }
            if ((Get-Date) -ge $deadline) { break }
            Start-Sleep -Seconds $PollSeconds
        }
        if ($exists) { $remaining.Add($entry); continue }
        if ($entry.group -eq $entry.mainGroup) {
            $deleted = Invoke-AetherionAzJson -Arguments @('apim', 'deletedservice', 'list', '--subscription', $SubscriptionId) -Operation 'Checking soft-deleted API Management services'
            foreach ($service in @(@($deleted) | Where-Object { $_.serviceId -and $_.serviceId -match "/resourceGroups/$([regex]::Escape($entry.mainGroup))/" -and (ConvertTo-AetherionRegionName $_.location) -eq $entry.region })) {
                Write-Host "Purging the soft-deleted API Management '$($service.name)' that the failed attempt reserved..." -ForegroundColor Cyan
                az apim deletedservice purge --service-name $service.name --location $service.location --subscription $SubscriptionId --only-show-errors | Out-Null
                Assert-AetherionCommand $LASTEXITCODE "Purging API Management $($service.name)"
            }
        }
        $completed.Add($entry.group)
        Write-AetherionProvisionLog 'relocation-cleaned' @{ group = $entry.group; region = $entry.region }
    }
    $left = @($others) + @($remaining)
    if ($left.Count -eq 0) { Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue }
    else { Set-Content -LiteralPath $Path -Value (ConvertTo-Json -InputObject @($left) -Depth 4) -Encoding utf8 }
    return [pscustomobject]@{ Completed = $completed.ToArray(); Remaining = $remaining.ToArray() }
}
