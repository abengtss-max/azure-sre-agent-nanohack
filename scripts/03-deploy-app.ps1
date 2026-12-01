#Requires -Version 7.0
# Aetherion AirOps - deploy the application to AKS and wire up APIM + k6
# Fetches secrets, creates the k8s secret, deploys manifests, waits for the
# gateway public IP, points APIM at it, and starts the k6 load generator.

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'environment-lib.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $PSScriptRoot ".env.aetherion.json"
$state = Read-AetherionState
Assert-AetherionSubscription $state
$subId = Get-AetherionStateSubscriptionId $state
$applicationImage = Get-ExpectedAetherionApplicationImage $state
$redisImage = Get-AetherionSupportingImage $state 'redisImage'
$rg = $state.resourceGroup
$ns = "aetherion"

Write-Host "Getting AKS credentials..." -ForegroundColor Cyan
Connect-AetherionCluster $state -RefreshCredentials

Write-Host "Fetching connection secrets..." -ForegroundColor Cyan
$appiConn = az resource show --resource-group $rg --name $state.appInsightsName `
    --resource-type "Microsoft.Insights/components" --query "properties.ConnectionString" --subscription $subId -o tsv --only-show-errors
Assert-AetherionCommand $LASTEXITCODE 'Reading the Application Insights connection string'
if (-not $appiConn) { throw 'Application Insights returned no connection string.' }

Write-Host "Creating namespace and secret..." -ForegroundColor Cyan
$namespaceYaml = kubectl create namespace $ns --dry-run=client -o yaml
Assert-AetherionCommand $LASTEXITCODE 'Rendering the namespace'
$namespaceYaml | kubectl apply -f -
Assert-AetherionCommand $LASTEXITCODE 'Applying the namespace'

$secretYaml = kubectl create secret generic aetherion-secrets -n $ns `
    --from-literal=PGHOST=$($state.pgFqdn) `
    --from-literal=PGUSER=$($state.pgAdminLogin) `
    --from-literal=PGPASSWORD=$($state.pgAdminPassword) `
    --from-literal=REDIS_HOST=redis `
    --from-literal=REDIS_PASSWORD="" `
    --from-literal=APPLICATIONINSIGHTS_CONNECTION_STRING=$appiConn `
    --dry-run=client -o yaml
Assert-AetherionCommand $LASTEXITCODE 'Rendering the application secret'
$secretYaml | kubectl apply -f -
Assert-AetherionCommand $LASTEXITCODE 'Applying the application secret'

Write-Host "Applying application manifests..." -ForegroundColor Cyan
$manifest = Get-Content (Join-Path $repoRoot 'k8s\aetherion-airops.yaml') -Raw
$manifest = $manifest.Replace('REPLACE_APPLICATION_IMAGE', $applicationImage).Replace('REPLACE_REDIS_IMAGE', $redisImage)
$tmp = New-AetherionTemporaryPath -Prefix 'aetherion-app' -Extension '.yaml'
try {
    $manifest | Set-Content -LiteralPath $tmp -Encoding utf8
    kubectl apply -f $tmp
    Assert-AetherionCommand $LASTEXITCODE 'Applying the application manifests'
}
finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }

# The image tag is :latest, so a rebuild leaves the pod spec identical and nothing
# restarts - the cluster would quietly keep serving the previous build. Force a
# fresh pull for the application workloads (redis is a stock image, leave it).
$deployments = @('gateway', 'flight-ops', 'crew-scheduling', 'booking', 'baggage', 'telemetry-ingest')
if ($applicationImage -notmatch '@sha256:[a-fA-F0-9]{64}$') {
    Write-Host 'Refreshing explicitly attached legacy tag-based workloads...' -ForegroundColor Cyan
    foreach ($d in $deployments) {
        kubectl rollout restart deploy/$d -n $ns | Out-Null
        Assert-AetherionCommand $LASTEXITCODE "Refreshing legacy deployment '$d'"
    }
}

Write-Host "Waiting for deployments to become available..." -ForegroundColor Cyan
foreach ($d in $deployments) {
    kubectl rollout status deploy/$d -n $ns --timeout=300s
    Assert-AetherionCommand $LASTEXITCODE "Waiting for deployment '$d'"
}

# Schema migrations ship with the deployment, not with the application start-up,
# so a pod restart never silently rebuilds a missing index.
Write-Host "Applying database migrations..." -ForegroundColor Cyan
. (Join-Path $PSScriptRoot 'lib-dbjob.ps1')
if (Invoke-AetherionDbSql -State $state -Sql 'CREATE INDEX IF NOT EXISTS idx_crew_roster_duty ON crew_roster (assigned, flight_no, crew_member);' -Name 'migrate-crew-index') {
    Write-Host "  crew roster duty index in place" -ForegroundColor Gray
}
else {
    throw 'The required crew roster migration failed. This environment is not ready; rerun provisioning after resolving the job error.'
}

Write-Host "Waiting for gateway public IP..." -ForegroundColor Cyan
$gwIp = ""
for ($i = 0; $i -lt 60; $i++) {
    $gwIp = kubectl get svc gateway -n $ns -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading the gateway service IP'
    if (-not [string]::IsNullOrWhiteSpace($gwIp)) { break }
    Start-Sleep -Seconds 10
}
if ([string]::IsNullOrWhiteSpace($gwIp)) { throw "Gateway public IP not assigned in time." }
Write-Host "Gateway public IP: $gwIp" -ForegroundColor Green

Write-Host "Pointing APIM at the gateway..." -ForegroundColor Cyan
az apim api update --resource-group $rg --service-name $state.apimName `
    --api-id aetherion --set serviceUrl="http://$gwIp" --subscription $subId --only-show-errors | Out-Null
Assert-AetherionCommand $LASTEXITCODE 'Wiring the APIM backend'

Write-Host "Reading APIM subscription key..." -ForegroundColor Cyan
$secretUri = "https://management.azure.com/subscriptions/$subId/resourceGroups/$rg/providers/Microsoft.ApiManagement/service/$($state.apimName)/subscriptions/aetherion-ops-sub/listSecrets?api-version=2022-08-01"
$apiKey = az rest --method post --uri $secretUri --query primaryKey -o tsv --only-show-errors
Assert-AetherionCommand $LASTEXITCODE 'Reading the APIM subscription key'
if (-not $apiKey) { throw 'APIM returned no subscription key.' }

# Persist wiring for validation + fault scripts
$state | Add-Member -NotePropertyName gatewayIp -NotePropertyValue $gwIp -Force
$state | Add-Member -NotePropertyName apimSubscriptionKey -NotePropertyValue $apiKey -Force
$state | Add-Member -NotePropertyName applicationImage -NotePropertyValue $applicationImage -Force
$state | Add-Member -NotePropertyName redisImage -NotePropertyValue $redisImage -Force
Save-AetherionState $state

Write-Host "Starting k6 load generator on ACI (outside the monitored resource group)..." -ForegroundColor Cyan
& (Join-Path $PSScriptRoot "deploy-loadgen.ps1") -ResourceGroup $rg -Location $state.location -Mode normal
Assert-AetherionCommand $LASTEXITCODE 'Starting the required baseline load generator'

Write-Host "Application deployed and load started." -ForegroundColor Green
Write-Host "  Operations Center (direct): http://$gwIp/" -ForegroundColor Gray
Write-Host "  API via APIM:        $($state.apimGatewayUrl)/aetherion/api/status" -ForegroundColor Gray
Write-Host "  Grafana:             $($state.grafanaEndpoint)" -ForegroundColor Gray
exit 0
