#Requires -Version 7.0
# Aetherion AirOps - enable HTTPS on the gateway domain.
#
# Modern, non-nginx TLS: cert-manager + Let's Encrypt + Envoy Gateway (Gateway API).
#   - Envoy Gateway terminates TLS at a public LoadBalancer that carries the
#     sreagenthack-<random> DNS label -> <label>.<region>.cloudapp.azure.com
#   - cert-manager auto-issues (and auto-renews) a Let's Encrypt certificate for
#     that hostname via an HTTP-01 challenge solved through the same Gateway.
#   - An HTTPRoute forwards traffic to the existing in-cluster `gateway` service.
#
# ingress-nginx is being retired, so this uses the CNCF Gateway API instead.

param(
    [string]$AcmeEmail = "sre-microhack@aetherion-airops.com",
    [switch]$Staging,          # use Let's Encrypt staging (untrusted) to avoid rate limits while testing
    [string]$EnvoyVersion = "v1.10.0",
    [string]$CertManagerVersion = "v1.21.3"
)

$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
. (Join-Path $here 'environment-lib.ps1')
$envFile = Join-Path $here ".env.aetherion.json"
if (-not (Test-Path $envFile)) { throw "State file not found. Run 03-deploy-app.ps1 first." }
$state = Read-AetherionState
Connect-AetherionCluster $state
$ns = "aetherion"
$region = $state.location

foreach ($tool in @("kubectl", "helm")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required tool '$tool' is not installed or not on PATH. Install it and retry."
    }
}

$helmVersion = helm version --template '{{.Version}}'
Assert-AetherionCommand $LASTEXITCODE 'Reading the Helm version'
$helmVersionMatch = [regex]::Match(($helmVersion -join "`n").Trim(), '^v?(?<Major>3|4)\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$')
if (-not $helmVersionMatch.Success) { throw "Unsupported or unrecognized Helm version '$helmVersion'. Use Helm 3 or 4." }
$helmUpgradeArguments = @()
if ($helmVersionMatch.Groups['Major'].Value -eq '4') {
    # AKS owns webhook namespace selectors; retain Helm 3's client-side merge behavior.
    $helmUpgradeArguments = @('--server-side=false')
}

if (-not $state.gatewayFqdn -and -not $state.dnsLabel) {
    $routeDefinition = kubectl get crd httproutes.gateway.networking.k8s.io --ignore-not-found -o name
    Assert-AetherionCommand $LASTEXITCODE 'Checking the Gateway API HTTPRoute definition'
    if ($routeDefinition) {
        $route = kubectl get httproute gateway-route -n $ns --ignore-not-found -o json
        Assert-AetherionCommand $LASTEXITCODE 'Reading an existing HTTPS route before retry'
        if ($route) { $state | Add-Member -NotePropertyName gatewayFqdn -NotePropertyValue (($route -join "`n" | ConvertFrom-Json).spec.hostnames[0]) -Force }
    }
}
$script:installedReleases = @{}
foreach ($component in @(@{ Parameter = 'EnvoyVersion'; Release = 'eg'; Namespace = 'envoy-gateway-system' },
    @{ Parameter = 'CertManagerVersion'; Release = 'cert-manager'; Namespace = 'cert-manager' })) {
    if ($PSBoundParameters.ContainsKey($component.Parameter)) { continue }
    if ($state.($component.Parameter)) { Set-Variable -Name $component.Parameter -Value $state.($component.Parameter); continue }
    $releases = helm list --namespace $component.Namespace --filter "^$($component.Release)$" --output json
    Assert-AetherionCommand $LASTEXITCODE "Reading the existing '$($component.Release)' chart version"
    $installed = ($releases -join "`n" | ConvertFrom-Json) | Select-Object -First 1
    $script:installedReleases[$component.Release] = $installed
    if ($installed.chart -match '-v?(\d+\.\d+\.\d+)$') {
        $previousVersion = (Get-Variable -Name $component.Parameter).Value
        Set-Variable -Name $component.Parameter -Value "v$($Matches[1])"
        # The version 03a-preinstall-controllers.ps1 installed ahead of time is the default, not a retry.
        if ($previousVersion -ne "v$($Matches[1])") { Write-Warning "Retaining existing $($component.Release) $($Matches[1]) on retry. Component upgrades require a separately tested version." }
    }
}
$dnsLabel = Get-AetherionDnsLabel $state
$fqdn = "$dnsLabel.$region.cloudapp.azure.com"
$state | Add-Member -NotePropertyName dnsLabel -NotePropertyValue $dnsLabel -Force
$state | Add-Member -NotePropertyName gatewayFqdn -NotePropertyValue $fqdn -Force
$state | Add-Member -NotePropertyName envoyVersion -NotePropertyValue $EnvoyVersion -Force
$state | Add-Member -NotePropertyName certManagerVersion -NotePropertyValue $CertManagerVersion -Force
$state | Add-Member -NotePropertyName httpsReady -NotePropertyValue $false -Force
Save-AetherionState $state
$acmeServer = if ($Staging) {
    "https://acme-staging-v02.api.letsencrypt.org/directory"
} else {
    "https://acme-v02.api.letsencrypt.org/directory"
}
Write-Host "HTTPS host : $fqdn" -ForegroundColor Gray
Write-Host "ACME server: $acmeServer" -ForegroundColor Gray

