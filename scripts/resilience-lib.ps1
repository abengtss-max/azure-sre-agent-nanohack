#Requires -Version 7.0
# Resilience helpers for provision-environment.ps1.
#
#   - one failure taxonomy, and what each kind of failure is allowed to trigger;
#   - Azure calls that retry connectivity, throttling and control-plane blips with bounded,
#     jittered backoff, and tell a polling failure apart from a failed deployment;
#   - provider registration that is started once, in parallel, and polled with one call;
#   - stage timings;
#   - test-only fault injection, which is off unless a deliberate acknowledgement is set.
# This is a new file on purpose: the shared MicroHack scripts only get small call-outs.
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

# --- Test-only fault injection ------------------------------------------------------------------
# AETHERION_FAULT_ACK must equal this exact phrase, otherwise every fault variable is ignored.
$script:AetherionFaultAck = 'rehearsal-only-never-for-attendees'
$script:AetherionFaultCounters = @{}
$script:AetherionFaultWarned = $false

function Test-AetherionFaultsEnabled {
    $anyRequested = -not [string]::IsNullOrWhiteSpace($env:AETHERION_FAULT) -or -not [string]::IsNullOrWhiteSpace($env:AETHERION_SIMULATE_UNAVAILABLE) -or
        -not [string]::IsNullOrWhiteSpace($env:AETHERION_FAULT_NETFLAG) -or -not [string]::IsNullOrWhiteSpace($env:AETHERION_BACKOFF_SCALE)
    if ($env:AETHERION_FAULT_ACK -ceq $script:AetherionFaultAck) {
        if (-not $script:AetherionFaultWarned -and $anyRequested) {
            $script:AetherionFaultWarned = $true
            Write-Warning 'REHEARSAL: failure injection is active. This is for testing only and must never be used by attendees.'
        }
        return $true
    }
    if ($anyRequested -and -not $script:AetherionFaultWarned) {
        $script:AetherionFaultWarned = $true
        Write-Warning 'A failure-injection variable is set but ignored: the rehearsal acknowledgement is missing. Normal behaviour is used.'
    }
    return $false
}

# AETHERION_FAULT="poll=network:3,start=throttle:1:2" means: at the poll point inject a network failure
# 3 times; at the start point inject throttling once, after letting 2 calls through.
function Get-AetherionInjectedFailure {
    param([Parameter(Mandatory)][string]$Point)
    if (-not (Test-AetherionFaultsEnabled) -or [string]::IsNullOrWhiteSpace($env:AETHERION_FAULT)) { return $null }
    foreach ($item in ($env:AETHERION_FAULT -split ',')) {
        if ($item.Trim() -notmatch '^(?<point>[a-z]+)=(?<kind>[a-z]+):(?<count>\d+)(?::(?<after>\d+))?$') { continue }
        if ($Matches.point -ne $Point) { continue }
        $key = $item.Trim()
        $seen = [int]$script:AetherionFaultCounters[$key]
        $script:AetherionFaultCounters[$key] = $seen + 1
        $after = if ($Matches.after) { [int]$Matches.after } else { 0 }
        if ($seen -lt $after -or $seen -ge ($after + [int]$Matches.count)) { continue }
        switch ($Matches.kind) {
            'network'   { return "HTTPSConnectionPool(host='management.azure.com', port=443): Max retries exceeded with url: /subscriptions (Caused by NewConnectionError('Failed to establish a new connection: [Errno 11001] getaddrinfo failed')) [injected]" }
            'throttle'  { return '(TooManyRequests) The request is being throttled as the limit has been reached for operation type. Code: TooManyRequests [injected]' }
            'transient' { return '(ServiceUnavailable) The service is temporarily unavailable. Code: ServiceUnavailable [injected]' }
            'policy'    { return '(RequestDisallowedByPolicy) Resource was disallowed by policy. Code: RequestDisallowedByPolicy [injected]' }
            'authz'     { return "(AuthorizationFailed) The client does not have authorization to perform action. Code: AuthorizationFailed [injected]" }
        }
    }
    return $null
}

# Rehearsal only: how long a connectivity outage is tolerated before watching stops (default 20 minutes).
function Get-AetherionOutageMinutes {
    param([double]$Default = 20)
    if ((Test-AetherionFaultsEnabled) -and $env:AETHERION_OUTAGE_MINUTES -match '^\d+(\.\d+)?$') { return [double]$env:AETHERION_OUTAGE_MINUTES }
    return $Default
}

