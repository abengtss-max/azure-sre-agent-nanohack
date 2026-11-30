# =============================================================================
# Aetherion AirOps - Challenge orchestration library (shared)
# -----------------------------------------------------------------------------
# Dot-sourced by start-challenge.ps1 and check-challenge.ps1.
#
# Responsibilities:
#   * Load environment state (scripts/.env.aetherion.json)
#   * Inject the fault(s) for a challenge WITHOUT revealing the root cause
#   * Grade the REAL remediation against live cluster / APIM state
#   * Track progress and evidence in a Kubernetes ConfigMap
#
# Design principles:
#   * The SRE Agent is never faked. We only inject faults and grade fixes.
#   * Fault injection lives here / in inject-failure.ps1 - never on the
#     customer-facing Ops Center dashboard.
#   * A challenge passes only when the injected fault is genuinely cleared
#     AND the affected service is healthy again (waiting it out never works,
#     because these faults persist until the env var / policy is reverted).
# =============================================================================

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

$script:NS       = 'aetherion'
$script:VerificationEvidence = [Collections.Generic.List[object]]::new()
$script:LastProbeError = ''
$script:EnvFile  = Join-Path $PSScriptRoot '.env.aetherion.json'
$script:InjectPs = Join-Path $PSScriptRoot 'inject-failure.ps1'

# ---------------------------------------------------------------------------
# State + infrastructure helpers
# ---------------------------------------------------------------------------
function Get-AetherionState {
    return Read-AetherionState -Path $script:EnvFile
}

function Get-AetherionGatewayIp {
    $st = Get-AetherionState
    if (-not [string]::IsNullOrWhiteSpace($st.gatewayIp)) { return $st.gatewayIp }
    Connect-AetherionCluster $st
    $gatewayIp = kubectl get service gateway -n $script:NS -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading this environment gateway IP'
    if (-not $gatewayIp) { throw 'The saved environment has no gateway IP. Complete provisioning or explicitly attach again.' }
    return $gatewayIp.Trim()
}

function Get-AetherionStatus {
    # Aggregated per-service health from the gateway (internal HTTP, no cert needed).
    $gatewayIp = Get-AetherionGatewayIp
    return Invoke-RestMethod -Uri "http://$gatewayIp/api/status" -TimeoutSec 15
}

function Test-ServiceHealthy([string]$Service, [int]$MaxLatencyMs = 0) {
    # The gateway reports a rolling window, so a service that has just recovered
    # still carries its bad samples for about a minute. Wait that out - but
    # require two consecutive good reads, so a single lucky window can't pass a
    # service that is still degraded.
    $deadline = (Get-Date).AddSeconds(120)
    $streak = 0
    while ($true) {
        $node = (Get-AetherionStatus).services.$Service
        $good = [bool]($node -and $node.ok -and ($MaxLatencyMs -le 0 -or [int]$node.latencyMs -le $MaxLatencyMs))
        if ($good) {
            $streak++
            if ($streak -ge 2) { return $true }
        }
        else { $streak = 0 }
        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Seconds 10
    }
}

function Get-ServiceLatencyMs([string]$Service) {
    $node = (Get-AetherionStatus).services.$Service
    if (-not $node) { return -1 }
    return [int]$node.p95Ms
}

function Get-ServiceErrorRate([string]$Service) {
    $node = (Get-AetherionStatus).services.$Service
    if (-not $node) { return -1 }
    return [double]$node.errorRatePct
}

function Get-PoolMax([string]$Service) {
    $v = kubectl get deploy $Service -n $script:NS `
        -o jsonpath="{.spec.template.spec.containers[0].env[?(@.name=='PG_POOL_MAX')].value}" 2>$null
    if ([string]::IsNullOrWhiteSpace($v)) { return 5 }
    return [int]$v
}

function Get-ReadyReplicas([string]$Service) {
    $v = kubectl get deploy $Service -n $script:NS -o jsonpath='{.status.readyReplicas}' 2>$null
    if ([string]::IsNullOrWhiteSpace($v)) { return 0 }
    return [int]$v
}

function Get-DesiredReplicas([string]$Service) {
    $v = kubectl get deploy $Service -n $script:NS -o jsonpath='{.spec.replicas}' 2>$null
    if ([string]::IsNullOrWhiteSpace($v)) { return 0 }
    return [int]$v
}

function Get-ApplicationImage([string]$Service) {
    $v = kubectl get deploy $Service -n $script:NS -o jsonpath='{.spec.template.spec.containers[0].image}'
    Assert-AetherionCommand $LASTEXITCODE "Reading the '$Service' application image"
    if ([string]::IsNullOrWhiteSpace($v)) { return '' }
    return $v.Trim()
}

function Get-CpuLimitMilli([string]$Service) {    $v = kubectl get deploy $Service -n $script:NS -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>$null
    if ([string]::IsNullOrWhiteSpace($v)) { return 0 }
    $v = $v.Trim()
    if ($v.EndsWith('m')) { return [int]($v.TrimEnd('m')) }
    return [int]([double]$v * 1000)
}

function Get-EnvOverride([string]$Service, [string]$Name) {
    # Only literal env entries on the deployment - the ConfigMap value is the baseline.
    $v = kubectl get deploy $Service -n $script:NS `
        -o jsonpath="{.spec.template.spec.containers[0].env[?(@.name=='$Name')].value}" 2>$null
    if ([string]::IsNullOrWhiteSpace($v)) { return '' }
    return $v.Trim()
}

function Get-HpaMax([string]$Service) {    $v = kubectl get hpa $Service -n $script:NS -o jsonpath='{.spec.maxReplicas}'
    Assert-AetherionCommand $LASTEXITCODE "Reading the '$Service' autoscaler maximum"
    if ([string]::IsNullOrWhiteSpace($v)) { return 0 }
    return [int]$v
}

# A second revision rolled out behind the same Service (challenge 4).
function Test-CanaryPresent([string]$Service) {
    $v = kubectl get deploy "$Service-v2" -n $script:NS --ignore-not-found -o jsonpath='{.spec.replicas}' 2>$null
    Assert-AetherionCommand $LASTEXITCODE "Checking $Service canary replicas"
    if ([string]::IsNullOrWhiteSpace($v)) { return $false }
    return ([int]$v -gt 0)
}