# --- Install Envoy Gateway first (it installs the Gateway API CRDs) ----------
# cert-manager with Gateway API support won't start unless the Gateway API CRDs
# already exist, so Envoy Gateway must be installed before cert-manager.
# A release that is already deployed at exactly this chart version is left alone: upgrading it again only re-rolls it (about 45 s each).
function Test-ReleaseCurrent($Release, $ChartName, $Version) {
    $found = $script:installedReleases[$Release]
    return [bool]($found -and $found.status -eq 'deployed' -and $found.chart -eq "$ChartName-$Version")
}
if (Test-ReleaseCurrent 'eg' 'gateway-helm' $EnvoyVersion) { Write-Host "Envoy Gateway ($EnvoyVersion) is already installed." -ForegroundColor Green }
else {
Write-Host "Installing Envoy Gateway ($EnvoyVersion)..." -ForegroundColor Cyan
helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm `
    --version $EnvoyVersion `
    --namespace envoy-gateway-system --create-namespace `
    --wait --timeout 8m @helmUpgradeArguments
if ($LASTEXITCODE -ne 0) { throw "Envoy Gateway install failed." }
kubectl rollout status deployment/envoy-gateway -n envoy-gateway-system --timeout=180s
Assert-AetherionCommand $LASTEXITCODE 'Waiting for Envoy Gateway'
}

# --- Install cert-manager (with Gateway API support) -------------------------
if (Test-ReleaseCurrent 'cert-manager' 'cert-manager' $CertManagerVersion) { Write-Host "cert-manager ($CertManagerVersion) is already installed." -ForegroundColor Green }
else {
Write-Host "Installing cert-manager ($CertManagerVersion)..." -ForegroundColor Cyan
helm repo add jetstack https://charts.jetstack.io --force-update | Out-Null
Assert-AetherionCommand $LASTEXITCODE 'Configuring the cert-manager chart repository'
helm repo update jetstack | Out-Null
Assert-AetherionCommand $LASTEXITCODE 'Refreshing the cert-manager chart repository'
$gatewaySetting = if ([version]$CertManagerVersion.TrimStart('v') -ge [version]'1.21.0') { 'config.gatewayAPI.enabled=true' } else { 'config.enableGatewayAPI=true' }
helm upgrade --install cert-manager jetstack/cert-manager `
    --namespace cert-manager --create-namespace `
    --version $CertManagerVersion `
    --set crds.enabled=true `
    --set config.apiVersion="controller.config.cert-manager.io/v1alpha1" `
    --set config.kind="ControllerConfiguration" `
    --set $gatewaySetting `
    --wait --timeout 8m @helmUpgradeArguments
if ($LASTEXITCODE -ne 0) { throw "cert-manager install failed." }
}

# --- Apply Gateway API + cert-manager resources ------------------------------
Write-Host "Configuring Gateway, issuer and route..." -ForegroundColor Cyan
$yaml = @"
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: eg
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: aetherion-gw
  namespace: $ns
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
spec:
  gatewayClassName: eg
  infrastructure:
    annotations:
      service.beta.kubernetes.io/azure-dns-label-name: $dnsLabel
  listeners:
    - name: http
      protocol: HTTP
      port: 80
      allowedRoutes:
        namespaces:
          from: Same
    - name: https
      protocol: HTTPS
      port: 443
      hostname: "$fqdn"
      tls:
        mode: Terminate
        certificateRefs:
          - kind: Secret
            name: aetherion-tls
      allowedRoutes:
        namespaces:
          from: Same
---
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt
spec:
  acme:
    server: $acmeServer
    email: $AcmeEmail
    privateKeySecretRef:
      name: letsencrypt-account-key
    solvers:
      - http01:
          gatewayHTTPRoute:
            parentRefs:
              - name: aetherion-gw
                namespace: $ns
                kind: Gateway
                group: gateway.networking.k8s.io
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: gateway-route
  namespace: $ns