# --- Failure taxonomy -----------------------------------------------------------------------------
# Kind -> what setup does. Only the two Capacity kinds can ever lead to relocation.
$script:AetherionRecovery = @{
    Policy               = 'Stop'
    Authorization        = 'Stop'
    ProviderRegistration = 'RegisterAndRetry'
    CapacityDefinitive   = 'Relocate'
    CapacityTransient    = 'RetrySameRegionThenRelocate'
    DeploymentConflict   = 'Reattach'
    Throttle             = 'BackoffAndRetry'
    Network              = 'RetryThenReattach'
    TransientControlPlane = 'RetrySameRegion'
    DnsTls               = 'Rerun'
    Other                = 'Rerun'
}

function Get-AetherionFailureKind {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $policy = 'RequestDisallowedByPolicy|PolicyViolation|RequestDisallowedByAzure|disallowed by policy'
    $provider = 'MissingSubscriptionRegistration|NoRegisteredProviderFound|SubscriptionNotRegistered|not registered to use namespace'
    $quota = 'InsufficientVCPUQuota|QuotaExceeded|SubscriptionIsOverQuotaForSku|InsufficientQuota|exceeding approved .{0,40}quota'
    $sku = 'SkuNotAvailable|SkuNotSupported|NotAvailableForSubscription|ServerSkuNotSupported|ProvisioningDisabled'
    $service = 'LocationNotAvailableForResourceType|LocationIsOfflineForProvisioning|RegionIsOffline|UnsupportedLocation|is not available in location|not available in this region|should be in: \[\]'
    $capacity = 'We do not have sufficient capacity'
    $transient = 'AllocationFailed|ZonalAllocationFailed|OverconstrainedAllocationRequest|OverconstrainedZonalAllocationRequest'
    $authz = 'AuthorizationFailed|LinkedAuthorizationFailed|AuthorizationPermissionMismatch|does not have authorization to perform|AADSTS\d+|az login|ExpiredAuthenticationToken|InvalidAuthenticationToken'
    $conflict = 'DeploymentActive|AnotherOperationInProgress|another operation is in progress|operation is not allowed because there.s an in progress'
    $throttle = 'TooManyRequests|Too Many Requests|throttl|RequestRateIsLarge|429 Client Error|status code.{0,10}429'
    $dnstls = 'x509:|certificate verify failed|CERTIFICATE_VERIFY_FAILED|certificate has expired|certificate signed by unknown|NXDOMAIN|acme: |ACME'
    $network = 'ConnectionError|Connection aborted|Connection reset|ConnectTimeout|ReadTimeout|timed out|Max retries exceeded|Failed to establish a new connection|getaddrinfo failed|Name or service not known|Temporary failure in name resolution|NameResolutionError|ProxyError|RemoteDisconnected|EOF occurred|SSLError|network is unreachable|No connection could be made|actively refused|forcibly closed|no such host|dial tcp|Unable to connect to the server|HttpClient\.Timeout|request was canceled|proxyconnect|cluster unreachable|connection refused|i/o timeout|TLS handshake timeout|context deadline exceeded|The operation was canceled|A task was canceled'
    $control = 'InternalServerError|ServiceUnavailable|GatewayTimeout|BadGateway|RetryableError|InternalOperationError|TemporarilyUnavailable|\b50[234]\b|try again later'

    # A policy error wins: moving region would not help. Then missing registration, then real capacity.
    $found = @(
        @{ Kind = 'Policy'; Pattern = $policy }
        @{ Kind = 'ProviderRegistration'; Pattern = $provider }
        @{ Kind = 'CapacityDefinitive'; Category = 'Quota'; Pattern = $quota }
        @{ Kind = 'CapacityDefinitive'; Category = 'SkuUnavailable'; Pattern = $sku }
        @{ Kind = 'CapacityDefinitive'; Category = 'ServiceUnavailable'; Pattern = $service }
        @{ Kind = 'CapacityDefinitive'; Category = 'Capacity'; Pattern = $capacity }
        @{ Kind = 'CapacityTransient'; Category = 'Capacity'; Pattern = $transient }
        @{ Kind = 'Authorization'; Pattern = $authz }
        @{ Kind = 'DeploymentConflict'; Pattern = $conflict }
        @{ Kind = 'Throttle'; Pattern = $throttle }
        @{ Kind = 'DnsTls'; Pattern = $dnstls }
        @{ Kind = 'Network'; Pattern = $network }
        @{ Kind = 'TransientControlPlane'; Pattern = $control }
    )
    # Evidence (Norway East, 1 Dec 2026): AKS reported AllocationFailed with "We do not have sufficient capacity for the
    # requested VM size in this region", and PostgreSQL ParameterOutOfRange "The value of the 'Version' should be in: []".
    # Both are definitive: waiting and retrying in the same region does not help, so they are checked before the
    # transient AllocationFailed pattern.
    foreach ($entry in $found) {
        if ($Text -match $entry.Pattern) {
            return [pscustomobject]@{ Kind = $entry.Kind; Category = $entry.Category; Code = $Matches[0]; Recovery = $script:AetherionRecovery[$entry.Kind] }
        }
    }
    return [pscustomobject]@{ Kind = 'Other'; Category = $null; Code = ''; Recovery = $script:AetherionRecovery['Other'] }
}

