#Requires -Version 7.0
param([string]$AgentName)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$state = Read-AetherionState
Assert-AetherionSubscription $state
$principal = Get-AetherionAgentActionPrincipal -State $state -AgentName $AgentName
Grant-AetherionAgentRole -State $state -PrincipalId $principal -Role 'Monitoring Contributor'
