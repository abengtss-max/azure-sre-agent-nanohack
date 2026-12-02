#Requires -Version 7.0
# Applies the PostgreSQL Query Store and wait-sampling settings the challenges rely on as evidence
# (which query is slow, and what it waits for). The server takes settings one at a time, so putting them in the
# infrastructure template put about 2.5 minutes on the critical path. 01-deploy-infra.ps1 starts this right
# after the deployment and provision-environment.ps1 joins it before validation.
# Safe to rerun: a setting that already has the value is left alone.
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [Parameter(Mandatory)][string]$SubscriptionId,
    [string]$ServerName = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

if (-not $ServerName) {
    $servers = Invoke-AetherionAzJson -Arguments @('postgres', 'flexible-server', 'list', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
        '--query', '[].name') -Operation 'Finding the environment PostgreSQL server'
    $ServerName = @($servers) | Select-Object -First 1
}
if (-not $ServerName) { throw 'The environment PostgreSQL server was not found, so its Query Store settings cannot be applied.' }

# Settings are only accepted when the server is ready.
$deadline = (Get-Date).AddMinutes(20)
while ($true) {
    $serverState = az postgres flexible-server show --resource-group $ResourceGroup --name $ServerName --subscription $SubscriptionId --query state --output tsv --only-show-errors
    if ($LASTEXITCODE -eq 0 -and "$serverState".Trim() -eq 'Ready') { break }
    if ((Get-Date) -gt $deadline) { throw "PostgreSQL server '$ServerName' was not ready within 20 minutes." }
    Start-Sleep -Seconds 10
}

foreach ($setting in @(@{ Name = 'pg_qs.query_capture_mode'; Value = 'TOP' }, @{ Name = 'pgms_wait_sampling.query_capture_mode'; Value = 'ALL' })) {
    $current = az postgres flexible-server parameter show --resource-group $ResourceGroup --server-name $ServerName --name $setting.Name --subscription $SubscriptionId --query value --output tsv --only-show-errors
    if ($LASTEXITCODE -eq 0 -and "$current".Trim() -eq $setting.Value) { Write-Host "  $($setting.Name) is already $($setting.Value)." -ForegroundColor Gray; continue }
    Write-Host "Setting $($setting.Name) = $($setting.Value)..." -ForegroundColor Cyan
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        az postgres flexible-server parameter set --resource-group $ResourceGroup --server-name $ServerName --name $setting.Name --value $setting.Value `
            --subscription $SubscriptionId --only-show-errors | Out-Null
        if ($LASTEXITCODE -eq 0) { break }
        if ($attempt -lt 4) { Start-Sleep -Seconds (15 * $attempt) }
    }
    Assert-AetherionCommand $LASTEXITCODE "Setting $($setting.Name)"
}
Write-Host 'PostgreSQL Query Store settings are in place.' -ForegroundColor Green
