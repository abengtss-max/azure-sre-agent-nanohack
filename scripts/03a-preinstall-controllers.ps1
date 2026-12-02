#Requires -Version 7.0
# Aetherion AirOps - pre-install the HTTPS controllers (Envoy Gateway and cert-manager).
#
# They only need the AKS cluster, which is ready minutes before the database, so 01-deploy-infra.ps1
# starts this while the rest of the infrastructure is still being created. It is purely a head start:
# 03b-setup-https.ps1 still runs the same idempotent installs, which are then no-ops, and it keeps
# the versions an existing environment already runs. This script never writes the state file.
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$AksName,
    # Keep these identical to the defaults in 03b-setup-https.ps1 (a test enforces it).
    [string]$EnvoyVersion = "v1.10.0",
    [string]$CertManagerVersion = "v1.21.3"
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

# The same environment-specific kubeconfig and context that Connect-AetherionCluster uses.
$path = Join-Path $PSScriptRoot ".kubeconfig.aetherion-$SubscriptionId.yaml"
$context = "$AksName-$SubscriptionId"
az aks get-credentials --resource-group $ResourceGroup --name $AksName --subscription $SubscriptionId `
    --file $path --context $context --overwrite-existing --only-show-errors | Out-Null
Assert-AetherionCommand $LASTEXITCODE 'Getting AKS credentials for the controller head start'

$helmVersion = (helm version --template '{{.Version}}') -join "`n"
Assert-AetherionCommand $LASTEXITCODE 'Reading the Helm version'
$helmUpgradeArguments = @()
if ($helmVersion.Trim() -match '^v?4\.') { $helmUpgradeArguments = @('--server-side=false') }

# An environment that already runs a release keeps its version: 03b-setup-https.ps1 decides that.
function Test-Release([string]$Release, [string]$Namespace) {
    $releases = helm list --kubeconfig $path --namespace $Namespace --filter "^$Release$" --output json
    Assert-AetherionCommand $LASTEXITCODE "Reading the existing '$Release' release"
    return [bool](($releases -join "`n" | ConvertFrom-Json) | Select-Object -First 1)
}

if (-not (Test-Release 'eg' 'envoy-gateway-system')) {
    Write-Host "Installing Envoy Gateway ($EnvoyVersion) ahead of time..." -ForegroundColor Cyan
    helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm --version $EnvoyVersion --kubeconfig $path `
        --namespace envoy-gateway-system --create-namespace --wait --timeout 8m @helmUpgradeArguments
    Assert-AetherionCommand $LASTEXITCODE 'Installing Envoy Gateway ahead of time'
    kubectl --kubeconfig $path rollout status deployment/envoy-gateway -n envoy-gateway-system --timeout=180s
    Assert-AetherionCommand $LASTEXITCODE 'Waiting for Envoy Gateway'
}
if (-not (Test-Release 'cert-manager' 'cert-manager')) {
    Write-Host "Installing cert-manager ($CertManagerVersion) ahead of time..." -ForegroundColor Cyan
    helm repo add jetstack https://charts.jetstack.io --force-update | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Configuring the cert-manager chart repository'
    helm repo update jetstack | Out-Null
    Assert-AetherionCommand $LASTEXITCODE 'Refreshing the cert-manager chart repository'
    $gatewaySetting = if ([version]$CertManagerVersion.TrimStart('v') -ge [version]'1.21.0') { 'config.gatewayAPI.enabled=true' } else { 'config.enableGatewayAPI=true' }
    helm upgrade --install cert-manager jetstack/cert-manager --kubeconfig $path `
        --namespace cert-manager --create-namespace --version $CertManagerVersion `
        --set crds.enabled=true `
        --set config.apiVersion="controller.config.cert-manager.io/v1alpha1" `
        --set config.kind="ControllerConfiguration" `
        --set $gatewaySetting `
        --wait --timeout 8m @helmUpgradeArguments
    Assert-AetherionCommand $LASTEXITCODE 'Installing cert-manager ahead of time'
}
Write-Host 'HTTPS controllers are ready.' -ForegroundColor Green
