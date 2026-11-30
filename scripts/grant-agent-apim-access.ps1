#Requires -Version 7.0
param([string]$AgentName, [switch]$IfPresent)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$state = Read-AetherionState
Assert-AetherionSubscription $state
$principal = Get-AetherionAgentActionPrincipal -State $state -AgentName $AgentName -IfPresent:$IfPresent
if ($principal) { Grant-AetherionAgentRole -State $state -PrincipalId $principal -Role 'API Management Service Contributor' }