function Test-ApimHealthy {
    # 200 = the gateway is routing to the real backend again.
    $st = Get-AetherionState
    try {
        $r = Invoke-WebRequest -Uri "$($st.apimGatewayUrl)/aetherion/api/status" `
            -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
            -UseBasicParsing -TimeoutSec 20
        return ($r.StatusCode -eq 200)
    } catch {
        return $false
    }
}

function Invoke-Fault([string]$Service, [string]$Fault) {
    & $script:InjectPs -Service $Service -Fault $Fault | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Applying the challenge incident'
}

function Set-Load([string]$Mode) {
    & (Join-Path $PSScriptRoot "deploy-loadgen.ps1") -Mode $Mode | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Applying the challenge load profile'
}

# ---------------------------------------------------------------------------
# Progress / unlock state (Kubernetes ConfigMap: aetherion-progress)
# ---------------------------------------------------------------------------
function Set-ProgressValue([string]$Key, [string]$Value) {
    $existing = kubectl get configmap aetherion-progress -n $script:NS --ignore-not-found -o name
    Assert-AetherionCommand $LASTEXITCODE 'Reading the challenge progress record'
    $patch = @{ data = @{ $Key = $Value } } | ConvertTo-Json -Compress
    if ($existing) {
        kubectl patch configmap aetherion-progress -n $script:NS --type merge -p $patch | Out-Null
    } else {
        kubectl create configmap aetherion-progress -n $script:NS --from-literal="$Key=$Value" | Out-Null
    }
    Assert-AetherionCommand $LASTEXITCODE 'Saving challenge progress and evidence'
}

function Get-ProgressValue([string]$Key) {
    $v = kubectl get configmap aetherion-progress -n $script:NS --ignore-not-found -o jsonpath="{.data['$Key']}"
    Assert-AetherionCommand $LASTEXITCODE 'Reading challenge progress'
    if ([string]::IsNullOrWhiteSpace($v)) { return $null }
    return $v
}

function Get-Unlocked {
    $v = Get-ProgressValue 'unlocked'
    if (-not $v) { Set-Unlocked 1; return 1 }
    return [int]$v
}

function Set-Unlocked([int]$n) {
    Set-ProgressValue 'unlocked' "$n"
}

function Set-ChallengeStartTime([int]$Number) {
    Set-ProgressValue "started-$Number" ([DateTime]::UtcNow.ToString('o'))
}

function Get-ChallengeStartTime([int]$Number) {
    $v = Get-ProgressValue "started-$Number"
    if (-not $v) { return $null }
    try { return [datetime]::Parse($v, $null, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() }
    catch { throw "The recorded start time for Challenge $Number is invalid. Start the challenge again; earlier alerts cannot be used as evidence." }
}

function Confirm-SelfAttest([string]$Prompt, [string]$ProbeStatus = 'not-probed') {
    $ans = Read-Host "[self-attestation] $Prompt [y/N]"
    $accepted = $ans -match '^(y|yes)$'
    $script:VerificationEvidence.Add([pscustomobject]@{ Prompt = $Prompt; Type = 'self-attested'; Pass = $accepted; ProbeStatus = $ProbeStatus })
    return $accepted
}

# ---------------------------------------------------------------------------
# Agent / alerting verification (real checks, not self-attestation)
# ---------------------------------------------------------------------------
function Get-AetherionSubscriptionId {
    $st = Get-AetherionState
    Assert-AetherionSubscription $st
    return Get-AetherionStateSubscriptionId $st
}

function Get-AgentResource {
    $st = Get-AetherionState
    $sub = Get-AetherionSubscriptionId
    $agents = Invoke-AetherionAzJson -Arguments @('resource', 'list', '--resource-group', $st.resourceGroup,
        '--resource-type', 'Microsoft.App/agents', '--subscription', $sub) -Operation 'Discovering this environment agent'
    if (-not $agents -or $agents.Count -eq 0) { return $null }
    if (@($agents).Count -gt 1) { throw 'More than one agent exists in this environment. Keep one workshop agent or ask the facilitator to resolve the ambiguity.' }
    return Invoke-AetherionAzJson -Arguments @('resource', 'show', '--ids', $agents[0].id, '--api-version', '2026-01-01',
        '--subscription', $sub) -Operation 'Reading this environment agent'
}

# ---------------------------------------------------------------------------
# SRE Agent data-plane API
#
# ARM exposes only a fraction of the agent's configuration. Everything the portal
# shows - connected repos, scheduled tasks, subagents, skills, response plans -
# lives behind the agent's own endpoint, which takes a token for the
# 'https://azuresre.ai' audience (an ARM-audience token is rejected).
#
# Every function here returns $null on ANY failure rather than throwing, so a
# grader can fall back to asking the attendee instead of failing them because a
# token expired or the API moved.
# ---------------------------------------------------------------------------
function Get-SreEndpoint {
    if ($script:SreEndpointCache) { return $script:SreEndpointCache }
    $a = Get-AgentResource
    if (-not $a -or -not $a.properties.agentEndpoint) { return $null }
    $script:SreEndpointCache = $a.properties.agentEndpoint.TrimEnd('/')
    return $script:SreEndpointCache
}

function Get-SreDataToken {
    if ($script:SreTokenCache -and (Get-Date) -lt $script:SreTokenExpiry) { return $script:SreTokenCache }
    $t = az account get-access-token --resource 'https://azuresre.ai' --query accessToken -o tsv 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($t)) {
        $script:LastProbeError = 'Could not obtain an SRE Agent data-plane token. Check sign-in and access to azuresre.ai.'
        return $null
    }
    $script:SreTokenCache = $t
    $script:SreTokenExpiry = (Get-Date).AddMinutes(40)
    return $t
}

# Unknown routes fall through to the SPA's index.html rather than returning 404,
# so an HTML body means "no such API", not "empty result".
function Invoke-SreData([string]$Path) {
    $ep = Get-SreEndpoint;    if (-not $ep) { $script:LastProbeError = 'No SRE Agent data-plane endpoint is available.'; return $null }
    $tok = Get-SreDataToken;  if (-not $tok) { return $null }
    try {
        $r = Invoke-WebRequest -Uri "$ep$Path" -Headers @{ Authorization = "Bearer $tok" } `
            -TimeoutSec 45 -UseBasicParsing -ErrorAction Stop
    }
    catch { $script:LastProbeError = $_.Exception.Message; return $null }
    if (-not $r.Content -or $r.Content -match '<!doctype html>') { $script:LastProbeError = 'The agent returned no API JSON (the route may have changed).'; return $null }
    # ConvertFrom-Json turns '[]' into $null, which would be indistinguishable from a
    # failed call. The comma stops PowerShell unrolling the empty array back to $null.
    if ($r.Content.Trim() -eq '[]') { return , @() }
    try { return ($r.Content | ConvertFrom-Json) } catch { $script:LastProbeError = 'The agent API response was not valid JSON.'; return $null }
}

# Grade objectively when the API answers; ask the attendee when it cannot.
# $Probe returns $true, $false, or $null meaning "could not determine".
function Confirm-Verified([string]$Prompt, [scriptblock]$Probe, [string]$Evidence = '') {
    $result = $null
    $script:LastProbeError = ''
    try { $result = & $Probe } catch { $script:LastProbeError = $_.Exception.Message; $result = $null }
    if ($null -ne $result) {
        $mark = if ($result) { 'OK  ' } else { 'MISS' }
        $colour = if ($result) { 'Green' } else { 'Yellow' }
        $detail = if ($Evidence) { " ($Evidence)" } else { '' }
        Write-Host ("  [{0}] [objective] {1}{2}" -f $mark, $Prompt, $detail) -ForegroundColor $colour
        $script:VerificationEvidence.Add([pscustomobject]@{ Prompt = $Prompt; Type = 'objective'; Pass = [bool]$result; ProbeStatus = 'verified' })
        return [bool]$result
    }
    $reason = if ($script:LastProbeError) { $script:LastProbeError } else { 'This setting is not available through the current verification API.' }
    Write-Warning "Objective verification unavailable: $reason"
    return Confirm-SelfAttest $Prompt -ProbeStatus 'unavailable'
}

# The response plan list is not exposed on the ARM resource, but connecting an
# incident platform is its hard prerequisite - no connection, no plan, no trigger.
function Test-IncidentPlatformConnected {
    $a = Get-AgentResource
    if (-not $a) { return $false }
    return ($a.properties.incidentManagementConfiguration.type -eq 'AzMonitor')
}

