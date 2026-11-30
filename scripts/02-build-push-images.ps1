#Requires -Version 7.0
# Aetherion AirOps - build and push the container image using ACR Tasks
# No local Docker required: 'az acr build' builds in Azure.

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $PSScriptRoot ".env.aetherion.json"

if (-not (Test-Path $envFile)) {
    throw "State file not found. Run 01-deploy-infra.ps1 first."
}
$state = Read-AetherionState
Assert-AetherionSubscription $state
$subscription = Get-AetherionStateSubscriptionId $state
if (-not $state.acrName -or -not $state.acrLoginServer) { throw 'No legacy ACR exists. Use the approved release, or explicitly provision with -BuildImage.' }

$image = "aetherion-airops:latest"
Write-Host "Building $image in ACR $($state.acrName)..." -ForegroundColor Cyan

az acr build `
    --registry $state.acrName `
    --subscription $subscription `
    --image $image `
    --file (Join-Path $repoRoot 'app\Dockerfile') `
    (Join-Path $repoRoot "app")

if ($LASTEXITCODE -ne 0) {
    throw "Image build failed."
}
Write-Host "Image pushed: $($state.acrLoginServer)/$image" -ForegroundColor Green
$digest = az acr repository show --name $state.acrName --image $image --subscription $subscription --query digest --only-show-errors -o tsv
Assert-AetherionCommand $LASTEXITCODE 'Resolving the built ACR image digest'
if ($digest -notmatch '^sha256:[a-fA-F0-9]{64}$') { throw 'ACR returned no immutable image digest.' }
$state | Add-Member -NotePropertyName applicationImage -NotePropertyValue "$($state.acrLoginServer)/aetherion-airops@$digest" -Force
Save-AetherionState $state
exit 0
