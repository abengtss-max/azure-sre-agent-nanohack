#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$SubscriptionId,
    [string]$ResourceGroup = 'rg-aetherion',
    [string]$Location = 'swedencentral',
    [ValidateRange(1, 5)][int]$AksNodeCount = 2,
    [string]$AksNodeVmSize = 'Standard_D4s_v5',
    [string]$PgSkuName = 'Standard_D2ds_v5',
    [ValidateSet('Burstable', 'GeneralPurpose')][string]$PgSkuTier = 'GeneralPurpose'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'preflight-lib.ps1')
$result = Invoke-AetherionPreflight @PSBoundParameters
if (-not $result.Pass) { throw 'Preflight failed. Resolve the red checks before provisioning.' }
