#Requires -Version 7.0
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

function Invoke-AetherionPreflight {
    param(
        [string]$SubscriptionId,
        [string]$ResourceGroup = 'rg-aetherion',
        [string]$Location = 'swedencentral',
        [int]$AksNodeCount = 2,
        [string]$AksNodeVmSize = 'Standard_D4s_v5',
        [string]$PgSkuName = 'Standard_D2ds_v5',
        [string]$PgSkuTier = 'GeneralPurpose',
        [switch]$PrerequisitesOnly
    )
    $checks = [Collections.Generic.List[object]]::new()
    function Add-PreflightCheck([string]$Name, [scriptblock]$Probe) {
        try { $result = & $Probe }
        catch { $result = [pscustomobject]@{ Pass = $false; Detail = $_.Exception.Message } }
        $checks.Add([pscustomobject]@{ Name = $Name; Pass = [bool]$result.Pass; Detail = $result.Detail })
        $mark = if ($result.Pass) { 'PASS' } else { 'FAIL' }
        $color = if ($result.Pass) { 'Green' } else { 'Red' }
        Write-Host "  [$mark] $Name - $($result.Detail)" -ForegroundColor $color
    }

    Write-Host 'Read-only preflight: no resources or role assignments are created.' -ForegroundColor Cyan
    $missing = @('az', 'kubectl', 'helm' | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) })
    Add-PreflightCheck 'Tools' { [pscustomobject]@{ Pass = $missing.Count -eq 0; Detail = $(if ($missing) { "Install: $($missing -join ', ')." } else { 'PowerShell 7, Azure CLI, kubectl and Helm are available.' }) } }
    if ($missing) { return [pscustomobject]@{ Pass = $false; Checks = $checks.ToArray(); SubscriptionId = $null } }

    $account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading the signed-in account; run az login if needed'
    if ($SubscriptionId -and $account.id -ne $SubscriptionId) {
        throw "Select the assigned subscription first: az account set --subscription $SubscriptionId"
    }
    $SubscriptionId = $account.id
    $SubscriptionId = ConvertTo-AetherionSubscriptionId $SubscriptionId
    Add-PreflightCheck 'Subscription' { [pscustomobject]@{ Pass = $account.state -eq 'Enabled'; Detail = "$($account.name) ($SubscriptionId)" } }

    Add-PreflightCheck 'Provisioning and role-assignment permissions' {
        $permissions = Invoke-AetherionAzJson -Arguments @('rest', '--method', 'get', '--uri',
            "https://management.azure.com/subscriptions/$SubscriptionId/providers/Microsoft.Authorization/permissions?api-version=2022-04-01") `
            -Operation 'Checking effective subscription permissions'
        $pass = (Test-AetherionPermission @($permissions.value) 'Microsoft.Resources/subscriptions/resourceGroups/write') -and
            (Test-AetherionPermission @($permissions.value) 'Microsoft.Authorization/roleAssignments/write')
        [pscustomobject]@{ Pass = $pass; Detail = $(if ($pass) { 'Can create resource groups and assign the required roles.' } else { 'Activate Owner, or Contributor plus User Access Administrator, on your assigned subscription.' }) }
    }
    if ($PrerequisitesOnly) {
        return [pscustomobject]@{ Pass = @($checks | Where-Object { -not $_.Pass }).Count -eq 0; Checks = $checks.ToArray(); SubscriptionId = $SubscriptionId }
    }

    Add-PreflightCheck 'AKS quota including autoscale headroom' {
        if ($AksNodeVmSize -notmatch '^Standard_D(\d+)(a?)s_v5$') { throw 'Preflight supports Dsv5 and Dasv5 nodes; use a supported event VM size.' }
        $coresPerNode = [int]$Matches[1]
        $familyName = if ($Matches[2]) { 'standardDASv5Family' } else { 'standardDSv5Family' }
        $usage = Invoke-AetherionAzJson -Arguments @('vm', 'list-usage', '--location', $Location, '--subscription', $SubscriptionId) -Operation 'Reading VM quota'
        $total = $usage | Where-Object { $_.name.value -eq 'cores' } | Select-Object -First 1
        $family = $usage | Where-Object { $_.name.value -eq $familyName } | Select-Object -First 1
        if (-not $total -or -not $family) { throw "Quota metadata for '$familyName' was not returned." }
        $ownedCores = 0
        $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $ResourceGroup, '--subscription', $SubscriptionId) -Operation 'Checking the existing environment'
        if ($exists) {
            $clusters = Invoke-AetherionAzJson -Arguments @('aks', 'list', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId) -Operation 'Reading existing environment node pools'
            foreach ($pool in $clusters.agentPoolProfiles) {
                if ($pool.vmSize -eq $AksNodeVmSize) { $ownedCores += [int]$pool.count * $coresPerNode }
            }
        }
        $available = [math]::Min([int]$total.limit - [int]$total.currentValue, [int]$family.limit - [int]$family.currentValue) + $ownedCores
        $required = ($AksNodeCount + 2) * $coresPerNode
        [pscustomobject]@{ Pass = $available -ge $required; Detail = "$available vCPU available including this environment; $required needed at the autoscale ceiling. Request quota or choose another assigned subscription if insufficient." }
    }

    Add-PreflightCheck 'PostgreSQL regional SKU' {
        $skus = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'list-skus', '--location', $Location, '--subscription', $SubscriptionId) -Operation 'Reading PostgreSQL regional capabilities'
        $pass = Test-AetherionPgSku -Capabilities $skus -SkuName $PgSkuName -Tier $PgSkuTier
        [pscustomobject]@{ Pass = $pass; Detail = "$PgSkuTier / $PgSkuName in $Location. If unavailable, use the facilitator-approved alternate region or SKU." }
    }

    Add-PreflightCheck 'Container Instances group quota' {
        $usage = Invoke-AetherionAzJson -Arguments @('rest', '--method', 'get', '--uri',
            "https://management.azure.com/subscriptions/$SubscriptionId/providers/Microsoft.ContainerInstance/locations/$Location/usages?api-version=2023-05-01") `
            -Operation 'Reading Container Instances quota'
        $groups = $usage.value | Where-Object { $_.name.value -eq 'ContainerGroups' } | Select-Object -First 1
        if (-not $groups) { throw 'ContainerGroups quota was not returned; ask the facilitator to verify ACI quota.' }
        $owned = 0
        $loadGroup = "$ResourceGroup-loadgen"
        $exists = Invoke-AetherionAzJson -Arguments @('group', 'exists', '--name', $loadGroup, '--subscription', $SubscriptionId) -Operation 'Checking the load-generator group'
        if ($exists) {
            $containers = Invoke-AetherionAzJson -Arguments @('container', 'list', '--resource-group', $loadGroup, '--subscription', $SubscriptionId) -Operation 'Reading the existing load generator'
            $owned = @($containers | Where-Object { $_.name -eq 'aetherion-k6' }).Count
        }
        $available = [int]$groups.limit - [int]$groups.currentValue + $owned
        [pscustomobject]@{ Pass = $available -ge 1; Detail = "$available container group slot(s) available including this environment. Regional CPU/capacity still requires pilot verification." }
    }

    Add-PreflightCheck 'SRE Agent resource provider' {
        $provider = Invoke-AetherionAzJson -Arguments @('provider', 'show', '--namespace', 'Microsoft.App', '--subscription', $SubscriptionId) -Operation 'Reading SRE Agent provider metadata'
        $agents = $provider.resourceTypes | Where-Object { $_.resourceType -eq 'agents' } | Select-Object -First 1
        $locations = @($agents.locations | ForEach-Object { ($_ -replace '[^a-zA-Z0-9]', '').ToLowerInvariant() })
        $available = $null -ne $agents -and $Location.ToLowerInvariant() -in $locations
        [pscustomobject]@{ Pass = $available; Detail = $(if ($available) { "Microsoft.App/agents advertises $Location. Registration is handled during provisioning; model/portal eligibility still needs pilot verification." } else { "Microsoft.App/agents is not advertised for $Location in this subscription. Contact the facilitator before building." }) }
    }
    Write-Host '  NOTE: Verify agent-region eligibility and venue access to *.azuresre.ai in the pilot. Quota/SKU listings do not guarantee regional allocation.' -ForegroundColor Yellow
    return [pscustomobject]@{ Pass = @($checks | Where-Object { -not $_.Pass }).Count -eq 0; Checks = $checks.ToArray(); SubscriptionId = $SubscriptionId }
}
