#Requires -Version 7.0
# Turns on the two monitoring add-ons the challenges depend on: Container Insights (pod state) and
# managed Prometheus (CPU time series). They only need the AKS cluster, so 01-deploy-infra.ps1 starts
# this as soon as the cluster exists, while the database is still being created.
# Safe to rerun: an add-on that is already on is left alone, and one wired to a different workspace is never redirected.
param(
    [Parameter(Mandatory)][string]$ResourceGroup,
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$AksName,
    [string]$LogAnalyticsId = '',
    [string]$AzureMonitorWorkspaceId = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

if (-not $LogAnalyticsId -or -not $AzureMonitorWorkspaceId) {
    $found = Invoke-AetherionAzJson -Arguments @('resource', 'list', '--resource-group', $ResourceGroup, '--subscription', $SubscriptionId,
        '--query', "[?type=='Microsoft.OperationalInsights/workspaces' || type=='Microsoft.Monitor/accounts'].{t:type,id:id}") -Operation 'Finding the monitoring workspaces of this environment'
    if (-not $LogAnalyticsId) { $LogAnalyticsId = @($found | Where-Object { $_.t -eq 'Microsoft.OperationalInsights/workspaces' } | Select-Object -First 1 -ExpandProperty id) }
    if (-not $AzureMonitorWorkspaceId) { $AzureMonitorWorkspaceId = @($found | Where-Object { $_.t -eq 'Microsoft.Monitor/accounts' } | Select-Object -First 1 -ExpandProperty id) }
}
if (-not $LogAnalyticsId -or -not $AzureMonitorWorkspaceId) { throw 'The environment monitoring workspaces were not found, so the AKS monitoring add-ons cannot be wired.' }

# The cluster accepts one change at a time. After an interrupted run it may still be finishing the previous one,
# so wait for it rather than failing on "another operation is in progress".
function Wait-AksIdle {
    $deadline = (Get-Date).AddMinutes(25)
    while ($true) {
        $cluster = az aks show --resource-group $ResourceGroup --name $AksName --subscription $SubscriptionId --query provisioningState --output tsv --only-show-errors
        if ($LASTEXITCODE -eq 0 -and "$cluster".Trim() -notin 'Creating', 'Updating', 'Upgrading', 'Scaling') { return }
        if ((Get-Date) -gt $deadline) { throw 'The AKS cluster is still busy with an earlier change after 25 minutes. Run the same command again later.' }
        Write-Host "  The cluster is still finishing an earlier change ($("$cluster".Trim())); waiting..." -ForegroundColor DarkYellow
        Start-Sleep -Seconds 15
    }
}

foreach ($addon in 'Container Insights', 'managed Prometheus') {
    Wait-AksIdle
    if ($addon -eq 'Container Insights') {
        $monitoring = Invoke-AetherionAzJson -Arguments @('aks', 'show', '--resource-group', $ResourceGroup,
            '--name', $AksName, '--subscription', $SubscriptionId) -Operation 'Reading required Container Insights configuration'
        if ($monitoring.addonProfiles.omsagent.enabled -eq $true) {
            if ($monitoring.addonProfiles.omsagent.config.logAnalyticsWorkspaceResourceID -ne $LogAnalyticsId) {
                throw 'Container Insights is already enabled with a different or missing Log Analytics workspace. Refusing to disable or redirect existing monitoring during retry.'
            }
            Write-Host 'Container Insights is already enabled for this environment workspace.' -ForegroundColor Green
            continue
        }
    }
    Write-Host "Enabling required $addon..." -ForegroundColor Cyan
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        if ($addon -eq 'Container Insights') {
            az aks enable-addons --resource-group $ResourceGroup --name $AksName --subscription $SubscriptionId `
                --addons monitoring --workspace-resource-id $LogAnalyticsId --only-show-errors | Out-Null
        } else {
            az aks update --resource-group $ResourceGroup --name $AksName --subscription $SubscriptionId `
                --enable-azure-monitor-metrics --azure-monitor-workspace-resource-id $AzureMonitorWorkspaceId --only-show-errors | Out-Null
        }
        if ($LASTEXITCODE -eq 0) { break }
        if ($attempt -lt 3) { Start-Sleep -Seconds 30 }
    }
    Assert-AetherionCommand $LASTEXITCODE "Enabling required $addon; rerun the same provisioning command"
}
Write-Host 'Required monitoring is enabled.' -ForegroundColor Green
