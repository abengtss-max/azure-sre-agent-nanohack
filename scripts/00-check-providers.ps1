#Requires -Version 7.0
# Aetherion AirOps - resource provider preflight
# Registers every Azure resource provider the environment needs BEFORE deployment
# so the Bicep deployment never fails halfway on an unregistered provider.

param(
    [string]$SubscriptionId = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

if ($SubscriptionId -ne "") {
    Write-Host "Setting subscription to $SubscriptionId" -ForegroundColor Cyan
    az account set --subscription $SubscriptionId
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Selecting the subscription for provider registration'
}

$providers = @(
    "Microsoft.ContainerService",
    "Microsoft.App",
    "Microsoft.ManagedIdentity",
    "Microsoft.ContainerRegistry",
    "Microsoft.DBforPostgreSQL",
    "Microsoft.ApiManagement",
    "Microsoft.OperationalInsights",
    "Microsoft.OperationsManagement",
    "Microsoft.Insights",
    "Microsoft.Monitor",
    "Microsoft.AlertsManagement",
    "Microsoft.Dashboard",
    "Microsoft.Authorization",
    "Microsoft.Network",
    "Microsoft.Compute",
    "Microsoft.ContainerInstance",
    "Microsoft.Storage"
)

Write-Host "Checking $($providers.Count) resource providers..." -ForegroundColor Cyan
$toRegister = @()

foreach ($p in $providers) {
    $state = az provider show --namespace $p --query registrationState -o tsv --only-show-errors
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Reading provider $p"
    if ($state -ne "Registered") {
        Write-Host "  [$p] = $state -> registering" -ForegroundColor Yellow
        az provider register --namespace $p | Out-Null
        Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Registering provider $p"
        $toRegister += $p
    } else {
        Write-Host "  [$p] = Registered" -ForegroundColor Green
    }
}

if ($toRegister.Count -gt 0) {
    Write-Host "Waiting for $($toRegister.Count) provider(s) to finish registering..." -ForegroundColor Cyan
    foreach ($p in $toRegister) {
        $empty = 0; $waited = 0
        do {
            Start-Sleep -Seconds 10; $waited += 10
            $state = az provider show --namespace $p --query registrationState -o tsv --only-show-errors
            Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Reading provider $p registration"
            Write-Host "  [$p] = $state"
            # An empty answer means az itself is failing (not signed in, or throttled), not that it is still registering.
            if ([string]::IsNullOrWhiteSpace($state)) { $empty++ } else { $empty = 0 }
            if ($empty -ge 6) { throw "Azure CLI returned no status for $p six times in a row. Check 'az account show' and that you are signed in (az login)." }
            if ($waited -ge 1800) { throw "Timed out after 30 minutes waiting for $p to register." }
        } while ($state -ne "Registered")
    }
}

# --- Required subscription FEATURES (beyond provider registration) ------------
# Governed / "subscription-vending" tenants can intercept public-IP creation so
# that AKS's load-balancer public IP requires this feature. Without it the AKS
# node pool never comes up (control plane stays 'Creating' with no VMSS) - in
# every region, and via the portal too.
Write-Host "Checking required subscription features..." -ForegroundColor Cyan
$features = @(
    @{ ns = "Microsoft.Network"; name = "AllowBringYourOwnPublicIpAddress" }
)
$featureChanged = @()
foreach ($f in $features) {
    $fstate = az feature show --namespace $f.ns --name $f.name --query properties.state -o tsv --only-show-errors
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Reading feature $($f.ns)/$($f.name)"
    if ($fstate -ne "Registered") {
        Write-Host "  [$($f.ns)/$($f.name)] = $fstate -> registering" -ForegroundColor Yellow
        az feature register --namespace $f.ns --name $f.name | Out-Null
        Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Registering feature $($f.ns)/$($f.name)"
        $tries = 0
        do {
            Start-Sleep -Seconds 10
            $fstate = az feature show --namespace $f.ns --name $f.name --query properties.state -o tsv --only-show-errors
            Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Reading feature $($f.ns)/$($f.name) registration"
            $tries++
        } while ($fstate -ne "Registered" -and $tries -lt 30)
        if ($fstate -ne 'Registered') { throw "Feature $($f.ns)/$($f.name) did not register within five minutes. Ask the facilitator before continuing." }
        Write-Host "  [$($f.ns)/$($f.name)] = $fstate" -ForegroundColor $(if ($fstate -eq 'Registered') { 'Green' } else { 'Yellow' })
        $featureChanged += $f.ns
    } else {
        Write-Host "  [$($f.ns)/$($f.name)] = Registered" -ForegroundColor Green
    }
}
# Re-register any provider whose feature just changed so it takes effect.
foreach ($ns in ($featureChanged | Select-Object -Unique)) {
    Write-Host "  Re-registering $ns to propagate new feature(s)..." -ForegroundColor Cyan
    az provider register --namespace $ns | Out-Null
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation "Re-registering provider $ns after its feature changed"
}

Write-Host "All required providers and features are registered." -ForegroundColor Green
exit 0