spec:
  parentRefs:
    - name: aetherion-gw
  hostnames:
    - "$fqdn"
  rules:
    - backendRefs:
        - name: gateway
          port: 80
"@
$tmp = New-AetherionTemporaryPath -Prefix 'aetherion-https' -Extension '.yaml'
try {
    $yaml | Set-Content -LiteralPath $tmp -Encoding UTF8
    kubectl apply -f $tmp
    Assert-AetherionCommand $LASTEXITCODE 'Applying HTTPS resources'
}
finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }

# --- Wait for the Gateway public IP so the DNS label resolves ----------------
Write-Host "Waiting for Gateway public IP + DNS label..." -ForegroundColor Cyan
$gwIp = ""
for ($i = 0; $i -lt 30; $i++) {
    $gwIp = kubectl get gateway aetherion-gw -n $ns -o jsonpath='{.status.addresses[0].value}'
    Assert-AetherionCommand $LASTEXITCODE 'Reading the HTTPS Gateway address'
    if (-not [string]::IsNullOrWhiteSpace($gwIp)) { break }
    Start-Sleep -Seconds 10
}
if ([string]::IsNullOrWhiteSpace($gwIp)) { throw "Gateway public IP not assigned in time." }
Write-Host "Gateway public IP: $gwIp" -ForegroundColor Green

# --- Wait for the Let's Encrypt certificate to be issued ---------------------
Write-Host "Waiting for Let's Encrypt certificate (this can take a couple of minutes)..." -ForegroundColor Cyan
$certificateExists = $false
for ($i = 0; $i -lt 40; $i++) {
    $certificate = kubectl get certificate aetherion-tls -n $ns --ignore-not-found -o name
    Assert-AetherionCommand $LASTEXITCODE 'Waiting for certificate creation'
    if ($certificate) { $certificateExists = $true; break }
    Start-Sleep -Seconds 15
}
if (-not $certificateExists) {
    Write-Host "Certificate not issued yet. Inspect with:" -ForegroundColor Yellow
    Write-Host "  kubectl describe certificate -n $ns" -ForegroundColor Yellow
    Write-Host "  kubectl describe challenge -n $ns" -ForegroundColor Yellow
    throw "Certificate was not issued in time."
}
Write-Host "Certificate issued." -ForegroundColor Green
kubectl wait --for=condition=Ready certificate/aetherion-tls -n $ns --timeout=600s
Assert-AetherionCommand $LASTEXITCODE 'Waiting for a ready HTTPS certificate'
for ($attempt = 1; $attempt -le 12; $attempt++) {
    try {
        $response = Invoke-WebRequest -Uri "https://$fqdn/api/status" -TimeoutSec 15 `
            -SkipHttpErrorCheck -SkipCertificateCheck:$Staging
        if ($response.StatusCode -eq 200) { break }
        $httpsFailure = "HTTP $($response.StatusCode)"
    }
    catch [System.Net.Http.HttpRequestException], [System.Threading.Tasks.TaskCanceledException], [System.TimeoutException] {
        # A listener that is not up yet either refuses the connection or times out; both are "not ready yet", not a failure.
        $httpsFailure = $_.Exception.Message
    }
    if ($attempt -eq 12) { throw "HTTPS endpoint did not become ready after $attempt attempts. Last error: $httpsFailure" }
    Write-Warning "HTTPS listener is not ready (attempt $attempt/12): $httpsFailure. Retrying in 5 seconds."
    Start-Sleep -Seconds 5
}

# --- Persist + report ---------------------------------------------------------
$httpsUrl = "https://$fqdn/"
$state | Add-Member -NotePropertyName dnsLabel -NotePropertyValue $dnsLabel -Force
$state | Add-Member -NotePropertyName gatewayFqdn -NotePropertyValue $fqdn -Force
$state | Add-Member -NotePropertyName httpsUrl -NotePropertyValue $httpsUrl -Force
$state | Add-Member -NotePropertyName httpsGatewayIp -NotePropertyValue $gwIp -Force
$state | Add-Member -NotePropertyName httpsReady -NotePropertyValue (-not $Staging) -Force
Save-AetherionState $state

if ($Staging) { Write-Warning 'HTTPS uses an untrusted staging certificate. This is a test endpoint, not attendee-ready.' }
else { Write-Host 'HTTPS is live with a trusted certificate.' -ForegroundColor Green }
Write-Host "  Operations Center (HTTPS): $httpsUrl" -ForegroundColor Gray
Write-Host "  Public IP:          $gwIp" -ForegroundColor Gray
exit 0