# What the attendee reads for each kind of failure. Capacity kinds are handled by the relocation flow.
function Get-AetherionFailureAdvice {
    param([Parameter(Mandatory)][string]$Kind, [string]$Code = '')
    switch ($Kind) {
        'Policy' { 'An Azure Policy on your subscription blocked this step (for example an allowed-locations rule). Moving to another region would not help, so setup did not move anything. Tell your facilitator which policy blocked it.' }
        'Authorization' { 'You do not have permission for this step, or your Azure sign-in expired. Run az login, check you have Owner (or Contributor plus User Access Administrator) on this subscription, then run the same command again.' }
        'ProviderRegistration' { 'An Azure service was not registered on your subscription yet. Setup registers the services it needs; run the same command again.' }
        'Network' { 'Setup lost contact with Azure. Nothing was deleted, and anything already running in Azure keeps running. Check your connection, then run the same command again: setup reconnects to what is running instead of starting a second copy.' }
        'Throttle' { 'Azure is slowing requests down because many are arriving at once. Wait a minute, then run the same command again.' }
        'TransientControlPlane' { 'Azure had a temporary problem. Run the same command again.' }
        'DeploymentConflict' { 'A deployment is still running from an earlier attempt. Run the same command again: setup waits for it instead of starting another.' }
        'DnsTls' { 'The web address or its HTTPS certificate was not ready yet. Run the same command again; it continues from where it stopped.' }
        default { 'Something unexpected failed. Run the same command again; it continues from where it stopped. If it fails twice, send your facilitator the file scripts/.provision-log.jsonl and the red text above.' }
    }
}

# Kept for callers and tests written before the wider taxonomy: Kind is Policy, Capacity* or Other.
function Get-AetherionDeploymentFailureKind {
    param([AllowEmptyString()][string]$Text)
    return Get-AetherionFailureKind $Text
}

# --- Calls with bounded backoff ------------------------------------------------------------------
function Get-AetherionBackoffSeconds {
    param([Parameter(Mandatory)][int]$Attempt, [string]$Kind = 'Network')
    $base = if ($Kind -eq 'Throttle') { 10 } else { 2 }
    $cap = if ($Kind -eq 'Throttle') { 120 } else { 30 }
    $seconds = [Math]::Min([double]$cap, [double]$base * [Math]::Pow(2, [Math]::Min($Attempt - 1, 10)))
    $seconds = $seconds * (0.5 + (Get-Random -Minimum 0.0 -Maximum 0.5))
    if ((Test-AetherionFaultsEnabled) -and $env:AETHERION_BACKOFF_SCALE -match '^\d+(\.\d+)?$') { $seconds = $seconds * [double]$env:AETHERION_BACKOFF_SCALE }
    return [Math]::Round($seconds, 2)
}