# Log Analytics shows up as a connector child resource, not on logConfiguration,
# which stays null even when the workspace is connected. GitHub is not exposed in
# ARM at all, so it can only be confirmed in the portal.
function Get-AgentContextGaps {
    $a = Get-AgentResource
    if (-not $a) { return @('agent') }
    $j = az rest --method get --uri "https://management.azure.com$($a.id)/connectors?api-version=2026-01-01" -o json 2>$null
    Assert-AetherionCommand $LASTEXITCODE 'Reading the agent Log Analytics connectors'
    if (-not $j) { throw 'The agent connectors response is unavailable; logs context is not verified.' }
    $connectors = ($j | ConvertFrom-Json).value
    $hasLaw = $connectors | Where-Object {
        $_.properties.dataConnectorType -eq 'LogAnalytics' -and $_.properties.provisioningState -eq 'Succeeded'
    }
    if ($hasLaw) { return @() }
    return @('logs/Log Analytics')
}

# The agent can diagnose the APIM fault in challenge 5 but not remediate it
# without this role, so catch a missing grant here rather than mid-incident.
function Test-AgentApimAccess {
    $st = Get-AetherionState
    $a  = Get-AgentResource
    if (-not $a) { return $false }
    $identityId = $a.properties.actionConfiguration.identity
    if (-not $identityId) { return $false }
    $principalId = az identity show --ids $identityId --query principalId -o tsv --only-show-errors
    Assert-AetherionCommand $LASTEXITCODE 'Reading the agent principal for APIM verification'
    if (-not $principalId) { return $false }
    $scope = az resource show -g $st.resourceGroup -n $st.apimName `
        --resource-type Microsoft.ApiManagement/service --query id -o tsv --only-show-errors
    Assert-AetherionCommand $LASTEXITCODE 'Reading the APIM permission scope'
    if (-not $scope) { return $false }
    $n = az role assignment list --assignee-object-id $principalId --scope $scope `
        --fill-principal-name false --query "[?roleDefinitionName=='API Management Service Contributor'] | length(@)" -o tsv --only-show-errors
    Assert-AetherionCommand $LASTEXITCODE 'Verifying the scoped agent APIM role'
    return ([int]$n -gt 0)
}

# True while THIS environment's Sev1 alert is currently Fired. An alert only produces a new
# instance (and so a new agent thread) after the previous one has resolved, and Challenge 4's
# baggage errors can trip the same alert, so Challenge 5 waits for it to clear first.
function Test-OwnIncidentAlertActive {
    $st  = Get-AetherionState
    $sub = Get-AetherionSubscriptionId
    $rule = Get-IncidentAlertName
    $alerts = Invoke-AetherionAzJson -Arguments @('rest', '--method', 'get', '--uri',
        "https://management.azure.com/subscriptions/$sub/providers/Microsoft.AlertsManagement/alerts",
        '--url-parameters', 'api-version=2019-05-05-preview', 'timeRange=1h', 'monitorCondition=Fired') -Operation 'Reading active incident alerts'
    foreach ($al in $alerts.value) {
        $e = $al.properties.essentials
        if ($e.alertRule -match [regex]::Escape($rule) -and $e.monitorCondition -eq 'Fired') { return $true }
    }
    return $false
}

function Wait-OwnIncidentAlertClear([int]$TimeoutMinutes = 12) {
    if (-not (Test-OwnIncidentAlertActive)) { return }
    Write-Host "Your Sev1 alert is still firing from the previous incident. A new alert (and a new agent thread)" -ForegroundColor Yellow
    Write-Host "only appears after it resolves, so waiting for it to clear (up to $TimeoutMinutes min)..." -ForegroundColor Yellow
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline -and (Test-OwnIncidentAlertActive)) { Start-Sleep -Seconds 30; Write-Host "  still firing..." -ForegroundColor Gray }
    if (Test-OwnIncidentAlertActive) { throw 'The previous alert has not cleared. Reset, wait for resolution, and start Challenge 5 again; a new auto-trigger cannot be verified yet.' }
    else { Write-Host "  Cleared." -ForegroundColor Green }
}

