#Requires -Version 7.0

function Assert-AetherionCommand {
    param(
        [Parameter(Mandatory)][int]$ExitCode,
        [Parameter(Mandatory)][string]$Operation
    )
    if ($ExitCode -ne 0) { throw "$Operation failed (exit $ExitCode). See the command error above." }
}

function Invoke-AetherionAzJson {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$Operation
    )
    $json = az @Arguments --only-show-errors --output json
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation $Operation
    if ([string]::IsNullOrWhiteSpace(($json -join "`n"))) { throw "$Operation returned no JSON." }
    $value = ($json -join "`n") | ConvertFrom-Json -NoEnumerate
    if ($null -eq $value) { throw "$Operation returned JSON null rather than the required response." }
    return ,$value
}

# A fresh Azure CLI asks "The command requires the extension X. Do you want to install it now? (Y/n)" the first time a command
# needs one. Inside PowerShell that prompt is swallowed, so the run waits forever without any output, and by default the command
# is not repeated after the install. These settings apply to this process and its children only; the user's own Azure CLI
# configuration is not changed.
function Initialize-AetherionAzureCli {
    $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'yes_without_prompt'
    $env:AZURE_EXTENSION_RUN_AFTER_DYNAMIC_INSTALL = 'true'
}

# Installs, once and without a prompt, the Azure CLI extensions the validation commands rely on.
function Install-AetherionAzureExtensions {
    param([string[]]$Names = @('application-insights', 'log-analytics'))
    Initialize-AetherionAzureCli
    $list = Invoke-AetherionAzJson -Arguments @('extension', 'list') -Operation 'Reading installed Azure CLI extensions'
    $installed = @(foreach ($item in @($list)) { foreach ($extension in @($item)) { $extension.name } })
    foreach ($name in @($Names | Where-Object { $_ -notin $installed })) {
        Write-Host "Installing the Azure CLI extension '$name' (one time)..." -ForegroundColor Cyan
        az extension add --name $name --yes --only-show-errors | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Installing the Azure CLI extension '$name'"
    }
}

# Runs one az command with a time limit, so a call that never returns becomes a plain failure instead of a silent wait. The
# command's input is closed at once: any prompt it raises ends immediately instead of waiting for a keypress nobody can see.
function Invoke-AetherionAzBounded {
    param([Parameter(Mandatory)][string[]]$Arguments, [int]$TimeoutSeconds = 120)
    # Offline tests replace az with a function: run it inline.
    $azCommand = Get-Command az -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($azCommand.CommandType -ne 'Application') {
        $output = az @Arguments
        return [pscustomobject]@{ Exit = $LASTEXITCODE; Output = @($output); TimedOut = $false }
    }
    $info = [Diagnostics.ProcessStartInfo]::new($azCommand.Source)
    foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true; $info.RedirectStandardInput = $true
    $process = [Diagnostics.Process]::Start($info)
    $process.StandardInput.Close()
    $stdout = $process.StandardOutput.ReadToEndAsync(); $stderr = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        try { $process.Kill($true) } catch { Write-Verbose "The timed-out Azure CLI process could not be stopped: $($_.Exception.Message)" }
        return [pscustomobject]@{ Exit = 124; Output = @("The Azure CLI did not answer within $TimeoutSeconds seconds."); TimedOut = $true }
    }
    $process.WaitForExit()
    $lines = @($stdout.Result -split "`r?`n" | Where-Object { $_ -ne '' })
    return [pscustomobject]@{ Exit = $process.ExitCode; Output = $lines; TimedOut = $false }
}

function Read-AetherionState {
    param(
        [string]$Path = (Join-Path $PSScriptRoot '.env.aetherion.json'),
        [switch]$AllowMissing
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        if ($AllowMissing) { return $null }
        throw "State file not found at '$Path'. Provision or attach to your environment first."
    }
    $json = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
    try { $state = $json | ConvertFrom-Json }
    catch { throw "Cannot parse the state file at '$Path'. Restore valid state or attach again; no state was changed." }
    if ($state -isnot [pscustomobject]) { throw "The state file at '$Path' must contain a JSON object." }
    return $state
}