# Runs az and returns what happened instead of throwing. Connectivity, throttling and control-plane blips are
# retried with exponential backoff and jitter. Callers decide what a remaining failure means: a failed call is
# NOT evidence that a deployment failed. Pass -NoRetry for calls that create something.
function Invoke-AetherionAz {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [string]$FaultPoint = 'read',
        [int]$MaxAttempts = 5,
        [switch]$NoRetry
    )
    # az is a .cmd wrapper on Windows: an unquoted argument with ( ) & | ^ < > breaks it ("... was unexpected at this time").
    # A query without whitespace gets one harmless trailing space, which makes PowerShell quote it.
    $Arguments = @(for ($i = 0; $i -lt $Arguments.Count; $i++) {
        if ($i -gt 0 -and $Arguments[$i - 1] -eq '--query' -and $Arguments[$i] -match '[()&|^<>]' -and $Arguments[$i] -notmatch '\s') { $Arguments[$i] + ' ' } else { $Arguments[$i] }
    })
    $attempt = 0
    while ($true) {
        $attempt++
        $injected = Get-AetherionInjectedFailure -Point $FaultPoint
        $stdout = ''
        if ($injected) { $exit = 1; $errorText = $injected }
        else {
            $deadProxy = (Test-AetherionFaultsEnabled) -and $env:AETHERION_FAULT_NETFLAG -and (Test-Path -LiteralPath $env:AETHERION_FAULT_NETFLAG)
            $saved = @{ https = $env:HTTPS_PROXY; http = $env:HTTP_PROXY; all = $env:ALL_PROXY }
            if ($deadProxy) { $env:HTTPS_PROXY = 'http://127.0.0.1:9'; $env:HTTP_PROXY = 'http://127.0.0.1:9'; $env:ALL_PROXY = 'http://127.0.0.1:9' }
            try { $output = & az @Arguments 2>&1; $exit = $LASTEXITCODE }
            finally { if ($deadProxy) { $env:HTTPS_PROXY = $saved.https; $env:HTTP_PROXY = $saved.http; $env:ALL_PROXY = $saved.all } }
            $stdout = (@($output | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] }) | ForEach-Object { "$_" }) -join "`n"
            $errorText = (@($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] }) | ForEach-Object { "$_" }) -join "`n"
            if ($exit -ne 0 -and -not $errorText) { $errorText = $stdout }
        }
        $kind = if ($exit -eq 0) { $null } else { (Get-AetherionFailureKind "$errorText $stdout").Kind }
        $retryable = $kind -in 'Network', 'Throttle', 'TransientControlPlane'
        if ($exit -eq 0 -or $NoRetry -or -not $retryable -or $attempt -ge $MaxAttempts) {
            return [pscustomobject]@{ Exit = $exit; Output = $stdout; Error = $errorText; Kind = $kind; Attempts = $attempt }
        }
        $wait = Get-AetherionBackoffSeconds -Attempt $attempt -Kind $kind
        Write-Host "  Azure did not answer ($kind); trying again in $([int][Math]::Ceiling($wait)) s (attempt $($attempt + 1) of $MaxAttempts)." -ForegroundColor DarkYellow
        Start-Sleep -Seconds $wait
    }
}

# --- Stage timings ----------------------------------------------------------------------------------
# Global on purpose: the numbered scripts run in child scopes of one session and add to one shared table.
if (-not $global:AetherionTimings) { $global:AetherionTimings = [Collections.Generic.List[object]]::new() }
function Add-AetherionTiming {
    param([Parameter(Mandatory)][string]$Stage, [Parameter(Mandatory)][double]$Seconds, [string]$Detail = '', [string]$Group = '')
    if (-not $global:AetherionTimings) { $global:AetherionTimings = [Collections.Generic.List[object]]::new() }
    $global:AetherionTimings.Add([pscustomobject]@{ Stage = $Stage; Seconds = [int][Math]::Round($Seconds); Detail = $Detail; Group = $Group })
}
function Format-AetherionMinutes([int]$Seconds) { '{0}:{1:00}' -f [int][Math]::Floor($Seconds / 60), ($Seconds % 60) }
# Rows added with -Group are shown beneath the stage they belong to.
function Show-AetherionTimings {
    param([double]$TotalSeconds = 0)
    if (-not $global:AetherionTimings -or $global:AetherionTimings.Count -eq 0) { return }
    Write-Host ''
    Write-Host '  Where the time went (minutes:seconds)' -ForegroundColor Cyan
    $rows = @($global:AetherionTimings)
    # The per-resource detail is for facilitators and the log; attendees see the stages only.
    $showDetail = $env:AETHERION_TIMING_DETAIL -eq '1' -or $VerbosePreference -eq 'Continue'
    $parents = @($rows | Where-Object { -not $_.Group })
    $shown = [Collections.Generic.HashSet[object]]::new()
    foreach ($parent in $parents) {
        Write-Host ("    {0,-52} {1,6}  {2}" -f $parent.Stage, (Format-AetherionMinutes $parent.Seconds), $parent.Detail) -ForegroundColor Gray
        foreach ($child in @($rows | Where-Object { $_.Group -eq $parent.Stage })) {
            [void]$shown.Add($child)
            if ($showDetail) { Write-Host ("      {0,-50} {1,6}  {2}" -f $child.Stage, (Format-AetherionMinutes $child.Seconds), $child.Detail) -ForegroundColor DarkGray }
        }
    }
    if ($showDetail) {
        foreach ($orphan in @($rows | Where-Object { $_.Group -and -not $shown.Contains($_) })) {
            Write-Host ("      {0,-50} {1,6}  {2}" -f $orphan.Stage, (Format-AetherionMinutes $orphan.Seconds), $orphan.Detail) -ForegroundColor DarkGray
        }
    }
    if ($TotalSeconds -gt 0) { Write-Host ("    {0,-52} {1,6}" -f 'Total', (Format-AetherionMinutes ([int]$TotalSeconds))) -ForegroundColor White }
}

