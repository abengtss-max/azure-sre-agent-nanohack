# Aetherion AirOps - set an APIM product policy via the ARM REST API.
#
# The base Azure CLI has no 'az apim product policy' command (only product
# create/list/show/update), so inject-failure.ps1 and reset-environment.ps1
# set the product policy by PUTting it directly to ARM. Returns $true on success.
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
function Set-AetherionApimProductPolicy {
    param(
        [Parameter(Mandatory)][string]$ResourceGroup,
        [Parameter(Mandatory)][string]$ApimName,
        [Parameter(Mandatory)][string]$PolicyXml,
        [string]$ProductId = 'aetherion-ops',
        [string]$SubscriptionId = ''
    )
    $state = Read-AetherionState
    Assert-AetherionSubscription $state
    $expected = Get-AetherionStateSubscriptionId $state
    if ($SubscriptionId -and $SubscriptionId -ne $expected) { throw 'APIM policy target is in another subscription.' }
    if ($ResourceGroup -ne $state.resourceGroup -or $ApimName -ne $state.apimName) { throw 'APIM policy target does not match this environment.' }
    $SubscriptionId = $expected
    $body = @{ properties = @{ format = 'xml'; value = $PolicyXml } } | ConvertTo-Json -Compress
    $tmp = New-AetherionTemporaryPath -Prefix 'apim-policy'
    $url = "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.ApiManagement/service/$ApimName/products/$ProductId/policies/policy?api-version=2022-08-01"
    # ARM returns the policy as XML with a BOM. Without --output-file the CLI tries to
    # decode it as JSON, exits non-zero, and a successful write looks like a failure.
    $respFile = New-AetherionTemporaryPath -Prefix 'apim-policy-response'
    try {
        [IO.File]::WriteAllText($tmp, $body, [Text.UTF8Encoding]::new($false))
        az rest --method put --url $url --body "@$tmp" --headers 'Content-Type=application/json' --output-file $respFile --only-show-errors | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Warning 'APIM policy write failed. Check the command error and the scoped role assignment.'; return $false }
        return $true
    }
    finally {
        foreach ($path in $respFile, $tmp) { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force } }
    }
}