function Save-AetherionState {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [string]$Path = (Join-Path $PSScriptRoot '.env.aetherion.json')
    )
    $temporary = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, ($State | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $Path -Force -ErrorAction Stop
    }
    finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction Stop }
    }
}

function ConvertTo-AetherionSubscriptionId {
    param([Parameter(Mandatory)][string]$Value)
    $id = [guid]::Empty
    if (-not [guid]::TryParseExact($Value, 'D', [ref]$id) -or $id -eq [guid]::Empty) {
        throw "Invalid subscription ID '$Value'. Use the assigned subscription GUID."
    }
    return $id.ToString('D')
}

function Get-AetherionStateSubscriptionId {
    param([Parameter(Mandatory)][pscustomobject]$State)
    $explicit = if ($State.subscriptionId) { ConvertTo-AetherionSubscriptionId $State.subscriptionId } else { $null }
    $legacy = if ($State.logAnalyticsId -match '^/subscriptions/([^/]+)/') {
        ConvertTo-AetherionSubscriptionId $Matches[1]
    } else { $null }
    if ($explicit -and $legacy -and $explicit -ne $legacy) { throw 'State contains conflicting subscription IDs. Reattach to the correct environment.' }
    if ($explicit) { return $explicit }
    if ($legacy) { return $legacy }
    throw 'State has no subscription ID. Reattach to the correct environment; do not infer it from the current CLI account.'
}

function Assert-AetherionSubscription {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [string]$SubscriptionId
    )
    $expected = Get-AetherionStateSubscriptionId $State
    if (-not $SubscriptionId) {
        $account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading the selected subscription'
        $SubscriptionId = $account.id
    }
    if ($SubscriptionId -ne $expected) {
        throw "Wrong subscription selected. State belongs to '$expected'. Run az account set --subscription $expected, then retry."
    }
}

function Connect-AetherionCluster {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [switch]$RefreshCredentials
    )
    Assert-AetherionSubscription $State
    $subscription = Get-AetherionStateSubscriptionId $State
    if (-not $State.aksName -or -not $State.resourceGroup) { throw 'State has no AKS name or resource group.' }
    $path = Join-Path $PSScriptRoot ".kubeconfig.aetherion-$subscription.yaml"
    $context = "$($State.aksName)-$subscription"
    if ($RefreshCredentials -or -not (Test-Path -LiteralPath $path)) {
        az aks get-credentials --resource-group $State.resourceGroup --name $State.aksName `
            --subscription $subscription --file $path --context $context --overwrite-existing --only-show-errors | Out-Null
        Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Getting environment-specific AKS credentials'
    }
    $selected = kubectl --kubeconfig $path config current-context
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Checking the environment-specific Kubernetes context'
    if ($selected -ne $context) { throw "Kubeconfig '$path' does not select the expected environment context." }
    # The context name is the same for every environment in one subscription (cluster name + subscription), so a kubeconfig
    # left by an earlier environment, for example a failed attempt that was relocated, would silently point at the wrong
    # cluster. The cluster address is recorded when credentials are fetched; a different address means fetch them again.
    try {
        $server = "$(kubectl --kubeconfig $path config view --minify --output jsonpath='{.clusters[0].cluster.server}' 2>$null)".Trim()
        if ($server -and $State.kubeServer -and $State.kubeServer -ne $server -and -not $RefreshCredentials) {
            az aks get-credentials --resource-group $State.resourceGroup --name $State.aksName `
                --subscription $subscription --file $path --context $context --overwrite-existing --only-show-errors | Out-Null
            Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Refreshing AKS credentials that pointed at another cluster'
            $server = "$(kubectl --kubeconfig $path config view --minify --output jsonpath='{.clusters[0].cluster.server}' 2>$null)".Trim()
        }
        if ($server) { $State | Add-Member -NotePropertyName kubeServer -NotePropertyValue $server -Force }
    }
    catch { Write-Verbose "The cluster address could not be read: $($_.Exception.Message)" }
    $env:KUBECONFIG = $path
    $State | Add-Member -NotePropertyName kubeConfigPath -NotePropertyValue $path -Force
    $State | Add-Member -NotePropertyName kubeContext -NotePropertyValue $context -Force
    Save-AetherionState $State
}