# --- Resource providers --------------------------------------------------------------------------------
$script:AetherionProviders = @(
    'Microsoft.ContainerService', 'Microsoft.App', 'Microsoft.ManagedIdentity', 'Microsoft.ContainerRegistry', 'Microsoft.DBforPostgreSQL',
    'Microsoft.ApiManagement', 'Microsoft.OperationalInsights', 'Microsoft.OperationsManagement', 'Microsoft.Insights', 'Microsoft.Monitor',
    'Microsoft.AlertsManagement', 'Microsoft.Dashboard', 'Microsoft.Authorization', 'Microsoft.Network', 'Microsoft.Compute',
    'Microsoft.ContainerInstance', 'Microsoft.Storage'
)
# Needed by later steps only (the SRE Agent is created by the attendee, the load generator comes with the app).
# Everything else the infrastructure template touches must be registered before it starts.
$script:AetherionProvidersNeededLater = @('Microsoft.App', 'Microsoft.ContainerInstance', 'Microsoft.OperationsManagement')
$script:AetherionRequiredFeatures = @(@{ Namespace = 'Microsoft.Network'; Name = 'AllowBringYourOwnPublicIpAddress' })

function Get-AetherionProviderStates {
    param([Parameter(Mandatory)][string]$SubscriptionId)
    $result = Invoke-AetherionAz -FaultPoint 'provider' -Arguments @('provider', 'list', '--subscription', $SubscriptionId,
        '--query', '[].{n:namespace,s:registrationState}', '--output', 'json', '--only-show-errors')
    if ($result.Exit -ne 0) { throw "AETHERION-PROVIDER[$($result.Kind)]: Reading the resource provider registrations failed. $($result.Error)" }
    $states = @{}
    foreach ($row in @(($result.Output | ConvertFrom-Json))) { $states[$row.n.ToLowerInvariant()] = $row.s }
    return $states
}

