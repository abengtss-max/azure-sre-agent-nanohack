#Requires -Version 7.0
. (Join-Path $PSScriptRoot 'environment-lib.ps1')

function ConvertTo-AetherionDashboard {
    param(
        [Parameter(Mandatory)][pscustomobject]$State,
        [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]{1,40}$')][string]$DataSourceUid,
        [Parameter(Mandatory)][string]$TenantId
    )
    $template = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'grafana\aetherion-overview.json') -Raw
    $values = @{
        __DS_UID__ = $DataSourceUid; __SUB_ID__ = (Get-AetherionStateSubscriptionId $State)
        __RG__ = $State.resourceGroup; __AKS__ = $State.aksName; __APPI__ = $State.appInsightsName
        __PG__ = $State.pgServerName; __APIM__ = $State.apimName; __LAW_ID__ = $State.logAnalyticsId; __TENANT__ = $TenantId
    }
    foreach ($entry in $values.GetEnumerator()) {
        if ([string]::IsNullOrWhiteSpace($entry.Value)) { throw "Cannot render the Grafana dashboard: '$($entry.Key)' has no environment value." }
        $escaped = ConvertTo-Json -InputObject ([string]$entry.Value) -Compress
        $template = $template.Replace($entry.Key, $escaped.Substring(1, $escaped.Length - 2))
    }
    if ($template -match '__[A-Z_]+__') { throw 'The Grafana dashboard contains unresolved environment placeholders.' }
    $dashboard = $template | ConvertFrom-Json
    $dataPanels = @($dashboard.panels | Where-Object { $_.type -notin 'row', 'text' })
    if ($dataPanels.Count -ne 13) { throw "Expected all 13 data panels in the Grafana dashboard, found $($dataPanels.Count)." }
    foreach ($panel in $dataPanels) {
        if ($panel.datasource.type -ne 'grafana-azure-monitor-datasource' -or $panel.datasource.uid -ne $DataSourceUid) {
            throw "Panel '$($panel.title)' is not bound to the expected Azure Monitor datasource."
        }
        foreach ($target in $panel.targets) {
            if ($target.datasource.uid -ne $DataSourceUid) { throw "Panel '$($panel.title)' contains a target with the wrong datasource." }
        }
    }
    return $dashboard
}