function Get-ExpectedAetherionApplicationImage {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if (-not [string]::IsNullOrWhiteSpace($State.applicationImage)) { return $State.applicationImage }
    if (-not [string]::IsNullOrWhiteSpace($State.acrLoginServer)) {
        Write-Verbose 'Using the explicitly attached legacy ACR image reference.'
        return "$($State.acrLoginServer)/aetherion-airops:latest"
    }
    throw 'State has no expected application image. Re-provision from the approved release or reattach to a legacy environment.'
}

function Get-AetherionSupportingImage {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [Parameter(Mandatory)][ValidateSet('redisImage', 'databaseImage', 'loadGeneratorImage')][string]$Name
    )
    if ($State.$Name) { return $State.$Name }
    if ($State.imageSource -eq 'release') { throw "Release state has no '$Name'. Obtain the complete approved release; no mutable fallback is used." }
    $defaults = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'supporting-images.json') -Raw | ConvertFrom-Json
    return $defaults.$Name
}

function Test-AllAetherionServicesServing {
    param([AllowNull()][object]$Status)
    foreach ($name in 'flight-ops', 'crew-scheduling', 'booking', 'baggage', 'telemetry-ingest') {
        if (-not $Status.services.$name -or -not $Status.services.$name.ok) { return $false }
    }
    return $true
}

function Get-AetherionDnsLabel {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if ($State.dnsLabel) { $label = $State.dnsLabel }
    elseif ($State.gatewayFqdn) {
        $suffix = ".$($State.location).cloudapp.azure.com"
        if (-not $State.gatewayFqdn.EndsWith($suffix, [StringComparison]::OrdinalIgnoreCase)) { throw 'The saved HTTPS hostname is not an Azure DNS label in this region.' }
        $label = $State.gatewayFqdn.Substring(0, $State.gatewayFqdn.Length - $suffix.Length)
    }
    else {
        $subscription = Get-AetherionStateSubscriptionId $State
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$subscription/$($State.resourceGroup)"))).ToLowerInvariant()
        $label = "sreagentnano-$($hash.Substring(0, 12))"
    }
    if ($label -notmatch '^[a-z][a-z0-9-]{1,61}[a-z0-9]$') { throw 'The saved Azure DNS label is invalid. No certificate or DNS configuration was changed.' }
    return $label
}

function New-AetherionTemporaryPath {
    param(
        [ValidatePattern('^[a-zA-Z0-9-]+$')][string]$Prefix = 'aetherion',
        [ValidatePattern('^\.[a-zA-Z0-9]+$')][string]$Extension = '.json'
    )
    return Join-Path ([IO.Path]::GetTempPath()) "$Prefix-$([guid]::NewGuid().ToString('N'))$Extension"
}

function Get-AetherionSignedInObjectId {
    $token = Invoke-AetherionAzJson -Arguments @('account', 'get-access-token', '--resource', 'https://management.azure.com/') -Operation 'Reading the signed-in ARM identity'
    $parts = $token.accessToken.Split('.')
    if ($parts.Count -ne 3) { throw 'The ARM access token is not a JWT; cannot resolve the deployment identity.' }
    $payload = $parts[1].Replace('-', '+').Replace('_', '/')
    $payload = $payload.PadRight([int][math]::Ceiling($payload.Length / 4) * 4, '=')
    $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json
    $id = [guid]::Empty
    if (-not [guid]::TryParse($claims.oid, [ref]$id) -or $id -eq [guid]::Empty) { throw 'The ARM token has no object identity. Sign in again before provisioning.' }
    return $id.ToString('D')
}

function Get-AetherionAgentActionPrincipal {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [string]$AgentName = '',
        [switch]$IfPresent
    )
    $subscription = Get-AetherionStateSubscriptionId $State
    $agents = Invoke-AetherionAzJson -Arguments @('resource', 'list', '--resource-group', $State.resourceGroup,
        '--resource-type', 'Microsoft.App/agents', '--subscription', $subscription) -Operation 'Discovering the environment agent'
    if ($AgentName) { $agents = @($agents | Where-Object { $_.name -eq $AgentName }) }
    if (@($agents).Count -eq 0) {
        if ($IfPresent) { return $null }
        throw 'No matching SRE Agent exists in this resource group. Complete Challenge 1 first.'
    }
    if (@($agents).Count -ne 1) { throw 'More than one SRE Agent exists. Supply an explicit -AgentName.' }
    $agent = Invoke-AetherionAzJson -Arguments @('resource', 'show', '--ids', $agents[0].id,
        '--api-version', '2026-01-01', '--subscription', $subscription) -Operation 'Reading the agent action identity'
    $identityId = $agent.properties.actionConfiguration.identity
    if (-not $identityId -or -not $identityId.StartsWith("/subscriptions/$subscription/", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The agent has no action identity in the intended subscription. Finish agent setup before granting access.'
    }
    $identity = Invoke-AetherionAzJson -Arguments @('identity', 'show', '--ids', $identityId, '--subscription', $subscription) -Operation 'Reading the agent principal ID'
    if (-not $identity.principalId) { throw 'The agent identity returned no principal ID.' }
    return $identity.principalId
}