# Reads every state with ONE call and asks Azure to register what is missing, all at once. Returns at once;
# Wait-AetherionProviderRegistration does the waiting, so other work can run in between.
function Start-AetherionProviderRegistration {
    param([Parameter(Mandatory)][string]$SubscriptionId, [string[]]$Namespaces = $script:AetherionProviders)
    $started = Get-Date
    $states = Get-AetherionProviderStates -SubscriptionId $SubscriptionId
    $missing = @($Namespaces | Where-Object { $states[$_.ToLowerInvariant()] -notin 'Registered', 'Registering' })
    $isTestDouble = (Get-Command az -ErrorAction SilentlyContinue).CommandType -ne 'Application'
    $failures = [Collections.Generic.List[string]]::new()
    if ($missing.Count -gt 0) {
        Write-Host "Registering $($missing.Count) of $($Namespaces.Count) resource providers at once..." -ForegroundColor Cyan
        $register = {
            param($namespace, $subscription)
            for ($try = 1; $try -le 3; $try++) {
                $out = & az provider register --namespace $namespace --subscription $subscription --only-show-errors 2>&1
                if ($LASTEXITCODE -eq 0) { return [pscustomobject]@{ Namespace = $namespace; Exit = 0; Text = '' } }
                Start-Sleep -Seconds (2 * $try)
            }
            [pscustomobject]@{ Namespace = $namespace; Exit = 1; Text = (($out | ForEach-Object { "$_" }) -join ' ') }
        }
        $results = if ($isTestDouble -or $missing.Count -le 1) { @($missing | ForEach-Object { & $register $_ $SubscriptionId }) }
        else {
            $text = $register.ToString()
            @($missing | ForEach-Object -ThrottleLimit 8 -Parallel { & ([scriptblock]::Create($using:text)) $_ $using:SubscriptionId })
        }
        foreach ($r in $results) { if ($r.Exit -ne 0) { $failures.Add("$($r.Namespace): $($r.Text)") } }
    }
    if ($failures.Count -gt 0) {
        $kind = (Get-AetherionFailureKind ($failures -join ' ')).Kind
        throw "AETHERION-PROVIDER[$kind]: Azure refused to register: $($failures -join '; ')"
    }
    # Features that must be on before the cluster can get its public address (checked in parallel with the providers).
    $featureStates = foreach ($feature in $script:AetherionRequiredFeatures) {
        $f = Invoke-AetherionAz -Arguments @('feature', 'show', '--namespace', $feature.Namespace, '--name', $feature.Name, '--subscription', $SubscriptionId, '--query', 'properties.state', '--output', 'tsv', '--only-show-errors')
        $state = "$($f.Output)".Trim()
        if ($f.Exit -eq 0 -and $state -ne 'Registered') {
            Write-Host "  [$($feature.Namespace)/$($feature.Name)] = $state -> registering" -ForegroundColor Yellow
            $null = Invoke-AetherionAz -Arguments @('feature', 'register', '--namespace', $feature.Namespace, '--name', $feature.Name, '--subscription', $SubscriptionId, '--only-show-errors')
        }
        [pscustomobject]@{ Namespace = $feature.Namespace; Name = $feature.Name; WasRegistered = ($f.Exit -eq 0 -and $state -eq 'Registered') }
    }
    return [pscustomobject]@{
        SubscriptionId = $SubscriptionId; Namespaces = @($Namespaces); Requested = $missing; AlreadyRegistered = @($Namespaces).Count - $missing.Count
        Features = @($featureStates); StartedAt = $started; IssuedSeconds = [int]((Get-Date) - $started).TotalSeconds
    }
}

# One state call per poll, whatever the number of providers. -Only waits for a subset (what the next step needs).
function Wait-AetherionProviderRegistration {
    param(
        [Parameter(Mandatory)]$Plan,
        [string[]]$Only = @(),
        [int]$TimeoutMinutes = 20,
        [int]$PollSeconds = 5
    )
    $wanted = if ($Only.Count -gt 0) { $Only } else { @($Plan.Namespaces) }
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $reissued = @{}
    $started = Get-Date
    while ($true) {
        $states = Get-AetherionProviderStates -SubscriptionId $Plan.SubscriptionId
        $pending = @($wanted | Where-Object { $states[$_.ToLowerInvariant()] -ne 'Registered' })
        if ($pending.Count -eq 0) { break }
        if ((Get-Date) -gt $deadline) { throw "AETHERION-PROVIDER[Timeout]: Timed out after $TimeoutMinutes minutes waiting for: $($pending -join ', '). Tell your facilitator." }
        # A registration that fell back to NotRegistered is asked once more.
        foreach ($namespace in @($pending | Where-Object { $states[$_.ToLowerInvariant()] -in 'NotRegistered', 'Unregistered' -and -not $reissued[$_] })) {
            $reissued[$namespace] = $true
            $null = Invoke-AetherionAz -Arguments @('provider', 'register', '--namespace', $namespace, '--subscription', $Plan.SubscriptionId, '--only-show-errors')
        }
        Start-Sleep -Seconds $PollSeconds
    }
    # A feature that was just switched on only takes effect once its provider is registered again.
    foreach ($feature in @($Plan.Features | Where-Object { -not $_.WasRegistered })) {
        $tries = 0
        do {
            $f = Invoke-AetherionAz -Arguments @('feature', 'show', '--namespace', $feature.Namespace, '--name', $feature.Name, '--subscription', $Plan.SubscriptionId, '--query', 'properties.state', '--output', 'tsv', '--only-show-errors')
            $state = "$($f.Output)".Trim()
            if ($state -eq 'Registered') { break }
            $tries++; Start-Sleep -Seconds 10
        } while ($tries -lt 30)
        if ($state -ne 'Registered') { throw "AETHERION-PROVIDER[Feature]: Feature $($feature.Namespace)/$($feature.Name) did not register within five minutes. Ask the facilitator before continuing." }
        $null = Invoke-AetherionAz -Arguments @('provider', 'register', '--namespace', $feature.Namespace, '--subscription', $Plan.SubscriptionId, '--only-show-errors')
        $feature.WasRegistered = $true
    }
    return [int]((Get-Date) - $started).TotalSeconds
}

