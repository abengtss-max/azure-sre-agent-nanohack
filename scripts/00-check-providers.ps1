#Requires -Version 7.0
# Aetherion AirOps - resource provider preflight
# Registers every Azure resource provider the environment needs BEFORE deployment
# so the Bicep deployment never fails halfway on an unregistered provider.
# Every missing provider is registered at once and polled with one call, instead of one after another.

param(
    [string]$SubscriptionId = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
. (Join-Path $PSScriptRoot 'resilience-lib.ps1')

if ($SubscriptionId -ne "") {
    Write-Host "Setting subscription to $SubscriptionId" -ForegroundColor Cyan
    az account set --subscription $SubscriptionId
    Assert-AetherionCommand -ExitCode $LASTEXITCODE -Operation 'Selecting the subscription for provider registration'
}
$account = Invoke-AetherionAzJson -Arguments @('account', 'show') -Operation 'Reading the selected subscription'

Write-Host "Checking $($script:AetherionProviders.Count) resource providers..." -ForegroundColor Cyan
$plan = Start-AetherionProviderRegistration -SubscriptionId $account.id
$waited = Wait-AetherionProviderRegistration -Plan $plan
Write-Host "All required providers and features are registered (waited $waited s)." -ForegroundColor Green
exit 0