function Grant-AetherionAgentRole {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [Parameter(Mandatory)][string]$PrincipalId,
        [Parameter(Mandatory)][ValidateSet('Monitoring Contributor', 'API Management Service Contributor')][string]$Role
    )
    $subscription = Get-AetherionStateSubscriptionId $State
    $scope = "/subscriptions/$subscription"
    if ($Role -eq 'API Management Service Contributor') {
        if (-not $State.apimName) { throw 'State has no APIM name; no role was granted.' }
        $scope += "/resourceGroups/$($State.resourceGroup)/providers/Microsoft.ApiManagement/service/$($State.apimName)"
    }
    $assignments = Invoke-AetherionAzJson -Arguments @('role', 'assignment', 'list', '--assignee-object-id', $PrincipalId,
        '--scope', $scope, '--role', $Role, '--fill-principal-name', 'false', '--subscription', $subscription) -Operation "Checking the existing '$Role' role"
    if (@($assignments).Count -gt 0) { Write-Host "Already granted '$Role' on $scope." -ForegroundColor Gray; return }
    az role assignment create --assignee-object-id $PrincipalId --assignee-principal-type ServicePrincipal `
        --role $Role --scope $scope --subscription $subscription --only-show-errors --output none
    Assert-AetherionCommand $LASTEXITCODE "Granting '$Role' on the intended scope"
    Write-Host "Granted '$Role' on $scope. Allow a few minutes for propagation." -ForegroundColor Green
}

function Resolve-AetherionKubernetesVersion {
    param(
        [Parameter(Mandatory)][object]$Available,
        [string]$Requested = '1.35',
        [string]$CurrentVersion = ''
    )
    if ($Requested -and $Requested -notmatch '^\d+\.\d+(\.\d+)?$') { throw 'KubernetesVersion must be a minor or full patch version.' }
    $stable = @($Available.values | Where-Object { -not $_.isPreview })
    if (-not $stable) { throw 'Azure returned no stable AKS versions.' }
    $minor = if ($Requested) { ($Requested.Split('.')[0..1] -join '.') } else { '' }
    $line = if ($minor) { $stable | Where-Object { $_.version -eq $minor } | Select-Object -First 1 }
        else { $stable | Where-Object { $_.isDefault } | Select-Object -First 1 }
    if (-not $line -and -not $minor) { $line = $stable | Sort-Object { [version]$_.version } -Descending | Select-Object -First 1 }
    $patches = @($line.patchVersions.PSObject.Properties.Name | Sort-Object { [version]$_ } -Descending)
    $resolved = if ($Requested -match '^\d+\.\d+\.\d+$') {
        if ($Requested -in $patches) { $Requested }
    } elseif ($patches.Count -gt 0) { $patches[0] }
    if ($CurrentVersion -and $CurrentVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'The existing AKS version could not be read reliably; do not attempt a downgrade.' }
    if ($CurrentVersion -and (($resolved -and [version]$CurrentVersion -gt [version]$resolved) -or
        (-not $resolved -and $Requested -and [version]$CurrentVersion -ge [version]$Requested))) {
        return $CurrentVersion
    }
    if (-not $resolved) { throw "AKS version '$Requested' is not available as stable. Ask the facilitator for an approved supported version." }
    return $resolved
}

function Read-AetherionImageRelease {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Approved image release not found at '$Path'. Obtain the release file from your facilitator. Image publication is a separate step."
    }
    $release = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($release.schemaVersion -ne 1) { throw 'The image release must use schemaVersion 1.' }
    foreach ($name in 'applicationImage', 'redisImage', 'databaseImage', 'loadGeneratorImage') {
        $image = $release.$name
        if ($image -notmatch '^[a-zA-Z0-9][a-zA-Z0-9./:_-]*@sha256:[a-fA-F0-9]{64}$') {
            throw "Release field '$name' must be an immutable registry image reference ending in @sha256:<64 hex digits>."
        }
    }
    if ($release.PSObject.Properties['kubernetesVersion'] -and $release.kubernetesVersion -notmatch '^\d+\.\d+\.\d+$') {
        throw 'Release kubernetesVersion must be an exact event-approved patch, not a moving minor or latest.'
    }
    return $release
}

function Assert-AetherionPublicRelease {
    param([Parameter(Mandatory)][pscustomobject]$Release)
    $accept = 'application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
    foreach ($name in 'applicationImage', 'redisImage', 'databaseImage', 'loadGeneratorImage') {
        $image = $Release.$name
        if ($image -notmatch '^(?<host>ghcr\.io|docker\.io)/(?<repository>[^@]+)@(?<digest>sha256:[a-fA-F0-9]{64})$') {
            throw "Attendee image '$name' must use the approved public GHCR/Docker Hub path. Private-registry pull authorization is not silently assumed."
        }
        $hostName = $Matches.host
        $repository = $Matches.repository -replace ':[^/]+$', ''
        $digest = $Matches.digest
        $scope = [uri]::EscapeDataString("repository:${repository}:pull")
        $auth = if ($hostName -eq 'ghcr.io') { "https://ghcr.io/token?service=ghcr.io&scope=$scope" } else { "https://auth.docker.io/token?service=registry.docker.io&scope=$scope" }
        $registry = if ($hostName -eq 'docker.io') { 'registry-1.docker.io' } else { $hostName }
        try {
            $token = Invoke-RestMethod -Uri $auth -TimeoutSec 30
            if (-not $token.token) { throw 'The anonymous registry token response was empty.' }
            $response = Invoke-WebRequest -Method Head -Uri "https://$registry/v2/$repository/manifests/$digest" `
                -Headers @{ Authorization = "Bearer $($token.token)"; Accept = $accept } -TimeoutSec 30
            if (($response.Headers['Docker-Content-Digest'] -join '') -ne $digest) { throw 'The registry returned a different manifest digest.' }
        }
        catch { throw "Anonymous pull verification failed for '$image': $($_.Exception.Message). Ask the facilitator to verify publication, public package visibility and venue registry access before provisioning." }
        Write-Host "  [PASS] Anonymous immutable manifest access: $name" -ForegroundColor Green
    }
}