# Background work started by the numbered scripts (thread jobs). Global on purpose, like the timing table: the scripts run in
# child scopes of one session. provision-environment.ps1 joins them just before validation, the first step that needs them.
if (-not $global:AetherionBackgroundJobs) { $global:AetherionBackgroundJobs = [Collections.Generic.List[object]]::new() }
function Register-AetherionBackgroundJob {
    # -Retry runs the same work again in this session if the background copy failed (for example during a short outage).
    param([Parameter(Mandatory)]$Job, [Parameter(Mandatory)][string]$Name, [string]$Group = '', [scriptblock]$Retry)
    if (-not $global:AetherionBackgroundJobs) { $global:AetherionBackgroundJobs = [Collections.Generic.List[object]]::new() }
    $global:AetherionBackgroundJobs.Add([pscustomobject]@{ Job = $Job; Name = $Name; Group = $Group; Retry = $Retry })
}
# Waits for every registered job, shows what it printed, records how long it ran and how long the wait was, and fails
# (after all have finished) if any failed.
function Complete-AetherionBackgroundJobs {
    $registered = @($global:AetherionBackgroundJobs)
    $global:AetherionBackgroundJobs = [Collections.Generic.List[object]]::new()
    $failed = [Collections.Generic.List[string]]::new()
    foreach ($entry in $registered) {
        $waitStarted = Get-Date
        $null = Wait-Job $entry.Job
        $failure = $entry.Job.State -ne 'Completed'
        $seconds = if ($entry.Job.PSEndTime) { ($entry.Job.PSEndTime - $entry.Job.PSBeginTime).TotalSeconds } else { 0 }
        try { Receive-Job $entry.Job -ErrorAction Stop | Out-Host } catch { $failure = $true; Write-Host $_.Exception.Message -ForegroundColor Red }
        Remove-Job $entry.Job -Force -ErrorAction SilentlyContinue
        if ($failure -and $entry.Retry) {
            Write-Host "$($entry.Name) did not finish in the background (a short outage?). Running it again now..." -ForegroundColor Yellow
            Write-AetherionProvisionLog 'background-retry' @{ name = $entry.Name }
            try { $global:LASTEXITCODE = 0; & $entry.Retry; $failure = ($LASTEXITCODE -ne 0) -or (-not $?) } catch { $failure = $true; Write-Host $_.Exception.Message -ForegroundColor Red }
        }
        Add-AetherionTiming $entry.Name $seconds ("waited $([int]((Get-Date) - $waitStarted).TotalSeconds) s at the end") -Group $entry.Group
        if ($failure) { $failed.Add($entry.Name) }
    }
    if ($failed.Count -gt 0) { throw "These background steps failed: $($failed -join '; '). Run the same provisioning command again; it continues from where it stopped." }
    if ($registered.Count -gt 0) { Write-Host 'The monitoring and database settings are in place.' -ForegroundColor Green }
}

# --- Steps that survive a connectivity blip ----------------------------------------------------------------------
# Waits until Azure answers again (a cheap read), with bounded backoff. Throws a connectivity error after MaxMinutes.
function Test-AetherionAzureReachable {
    $probe = Invoke-AetherionAz -MaxAttempts 1 -FaultPoint 'probe' -Arguments @('account', 'get-access-token', '--query', 'expiresOn', '--output', 'tsv', '--only-show-errors')
    $arm = if ($probe.Exit -eq 0) { Invoke-AetherionAz -MaxAttempts 1 -FaultPoint 'probe' -Arguments @('rest', '--method', 'get', '--url', 'https://management.azure.com/tenants?api-version=2022-12-01', '--query', 'length(value)', '--output', 'tsv', '--only-show-errors') } else { $probe }
    return ($arm.Exit -eq 0)
}