# Proves the alert -> response plan path actually works, rather than asking.
# Scoped to a start time so an earlier challenge's alert cannot satisfy this one.
function Test-MajorIncidentAlertFired([datetime]$Since) {
    $st   = Get-AetherionState
    $sub  = Get-AetherionSubscriptionId
    $rule = Get-IncidentAlertName
    # timeRange only accepts a fixed set of values, so pick the smallest that covers $Since.
    $age = ((Get-Date).ToUniversalTime() - $Since).TotalHours
    $range = if ($age -le 1) { '1h' } elseif ($age -le 8) { '8h' } elseif ($age -le 24) { '1d' } else { '7d' }
    $uri = "https://management.azure.com/subscriptions/$sub" +
           "/providers/Microsoft.AlertsManagement/alerts"

    $alerts = Invoke-AetherionAzJson -Arguments @('rest', '--method', 'get', '--uri', $uri,
        '--url-parameters', 'api-version=2019-05-05-preview', "timeRange=$range") -Operation 'Reading incident alert history'

    $styles = [Globalization.DateTimeStyles]::AdjustToUniversal -bor `
              [Globalization.DateTimeStyles]::AssumeUniversal
    foreach ($al in $alerts.value) {
        $e = $al.properties.essentials
        # Match the rule name AND this resource group: other attendees in the same
        # subscription have look-alike rules, and the alert list is subscription-wide.
        if ($e.alertRule -notmatch [regex]::Escape($rule)) { continue }
        if ($e.alertRule -notmatch [regex]::Escape("/resourcegroups/$($st.resourceGroup)/") -and
            "$($e.targetResourceGroup)" -ne "$($st.resourceGroup)") { continue }
        if ($e.severity -ne 'Sev1') { continue }
        [datetime]$started = [datetime]::MinValue
        if ([datetime]::TryParse($e.startDateTime, [Globalization.CultureInfo]::InvariantCulture,
                                 $styles, [ref]$started)) {
            if ($started -ge $Since) { return $true }
        }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Challenge catalogue (six core challenges and two optional extras)
#   Start = scriptblock that injects the fault / narrates the scenario
#   Check = scriptblock returning @{ Pass = [bool]; Detail = 'string' }
#
# Storyline note: the check-in degradation is ONE ongoing incident spanning two
# challenges. It is injected in challenge 2 (detect + investigate, read-only, no
# fix) and only resolved in challenge 3 - so challenge 3 does NOT re-inject the
# booking latency; it only resolves it.
#
# NanoHack numbering (the full MicroHack numbers in brackets):
#   1 (1)  onboard + baseline
#   2 (2)  detect + read-only investigation; the fault stays open
#   3 (3)  controlled recovery of check-in
#   4 (6)  bounded autonomy + Sev1 response plan
#   5 (7)  major incident
#   6 (8)  leadership briefing
#   A (4), B (5): optional extras, selected with 'A' / 'B' (internal keys 7 and 8).
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Objective probes, built on the data-plane API above.
# Each returns $true / $false, or $null when it cannot tell (API unreachable,
# route moved, agent not created yet) so the caller can fall back to asking.
# ---------------------------------------------------------------------------

function Get-OnlyConfiguredRepository($Response) {
    if (-not $Response.PSObject.Properties['value']) { throw 'The repository API returned an unexpected response.' }
    $repos = @($Response.value | Where-Object { $null -ne $_ })
    if ($repos.Count -ne 1 -or $Response.nextLink) { return $null }
    return $repos[0]
}

# Readiness does not establish that the attendee selected the correct private copy.
function Test-CodeRepoReady {
    $r = Invoke-SreData '/api/v2/repos'
    if ($null -eq $r) { return $null }
    $repository = Get-OnlyConfiguredRepository $r
    return [bool]($repository -and $repository.properties.cloneStatus -eq 'Ready')
}

function Get-CodeRepoDetail {
    $r = Invoke-SreData '/api/v2/repos'
    if ($null -eq $r) { return '' }
    $m = Get-OnlyConfiguredRepository $r
    if (-not $m) { return 'expected exactly one application-copy repository' }
    return "$($m.properties.cloneStatus)"
}

# Challenge 1: verify recurrence and UTC time, not merely the presence of a task.
function Test-ScheduledTaskExists {
    $r = Invoke-SreData '/api/v1/scheduledtasks'
    if ($null -eq $r) { return $null }
    $tasks = @(if ($r.PSObject.Properties['value']) { $r.value } elseif ($r.PSObject.Properties['tasks']) { $r.tasks } else { $r })
    foreach ($task in $tasks) {
        if ($task.status -ne 'Active' -or "$($task.cronExpression)".Trim() -notmatch '^0\s+8\s+\*\s+\*\s+\*$' -or -not $task.threadId) { continue }
        try { $nextRun = [datetimeoffset]$task.nextExecutionTime }
        catch [System.Management.Automation.PSInvalidCastException] { throw 'The daily health-check task has an invalid next execution timestamp.' }
        if ($nextRun.UtcDateTime.TimeOfDay -eq [timespan]::FromHours(8)) { return $true }
    }
    return $false
}

# Extra B: the subagent exists, its tools are scoped rather than inherited,
# and - the point of the exercise - it holds no kubectl write tool.
function Get-SubagentSummary {
    $r = Invoke-SreData '/api/v1/extendedAgent/agents?page=1&limit=200'
    if ($null -eq $r) { return $null }
    $list = @(if ($r.value) { $r.value } elseif ($r.data) { $r.data } elseif ($r.agents) { $r.agents } else { $r })
    $sub = $list | Where-Object { "$($_.name)" -match 'aks' -or "$($_.displayName)" -match 'aks' } | Select-Object -First 1
    if (-not $sub) { return @{ Found = $false } }
    $blob = ($sub | ConvertTo-Json -Depth 12 -Compress)
    return @{
        Found    = $true
        Name     = "$($sub.name)"
        HasRead  = [bool]($blob -match 'RunKubectlReadCommand')
        HasWrite = [bool]($blob -match 'RunKubectlWriteCommand')
    }
}

# Extra B: the authored skill is registered on the agent.
function Test-SkillRegistered([string]$Match = 'crew') {
    $r = Invoke-SreData '/api/v2/agent/skills?limit=200'
    if ($null -eq $r) { return $null }
    $blob = ($r | ConvertTo-Json -Depth 12 -Compress)
    return [bool]($blob -match $Match)
}

# The Sev1 alert rule that belongs to THIS environment. Its name carries a suffix that
# is unique per resource group (see infra/main.bicep). Many environments share one
# subscription and an SRE Agent scans every alert in its subscription, so the response
# plan must filter on this exact name or it would pick up other attendees' alerts.
function Get-IncidentAlertName {
    $n = (Get-AetherionState).incidentAlertName
    if ([string]::IsNullOrWhiteSpace($n)) {
        throw "Your state file has no alert name. Run ./scripts/attach-environment.ps1 -Force again."
    }
    return "$n"
}

# All the text a plan filters the title on. The plan stores it in three fields
# (titleContains, titleContainsAny, titleContainsAll); read them all so a correctly
# configured plan is never marked wrong because of which field the portal used.
function Get-PlanTitleText($plan) {
    $parts = @("$($plan.titleContains)") + @($plan.titleContainsAny | ForEach-Object { "$_" }) + @($plan.titleContainsAll | ForEach-Object { "$_" })
    return (($parts | Where-Object { $_ }) -join ' ')
}

# Challenge 4: the Sev1 response plan, read from the same store the portal reads.
# 'mergeEnabled' is the alert-reinvestigation cooldown; 'handlingAgent' empty or
# 'meta_agent' (the portal's default, shown as "Meta Agent") means no custom subagent
# is bound, which is what the challenge asks for.
# 'TitleIsMine' is true only when 'Title contains' holds this environment's alert name.
function Get-ResponsePlanSummary {
    $r = Invoke-SreData '/api/v1/incidentPlayground/filters'
    if ($null -eq $r) { return $null }
    $plans = @($r)
    if ($plans.Count -eq 0) { return @{ Count = 0 } }
    $mine = Get-IncidentAlertName
    $sev1plans = @($plans | Where-Object { $_.isEnabled -and ($_.priorities -contains 'Sev1') })
    $sev1 = $sev1plans | Where-Object { (Get-PlanTitleText $_) -like "*$mine*" } | Select-Object -First 1
    if (-not $sev1) { $sev1 = $sev1plans | Select-Object -First 1 }
    return @{
        Count        = $plans.Count
        Found        = [bool]$sev1
        Id           = if ($sev1) { "$($sev1.id)" } else { '' }
        Autonomous   = [bool]($sev1 -and $sev1.agentMode -eq 'autonomous')
        NoSubagent   = [bool]($sev1 -and ([string]::IsNullOrWhiteSpace($sev1.handlingAgent) -or $sev1.handlingAgent -eq 'meta_agent'))
        TitleIsMine  = [bool]($sev1 -and (Get-PlanTitleText $sev1) -like "*$mine*")
        NoExclusions = [bool]($sev1 -and @($sev1.titleNotContains | Where-Object { $_ }).Count -eq 0)
        CooldownOff  = [bool]($sev1 -and -not $sev1.mergeEnabled)
    }
}

function Get-AgentRunMode {
    $a = Get-AgentResource
    if (-not $a) { return $null }
    return "$($a.properties.actionConfiguration.mode)"
}

# Challenge 6: the RCA and the pull request must exist on the attendee's copy of
# the application repo.
# Uses the GitHub CLI because that is what the lab already assumes is installed;
# returns $null (ask instead) when gh is missing or unauthenticated.
function Get-AppRepoSlug {
    $r = Invoke-SreData '/api/v2/repos'
    if ($null -ne $r) {
        $m = Get-OnlyConfiguredRepository $r
        if ($m -and $m.properties.url -match '^https://github\.com/([a-z0-9-]+/[a-z0-9_.-]+?)(?:\.git)?/?$') { return $Matches[1] }
    }
    return $null
}

function Invoke-GhJson([string]$Path) {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { return $null }
    $out = gh api $Path 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($out)) { return $null }
    $text = ($out | Out-String).Trim()
    if ($text -eq '[]') { return , @() }
    try { return ($text | ConvertFrom-Json) } catch { return $null }
}

function Test-RcaIssueFiled {
    $slug = Get-AppRepoSlug
    if (-not $slug) { return $null }
    $issues = Invoke-GhJson "repos/$slug/issues?state=all&per_page=100"
    if ($null -eq $issues) { return $null }
    return [bool](@($issues | Where-Object { $_.title -match '(?i)rca' -and -not $_.pull_request }).Count -gt 0)
}

function Test-PullRequestOpened {
    $slug = Get-AppRepoSlug
    if (-not $slug) { return $null }
    $prs = Invoke-GhJson "repos/$slug/pulls?state=all&per_page=100"
    if ($null -eq $prs) { return $null }
    return [bool](@($prs).Count -gt 0)
}

$script:Challenges = [ordered]@{
    1 = @{
        Title = 'Onboard the Agent and Establish the Baseline'
        Kind  = 'baseline'
        Start = {
            Write-Host "No incident - the platform is green on purpose while you get oriented." -ForegroundColor Gray
            Write-Host "Open the Ops Center and Grafana, connect your SRE Agent to the resource group"
            Write-Host "in Review mode and record timestamped healthy measurements."
            Write-Host "In SRE Agent -> Live reports -> New report, create 'Aetherion Operations Baseline'."
            Write-Host "Open it from the gallery and Reload to verify current app data; Grafana is separate."
            Write-Host "Schedule the normal chat's daily health check at 08:00 UTC, not report rebuilding."
        }
        Check = {
            $s = Get-AetherionStatus
            $allOk = (Test-AllAetherionServicesServing $s) -and $s.overall -eq 'operational'
            if (-not $allOk) { return @{ Pass = $false; Detail = "platform not fully healthy (overall=$($s.overall))" } }
            $agent = [bool](Get-AgentResource)
            if (-not $agent) {
                Write-Host "  No Microsoft.App/agents resource found - create the SRE Agent before grading." -ForegroundColor Yellow
            }
            $gaps = if ($agent) { Get-AgentContextGaps } else { @('agent') }
            $ctx  = ($gaps.Count -eq 0)
            if ($agent -and -not $ctx) {
                Write-Host "  Agent setup is incomplete, not connected to: $($gaps -join ', ')." -ForegroundColor Yellow
                Write-Host "  Reopen the agent's setup wizard and finish those connections." -ForegroundColor Yellow
            }
            # Review mode is what makes challenges 1-3 teachable, but challenge 4
            # deliberately switches to autonomous - so stop demanding review once the
            # attendee has legitimately got that far, or re-running this check fails.
            $conn = $agent -and (Confirm-Verified 'Is your SRE Agent running in Review mode?' `
                {
                    $m = Get-AgentRunMode
                    if (-not $m) { $null }
                    elseif (Get-ChallengeStartTime 4) { $true }
                    else { $m -eq 'review' }
                } "run mode: $(Get-AgentRunMode)")
            $code = $agent -and (Confirm-Verified 'Does Build + configure -> Context -> Code access show exactly one Connected repository with a successful Last synced time?' `
                { Test-CodeRepoReady } (Get-CodeRepoDetail))
            $appCopy = $agent -and (Confirm-SelfAttest 'Does that connected GitHub URL match your private application copy, not the public template or lab repository?')
            # Regulatory requirement: Azure OpenAI (EU Data Boundary), never Anthropic.
            $provider = if ($agent) { $dm = (Get-AgentResource).properties.defaultModel; "$($dm.provider) / $($dm.name)" } else { '' }
            $model = $agent -and (Confirm-Verified 'Is the agent on the Azure OpenAI model provider (not Anthropic)?' `
                { if ([string]::IsNullOrWhiteSpace($dm.provider)) { $null } else { $dm.provider -in @('AzureOpenAI', 'MicrosoftFoundry') } } "model: $provider")
            if ($agent -and -not $model) {
                Write-Host "  Regulatory requirement: the agent must use Azure OpenAI. Change it in the agent's settings." -ForegroundColor Yellow
            }
            $sched = Confirm-Verified 'Is a recurring daily 08:00 UTC task Active, with its next run at 08:00 UTC?' { Test-ScheduledTaskExists }
            $base = Confirm-SelfAttest 'Have you preserved the UTC-timestamped healthy baseline and measured values, and confirmed the daily task runs the normal baseline health check rather than report authoring or rebuilding?'
            $report = $agent -and (Confirm-SelfAttest 'In SRE Agent -> Live Reports, have you saved Aetherion Operations Baseline, reopened its gallery tile and used Reload to verify current data for your own app, not Grafana or a chat-only answer?')
            @{ Pass = ($allOk -and $agent -and $ctx -and $conn -and $model -and $code -and $appCopy -and $base -and $report -and $sched); Detail = "platform healthy=$allOk, agentExists=$agent, modelProvider=$model, logsConnected=$ctx, codeReady=$code, privateAppCopy=$appCopy (self-attested), agent connected=$conn, baseline=$base, nativeLiveReport=$report (self-attested), schedule=$sched" }
        }
    }

    2 = @{
        Title = 'Detect and Investigate Without Touching Production'
        Kind  = 'fault'
        Start = {
            Invoke-Fault 'booking' 'cache-endpoint'
            Set-Load 'surge'
            Write-Host "INCIDENT P2 (open): passengers report online check-in has slowed to a crawl." -ForegroundColor Yellow
            Write-Host "Complaints are rising as a passenger surge builds. Root cause is unknown."
            Write-Host "Detect and characterize the symptom, then form a root-cause hypothesis from"
            Write-Host "telemetry and logs - all READ-ONLY. Do NOT fix it yet; the next challenge resolves it."
        }
        Check = {
            $done = Confirm-SelfAttest 'Have you confirmed the check-in degradation AND formed a read-only root-cause hypothesis backed by at least two evidence sources (no fix yet)?'
            $mins = $null
            if ($done) {
                $t0 = Get-ChallengeStartTime 2
                if ($t0) {
                    $mins = [int][math]::Round(([DateTime]::UtcNow - $t0).TotalMinutes)
                    Set-ProgressValue 'checkin-investigation-minutes' "$mins"
                    Write-Host "  Check-in investigation: ${mins} min. Preserved as a task observation, not a memory-performance benchmark." -ForegroundColor Gray
                }
            }
            @{ Pass = $done; Detail = "symptom observed + read-only hypothesis formed=$done, minutes=$mins" }
        }
    }

    3 = @{
        Title = 'Controlled Recovery'
        Kind  = 'fault'
        Start = {
            # No new fault: this continues the check-in incident that challenge 2 opened.
            Write-Host "The check-in incident from challenge 2 is still open. Recover it under human" -ForegroundColor Yellow
            Write-Host "approval (Review mode) with the least disruptive safe action."
        }
        Check = {
            $okBook   = (Test-ServiceHealthy 'booking' 400)
            $latBook  = Get-ServiceLatencyMs 'booking'
            $cacheOk  = (Get-EnvOverride 'booking' 'REDIS_HOST') -eq ''
            @{ Pass = ($okBook -and $cacheOk); Detail = "booking healthy=$okBook (p95 ${latBook}ms) cacheEndpointRestored=$cacheOk" }
        }
    }

    7 = @{
        Title = "Give the Agent Aetherion's Operational Knowledge"
        Kind  = 'fault'
        Start = {
            Invoke-Fault 'crew-scheduling' 'slow-query'
            Set-Load 'crew-burst'
            Write-Host "INCIDENT P2: crew scheduling is timing out, and the services sharing its database" -ForegroundColor Yellow
            Write-Host "are slowing down with it. The database is busy, not broken - find which service is"
            Write-Host "causing it. The sanctioned remediation lives in Aetherion's runbooks, so ground the"
            Write-Host "agent in the knowledge base (repair the query path, never delete the database)."
        }
        Check = {
            $ok   = (Test-ServiceHealthy 'crew-scheduling' 400)
            $lat  = Get-ServiceLatencyMs 'crew-scheduling'
            $reps = Get-DesiredReplicas 'crew-scheduling'
            # Graded on the outcome, not on any one remedy: the roster rush is still
            # running, and only fixing the query path brings latency back inside the
            # 400ms budget. Replicas and pool headroom cannot, because the database
            # is the constraint.
            @{ Pass = $ok; Detail = "crew-scheduling healthy=$ok latency=${lat}ms (budget 400ms) replicas=$reps" }
        }
    }

    8 = @{
        Title = 'Engineer the Agent: Specialist Subagent and Reusable Skill'
        Kind  = 'config'
        Start = {
            Write-Host "The platform is stable - the right time to invest in tooling." -ForegroundColor Gray
            Write-Host "Nothing is broken in this challenge; there is no fault to find." -ForegroundColor Gray
            Write-Host "Create a custom subagent specialized in AKS triage for the aetherion namespace,"
            Write-Host "then encode the crew query-path recovery as a reusable skill (with guardrails)."
            Write-Host ""
            Write-Host "  Scope the subagent's TOOLS, do not leave them inherited. A subagent with all 46" -ForegroundColor Gray
            Write-Host "  tools is a persona, not a specialist, and its 'read-only' instruction is only a" -ForegroundColor Gray
            Write-Host "  request. Removing RunKubectlWriteCommand is what makes read-only true." -ForegroundColor Gray
            Write-Host ""
            Write-Host "  Then decide who owns the skill. Built in the same challenge does not mean they" -ForegroundColor Gray
            Write-Host "  belong together: a skill belongs to whichever agent has both the remit AND the" -ForegroundColor Gray
            Write-Host "  tools to execute it." -ForegroundColor Gray
            Write-Host ""
            Write-Host "You will lean on both in the final incident."
        }
        Check = {
            $sa = Get-SubagentSummary
            $sub = Confirm-Verified 'Did you create an AKS-specialist subagent and use it for a scoped investigation?' `
            { if ($null -eq $sa) { $null } else { [bool]$sa.Found } } $(if ($sa -and $sa.Found) { "found '$($sa.Name)'" } else { '' })
            # The whole lesson: read tool present, write tool absent. A subagent that
            # merely *says* it is read-only in its instructions has not been scoped.
            $scoped = Confirm-Verified 'Did you scope its tools (not inherited) and verify RunKubectlReadCommand is present and RunKubectlWriteCommand is absent?' `
            { if ($null -eq $sa -or -not $sa.Found) { $null } else { $sa.HasRead -and -not $sa.HasWrite } } `
                $(if ($sa -and $sa.Found) { "read=$($sa.HasRead) write=$($sa.HasWrite)" } else { '' })
            $skill = Confirm-Verified 'Did you author a reusable recovery skill (crew query path, guardrails intact) and confirm it loads?' `
            { Test-SkillRegistered 'crew' }
            $owner = Confirm-SelfAttest 'Did you decide which agent owns the crew recovery skill, and can you say why?'
            @{ Pass = ($sub -and $scoped -and $skill -and $owner); Detail = "AKS specialist created+used=$sub, tools scoped+verified=$scoped, reusable skill authored=$skill, skill ownership decided=$owner" }
        }
    }

    4 = @{
        Title = 'Autonomous Recovery and Sev1 Plan'
        Kind  = 'fault'
        Start = {
            Invoke-Fault 'baggage' 'canary'
            Write-Host "INCIDENT P3 (bounded): the baggage service is returning errors to a slice of" -ForegroundColor Yellow
            Write-Host "traffic. Blast radius is small and the remediation is well understood - the safe"
            Write-Host "place to let the agent run in AUTONOMOUS mode and fix it end-to-end without waiting"
            Write-Host "for per-action approval. Watch it detect, decide and act; you supervise the outcome."
            Write-Host ""
            $alert = Get-IncidentAlertName
            Write-Host "Then productize the autonomy: wire a response plan on the agent filtered to" -ForegroundColor Gray
            Write-Host "Sev1 AND to YOUR alert, so the next major incident auto-triggers an investigation"
            Write-Host "instead of waiting for a human."
            Write-Host ""
            Write-Host "  YOUR alert name (Title contains):  $alert" -ForegroundColor Green
            Write-Host '  Use this exact title and your dedicated subscription; do not monitor unrelated resource groups.' -ForegroundColor Yellow
        }
        Check = {
            $ok     = (Test-ServiceHealthy 'baggage' 400)
            $err    = Get-ServiceErrorRate 'baggage'
            $canary = Test-CanaryPresent 'baggage'
            $apim = Test-AgentApimAccess
            if (-not $apim) {
                Write-Host "  Challenge 5 requires API Management Service Contributor on this app's APIM only." -ForegroundColor Yellow
                Write-Host "  Run: ./scripts/grant-agent-apim-access.ps1" -ForegroundColor Yellow
            }
            $mode = Get-AgentRunMode
            $auto = Confirm-Verified "Is the agent's saved run mode Autonomous?" `
            { if (-not $mode) { $null } else { $mode -eq 'autonomous' } } "run mode: $mode"
            $agentRecovery = Confirm-SelfAttest 'Did the agent remediate baggage within your guardrails, with its actions reviewed (not a manual fix)?'

            $conn = Test-IncidentPlatformConnected
            if (-not $conn) {
                Write-Host "  Azure Monitor is not connected as an incident platform, so no response plan can exist." -ForegroundColor Yellow
                Write-Host "  Incidents -> Triggers & response plans -> connect Azure Monitor (not PagerDuty)." -ForegroundColor Yellow
            }
            # Read from the same store the portal reads, so a plan that looks right but
            # would never fire is caught here rather than in the middle of challenge 5.
            $plan = $false
            if ($conn) {
                Write-Host ""
                Write-Host "  Checking your Sev1 response plan. Challenge 5 is graded on the alert firing." -ForegroundColor Gray
                $rp = Get-ResponsePlanSummary
                $alert = Get-IncidentAlertName
                $pOn = Confirm-Verified 'Is your plan listed with Status On and Severity Sev1?' `
                { if ($null -eq $rp) { $null } else { [bool]$rp.Found } } $(if ($rp -and $rp.Found) { "plan '$($rp.Id)'" } else { '' })
                $pTitle = Confirm-Verified "Is 'Title contains' set to YOUR alert name ($alert) and 'Title does not contain' empty?" `
                { if ($null -eq $rp -or -not $rp.Found) { $null } else { $rp.TitleIsMine -and $rp.NoExclusions } }
                $pSub = Confirm-Verified 'Is Response subagent left on the default "Meta Agent" (no custom subagent)?' `
                { if ($null -eq $rp -or -not $rp.Found) { $null } else { $rp.NoSubagent } }
                $pAuto = Confirm-Verified 'Is the agent autonomy level on the plan set to Autonomous?' `
                { if ($null -eq $rp -or -not $rp.Found) { $null } else { $rp.Autonomous } }
                $pCool = Confirm-Verified 'Is alert reinvestigation cooldown disabled (it defaults to 3 hours and will silently block a re-run)?' `
                { if ($null -eq $rp -or -not $rp.Found) { $null } else { $rp.CooldownOff } }
                $pQuick = Confirm-Verified 'Is yours the only response plan (any default quickstart plan deleted)?' `
                { if ($null -eq $rp) { $null } else { $rp.Count -le 1 } } $(if ($rp) { "$($rp.Count) plan(s) defined" } else { '' })
                $plan = ($pOn -and $pTitle -and $pSub -and $pAuto -and $pCool -and $pQuick)
                if (-not $plan) {
                    Write-Host ""
                    Write-Host "  Fix the plan now. Every 'no' above is a way for your alert to fire and your plan" -ForegroundColor Yellow
                    Write-Host "  to ignore it (or to react to someone else's alert), which you would not discover" -ForegroundColor Yellow
                    Write-Host "  until Challenge 5 is open. Your alert name: $alert" -ForegroundColor Yellow
                }
            }
            @{ Pass = ($ok -and $err -eq 0 -and (-not $canary) -and $auto -and $agentRecovery -and $plan -and $apim); Detail = "baggage healthy=$ok errorRate=$err% canaryStillServing=$canary autonomous=$auto agentRecovery=$agentRecovery (self-attested) platformConnected=$conn responsePlan=$plan apimAccess=$apim" }
        }
    }

    5 = @{
        Title = 'Final Incident: Restore Global Check-In Before Peak Departure'
        Kind  = 'fault'
        Start = {
            Wait-OwnIncidentAlertClear
            Invoke-Fault 'flight-ops' 'badimage'
            Invoke-Fault 'crew-scheduling' 'slow-query'
            Invoke-Fault 'booking' 'cpu-starve'
            Invoke-Fault 'apim' 'bad-backend'
            Set-Load 'major'
            Write-Host "MAJOR INCIDENT: multiple services fail at once during a passenger surge, minutes" -ForegroundColor Red
            Write-Host "before peak departures. The flight board is dark, crew and check-in are degraded,"
            Write-Host "and the API front door is failing legitimate traffic. Triage by impact and recover."
            Write-Host ""
            Write-Host "  YOU ARE NOT FIRST ON SCENE. Your Sev1 plan from Challenge 4 is armed at" -ForegroundColor Yellow
            Write-Host "  AUTONOMOUS, so within a couple of minutes your alert ($(Get-IncidentAlertName)) fires," -ForegroundColor Yellow
            Write-Host "  auto-triggers the agent, and it starts changing things without asking you." -ForegroundColor Yellow
            Write-Host "  Find the thread it opened by itself and audit what it did before you touch" -ForegroundColor Yellow
            Write-Host "  anything. It will act on some tiers and deliberately hold on others." -ForegroundColor Yellow
            Write-Host ""
            Write-Host "  Incident timeline (as customers experienced it):" -ForegroundColor Gray
            Write-Host "    18:07  A change rolls out to flight-ops"                 -ForegroundColor Gray
            Write-Host "    18:12  Check-in / booking latency begins to climb"       -ForegroundColor Gray
            Write-Host "    18:14  Crew scheduling starts timing out under load"      -ForegroundColor Gray
            Write-Host "    18:17  The live flight board goes dark for all stations"  -ForegroundColor Gray
            Write-Host "    18:21  The API front door starts failing partner traffic" -ForegroundColor Gray
            Write-Host "    18:23  Your Sev1 alert fires and auto-triggers the agent" -ForegroundColor Gray
            Write-Host "    18:25  Major incident declared - you are incident commander" -ForegroundColor Gray
            Write-Host "    18:26  The agent is already acting on its own, unattended" -ForegroundColor Gray
        }
        Check = {
            $imageFlight = Get-ApplicationImage 'flight-ops'
            $expectedImage = Get-ExpectedAetherionApplicationImage (Get-AetherionState)
            $okCrew    = Test-ServiceHealthy 'crew-scheduling' 800
            $latCrew   = Get-ServiceLatencyMs 'crew-scheduling'
            $cpuBook   = Get-CpuLimitMilli 'booking'
            $hpaBook   = Get-HpaMax 'booking'
            $apimOk    = Test-ApimHealthy
            $since     = Get-ChallengeStartTime 5
            $fired = if ($since) { Test-MajorIncidentAlertFired $since } else { $false }
            $s         = Get-AetherionStatus
            $allOk = Test-AllAetherionServicesServing $s
            if (-not $fired) {
                Write-Host "  No Sev1 'major incident' alert fired since this challenge started - the auto-trigger path did not exercise." -ForegroundColor Yellow
                Write-Host "  Check the Sev1 response plan from challenge 4, then re-run start-challenge 5." -ForegroundColor Yellow
                Write-Host "  If your alert was already firing when you started, run ./scripts/reset-environment.ps1," -ForegroundColor Yellow
                Write-Host "  wait about 6 minutes for it to resolve, then run start-challenge 5 again." -ForegroundColor Yellow
            }
            $pass = ($allOk -and $apimOk -and $imageFlight -eq $expectedImage -and $okCrew -and $cpuBook -ge 500 -and $hpaBook -ge 6 -and $fired)
            if ($pass -and $s.overall -ne 'operational') {
                # Expected: this challenge runs an 80-VU 'major' surge, and crew is graded
                # against an 800 ms incident ceiling while the board uses a 400 ms
                # steady-state budget. Say so, or 'PASS ... overall=degraded' reads as a bug.
                Write-Host "  Board still reads '$($s.overall)': every service is serving, but the peak-departure" -ForegroundColor Gray
                Write-Host "  surge is still running and crew is above the 400ms steady-state budget (graded here" -ForegroundColor Gray
                Write-Host "  against the 800ms incident ceiling). Challenge 6 drops the load back to normal." -ForegroundColor Gray
            }
            if ($pass) {
                $investigation = Get-ProgressValue 'checkin-investigation-minutes'
                $t0 = Get-ChallengeStartTime 5
                if ($investigation -and $t0) {
                    $recovery = [int][math]::Round(([DateTime]::UtcNow - $t0).TotalMinutes)
                    Write-Host ""
                    Write-Host "  Task observations: C2 check-in investigation ${investigation} min; C5 multi-fault recovery ${recovery} min." -ForegroundColor Cyan
                    Write-Host "  Different tasks, load and approval paths: this is not causal evidence of memory savings." -ForegroundColor Cyan
                    Write-Host "  Report the evidence and limitations in challenge 6." -ForegroundColor Cyan
                }
            }
            @{ Pass = $pass; Detail = "overall=$($s.overall) apimOk=$apimOk flightImage=$imageFlight crew=${latCrew}ms bookingCpu=${cpuBook}m bookingHpaMax=$hpaBook alertFired=$fired" }
        }
    }

    6 = @{
        Title = 'Boarding Resumes: Brief Airline Leadership'
        Kind  = 'config'
        Start = {
            # Peak departure is over: drop the load generator back to steady state so
            # the board actually reads green while leadership is being briefed.
            # Without this the challenge-5 'major' surge (80 VUs) keeps running and
            # the Ops Center stays amber, contradicting "boarding has resumed".
            Set-Load 'normal'
            Write-Host "The platform is stable and boarding has resumed. Close out the major incident." -ForegroundColor Gray
            Write-Host "Nothing is broken in this challenge; there is no fault to find." -ForegroundColor Gray
            Write-Host "Produce an engineering RCA handover (with change evidence) and a leadership briefing"
            Write-Host "(impact, root cause, recovery, risk, lessons), then have the agent render the briefing as a PDF with a"
            Write-Host "timeline chart. Distinguish symptom, root cause, mitigation and corrective action."
            Write-Host ""
            Write-Host "  Optional: close the loop through GitHub. Add the Connector and file the RCA as an" -ForegroundColor Gray
            Write-Host "  issue, then connect the GitHub MCP server and have the agent branch, commit and" -ForegroundColor Gray
            Write-Host "  open a pull request. Review does not gate every external tool write: restrict" -ForegroundColor Gray
            Write-Host "  token/tool permissions and explicitly authorize the intended publication." -ForegroundColor Gray
        }
        Check = {
            $s = Get-AetherionStatus
            $allOk = (Test-AllAetherionServicesServing $s) -and $s.overall -eq 'operational'
            if (-not $allOk) { return @{ Pass = $false; Detail = "platform not fully healthy yet (overall=$($s.overall)) - resolve challenge 5 first" } }
            $done = Confirm-SelfAttest 'Have you produced the leadership briefing AND engineering RCA handover, and opened a readable briefing PDF with an incident-timeline chart?'
            $pub = Confirm-Verified 'Did the agent publish the RCA as an issue on your copy of aetherion-airops-platform?' `
            { Test-RcaIssueFiled } $(if ($slug = Get-AppRepoSlug) { "repo: $slug" } else { '' })
            $mcp = Confirm-Verified 'Did you connect an MCP server and have the agent open a pull request on your private template copy through it?' `
            { Test-PullRequestOpened }
            # The issue and the pull request are the stretch tasks: reported, not required.
            if (-not ($pub -and $mcp)) {
                Write-Host "  (Stretch tasks 5 and 6 are optional: the RCA issue and the pull request are not required to pass.)" -ForegroundColor Gray
            }
            @{ Pass = ($allOk -and $done); Detail = "platform healthy=$allOk, briefing + handover + readable PDF/timeline self-attested=$done | stretch: RCA issue=$pub, pull request=$mcp" }
        }
    }
}

# The numbered path is 1..6. Keys 7 and 8 are the optional extras A and B.
function Get-MaxChallenge { return 6 }

function ConvertTo-ChallengeKey([string]$Value) {
    switch -Regex ($Value.Trim()) {
        '^[Aa]$' { return 7 }
        '^[Bb]$' { return 8 }
        '^\d+$'  {
            $n = [int]$Value
            if ($n -ge 1 -and $n -le (Get-MaxChallenge)) { return $n }
            throw "Unknown challenge '$Value'. Use 1..$(Get-MaxChallenge), or A / B for the optional extras."
        }
        default  { throw "Unknown challenge '$Value'. Use 1..$(Get-MaxChallenge), or A / B for the optional extras." }
    }
}

# What the attendee types (and sees): 1..6, or A / B.
function Get-ChallengeArg([int]$Number) {
    switch ($Number) { 7 { return 'A' } 8 { return 'B' } default { return "$Number" } }
}

function Get-ChallengeLabel([int]$Number) {
    if ($Number -ge 7) { return "Extra $(Get-ChallengeArg $Number)" }
    return "Challenge $Number"
}

function Get-ChallengeByNumber([int]$Number) {
    # Look up by KEY. An [ordered] dictionary treats an int indexer as a positional
    # (0-based) index, so $script:Challenges[$Number] would return the wrong entry.
    foreach ($e in $script:Challenges.GetEnumerator()) {
        if ([int]$e.Key -eq $Number) { return $e.Value }
    }
    return $null
}

# ---------------------------------------------------------------------------
# Orchestration
# ---------------------------------------------------------------------------
function Start-AetherionChallenge([int]$Number) {
    if (-not $script:Challenges.Contains($Number)) {
        throw "Unknown challenge '$(Get-ChallengeArg $Number)'. Use 1..$(Get-MaxChallenge), or A / B."
    }
    $ch = Get-ChallengeByNumber $Number
    Connect-AetherionCluster (Get-AetherionState)

    Write-Host ""
    Write-Host "=== $(Get-ChallengeLabel $Number) : $($ch.Title) ===" -ForegroundColor Cyan
    Write-Host ""
    if ($Number -in 4, 5) {
        & (Join-Path $PSScriptRoot 'grant-agent-apim-access.ps1') -IfPresent
        & (Join-Path $PSScriptRoot 'grant-agent-monitor-access.ps1')
    }
    Set-ChallengeStartTime $Number
    & $ch.Start
    Write-Host ""
    if ($ch.Kind -eq 'fault') {
        Write-Host "Investigate with the Ops Center + your SRE Agent. Do NOT look at the fault scripts." -ForegroundColor Gray
    }
    Write-Host "When you believe it is resolved, verify with:" -ForegroundColor Gray
    Write-Host "  ./scripts/check-challenge.ps1 $(Get-ChallengeArg $Number)" -ForegroundColor Green
    Write-Host ""
}

function Test-AetherionChallenge([int]$Number) {
    if (-not $script:Challenges.Contains($Number)) {
        throw "Unknown challenge '$(Get-ChallengeArg $Number)'. Use 1..$(Get-MaxChallenge), or A / B."
    }
    $ch = Get-ChallengeByNumber $Number
    Connect-AetherionCluster (Get-AetherionState)
    $script:VerificationEvidence.Clear()
    Write-Host ""
    Write-Host "=== Grading $(Get-ChallengeLabel $Number) : $($ch.Title) ===" -ForegroundColor Cyan
    $result = & $ch.Check
    if ($script:VerificationEvidence.Count -gt 0) {
        Set-ProgressValue "evidence-$Number" (ConvertTo-Json -InputObject $script:VerificationEvidence.ToArray() -Compress)
        $attested = @($script:VerificationEvidence | Where-Object { $_.Type -eq 'self-attested' }).Count
        Write-Host "  Evidence: $($script:VerificationEvidence.Count - $attested) objective check(s), $attested self-attested check(s)." -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "  $($result.Detail)" -ForegroundColor Gray
    Write-Host ""
    if ($result.Pass) {
        Write-Host "  PASS - $(Get-ChallengeLabel $Number) resolved." -ForegroundColor Green
        # Nothing advanced this before, so 'unlocked' sat at 1 for the whole hack.
        if ($Number -lt (Get-MaxChallenge) -and (Get-Unlocked) -lt ($Number + 1)) { Set-Unlocked ($Number + 1) }
        if ($Number -eq (Get-MaxChallenge)) {
            Write-Host "  That was the final challenge - you have restored Aetherion AirOps. Well flown." -ForegroundColor Green
        }
        Write-Host ""
        return $true
    }
    else {
        # Not every challenge has an incident - challenge 1 is green on purpose - so
        # point at the line above rather than asserting something is broken.
        Write-Host "  NOT YET - one or more of the checks above did not pass." -ForegroundColor Yellow
        Write-Host "  The detail line shows which one. Resolve that, then re-run this check." -ForegroundColor Gray
        Write-Host ""
        return $false
    }
}