function Test-AetherionPermission {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Permissions,
        [Parameter(Mandatory)][string]$Action
    )
    foreach ($permission in $Permissions) {
        $allowed = @($permission.actions | Where-Object { $Action -like $_ }).Count -gt 0
        $excluded = @($permission.notActions | Where-Object { $Action -like $_ }).Count -gt 0
        if ($allowed -and -not $excluded) { return $true }
    }
    return $false
}

function Test-AetherionPgSku {
    param(
        [Parameter(Mandatory)][object]$Capabilities,
        [Parameter(Mandatory)][string]$SkuName,
        [Parameter(Mandatory)][string]$Tier
    )
    function Find-PgSku($Node, [string]$Edition) {
        if ($null -eq $Node) { return $false }
        if ($Node -is [array]) {
            foreach ($child in $Node) { if (Find-PgSku $child $Edition) { return $true } }
            return $false
        }
        if ($Node -isnot [pscustomobject]) { return $false }
        foreach ($field in 'tier', 'serverEdition', 'serverEditionName', 'name') {
            if ($Node.$field -in @('Burstable', 'GeneralPurpose', 'MemoryOptimized')) { $Edition = $Node.$field }
        }
        if ($Edition -eq $Tier -and ($Node.name -eq $SkuName -or $Node.skuName -eq $SkuName)) { return $true }
        foreach ($property in $Node.PSObject.Properties) {
            if (Find-PgSku $property.Value $Edition) { return $true }
        }
        return $false
    }
    return Find-PgSku $Capabilities ''
}