function Wait-AetherionConnectivity {
    param([double]$MaxMinutes = 10)
    $deadline = (Get-Date).AddMinutes($MaxMinutes)
    for ($attempt = 1; $true; $attempt++) {
        if (Test-AetherionAzureReachable) { return }
        if ((Get-Date) -gt $deadline) { throw "AETHERION-NETWORK: Azure did not answer for $MaxMinutes minutes. Check your connection, then run the same command again." }
        Start-Sleep -Seconds (Get-AetherionBackoffSeconds -Attempt $attempt -Kind 'Network')
    }
}

# Runs one numbered script. A failure that is only a lost connection, throttling or a control-plane blip waits for Azure
# to answer and runs the same step again (every step is safe to repeat). Anything else stops at once.
function Invoke-AetherionStep {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Script,
        [hashtable]$Arguments = @{},
        [Parameter(Mandatory)][string]$FailureText,
        [int]$MaxAttempts = 3,
        [double]$ConnectivityMinutes = 10
    )
    for ($attempt = 1; $true; $attempt++) {
        try {
            $global:LASTEXITCODE = 0
            & $Script @Arguments
            if ($LASTEXITCODE -ne 0) { throw $FailureText }
            return
        }
        catch {
            $kind = (Get-AetherionFailureKind $_.Exception.Message).Kind
            # A command such as kubectl can fail with a bare exit code and no network wording in the message. When the cause
            # is unknown, ask Azure directly: if it does not answer, the cause is the connection.
            if ($kind -eq 'Other' -and $attempt -lt $MaxAttempts -and -not (Test-AetherionAzureReachable)) { $kind = 'Network' }
            if ($kind -notin 'Network', 'Throttle', 'TransientControlPlane' -or $attempt -ge $MaxAttempts) { throw }
            Write-Host "$Name stopped because Azure or the network did not answer ($kind). Waiting for the connection, then continuing from where it stopped (attempt $($attempt + 1) of $MaxAttempts)." -ForegroundColor Yellow
            Write-AetherionProvisionLog 'step-retry' @{ step = $Name; kind = $kind; attempt = $attempt + 1 }
            Wait-AetherionConnectivity -MaxMinutes $ConnectivityMinutes
        }
    }
}

# --- Milestones: when could the attendee do what ------------------------------------------------------------------
# InfrastructureReady: Azure finished the deployment. ApplicationReady: the application runs and is reachable.
# FunctionalReady: every check the MicroHack needs to START has passed (the attendee can begin).
# TelemetryLogsReady: the request logs behind the Grafana report and the Application Insights blades are queryable.
# ValidationComplete: functional and telemetry both confirmed.
if (-not $global:AetherionMilestones) { $global:AetherionMilestones = [Collections.Generic.List[object]]::new() }
function Set-AetherionMilestone {
    param([Parameter(Mandatory)][string]$Name, [datetime]$RunStart = $global:AetherionRunStart)
    if (-not $RunStart) { return }
    $existing = @($global:AetherionMilestones | Where-Object { $_.Name -eq $Name })
    if ($existing.Count -gt 0) { return }
    $seconds = [int]((Get-Date) - $RunStart).TotalSeconds
    $global:AetherionMilestones.Add([pscustomobject]@{ Name = $Name; Seconds = $seconds; Utc = [DateTime]::UtcNow.ToString('o') })
    Write-AetherionProvisionLog 'milestone' @{ name = $Name; seconds = $seconds }
}
function Show-AetherionMilestones {
    if (-not $global:AetherionMilestones -or $global:AetherionMilestones.Count -eq 0) { return }
    Write-Host ''
    Write-Host '  When things were ready (minutes:seconds from the start)' -ForegroundColor Cyan
    $labels = @{ InfrastructureReady = 'Infrastructure ready'; ApplicationReady = 'Application ready'; FunctionalReady = 'Ready for you to start the MicroHack'; TelemetryLogsReady = 'Telemetry logs ready'; ValidationComplete = 'Everything confirmed' }
    foreach ($m in $global:AetherionMilestones) { Write-Host ("    {0,-46} {1,6}" -f $(if ($labels[$m.Name]) { $labels[$m.Name] } else { $m.Name }), (Format-AetherionMinutes $m.Seconds)) -ForegroundColor Gray }
}
