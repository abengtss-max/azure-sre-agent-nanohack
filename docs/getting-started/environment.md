# Set up your environment

**One attendee, one dedicated Azure subscription. You provision with one script.**
Your facilitator assigns the subscription, approves the region/release and owns cleanup.
The core session targets 3-4 hours; setup and optional extras are additional and will be timed in the pilot.

!!! info "Public review release"
    The published kit includes **1.0.0-rc.20261130.1** in `scripts/release-images.json`.
    It is approved for public review, not yet certified for event delivery.
    Final human acceptance remains pending; use your facilitator's approved kit for an event.

## 1. Install the tools

Use **PowerShell 7 (`pwsh`)**, not Windows PowerShell 5.1.
Install **Azure CLI, kubectl, Helm and Git**. Use kubectl within one minor version of the approved AKS server; the current candidate uses **1.35.9**. Helm is required for the retained HTTPS implementation; **Docker is not required** for the approved prebuilt-image path.
GitHub CLI is optional for C6 write-back verification.

On Windows:

```powershell
winget install --id Microsoft.PowerShell --exact
winget install --id Microsoft.AzureCLI --exact
winget install --id Helm.Helm --exact
winget install --id Git.Git --exact
```

Restart your terminal, enter `pwsh`, and confirm `$PSVersionTable.PSVersion`.
Install the matching kubectl client rather than an incompatible latest version:

```powershell
az aks install-cli --client-version v1.35.9
$env:PATH = "$HOME\.azure-kubectl;$HOME\.azure-kubelogin;$env:PATH"
kubectl version --client
```

The PATH line applies to this session; repeat it after restarting unless those directories are already on your user PATH.
On macOS/Linux, install the same tools with your package manager, keep kubectl within the supported minor-version range, and run the `.ps1` scripts in `pwsh`.

??? note "Optional tools container"
    The repository includes a dev-container configuration with Node.js 24, PowerShell, Azure CLI, kubectl **1.35.9**, Helm and GitHub CLI.
    Its actual startup, feature installation, post-create command and runtime tests have passed automated validation on Linux/AMD64.
    You still need a working container host; venue access and sign-in must be verified before the event.
    Local tool installation remains supported.

## 2. Keep the repositories separate

| Repository | Purpose |
|---|---|
| **NanoHack lab / approved script kit** | Provisioning, challenge commands and optional knowledge/extension files |
| **Your private app template copy** | Source grounding for the agent; optional C6 issue/PR destination |

Get the **facilitator-approved event kit**, including its digest-only `scripts/release-images.json`.
The public lab is also available here:

```powershell
git clone https://github.com/abengtss-max/azure-sre-agent-nanohack.git
Set-Location azure-sre-agent-nanohack
```

A clone without the approved release file is **not a ready event kit**. Do not invent an image or switch to an attendee image build to bypass that gate.

Create your app copy:

1. Open <https://github.com/abengtss-max/aetherion-airops-platform>.
2. **Use this template → Create a new repository**.
3. Choose your account, name it `aetherion-airops-platform`, and explicitly select **Private**.
4. Keep Issues enabled. **Do not fork** or connect the agent to the lab repository.

Code Access in C1 reads your copy through its connection. **No C6 write-back PAT is needed during setup**; create one only if doing the optional GitHub work.

## 3. Sign in to your assigned subscription

The facilitator must grant **Owner on your dedicated subscription before provisioning**: you need to create groups, register providers and assign the agent's roles.
This is your attendee access, not the agent's investigation scope.

```powershell
az login
az account show --subscription "<assigned-subscription-id>" --query "{id:id,name:name}" -o table
```

Confirm the exact GUID with your facilitator. Work only in that subscription and the app environment it contains.

## 4. Provision with one script

From the lab/kit root:

```powershell
.\scripts\provision-environment.ps1 -SubscriptionId "<assigned-subscription-id>"
```

The default groups are **`rg-aetherion`** and **`rg-aetherion-loadgen`**.
The script checks prerequisites, registers providers, deploys infrastructure/application, configures **trusted HTTPS** and the **Grafana telemetry dashboard**, then validates.
A failed stage is not readiness; `-SkipValidate` is explicitly unverified.
It does **not** create an SRE Agent Live Report: you create that yourself in Challenge 1, after connecting your agent.

For a read-only resource/capacity check first:

```powershell
.\scripts\provision-environment.ps1 -SubscriptionId "<assigned-subscription-id>" -PreflightOnly
```

This does not create resources, register providers or write environment state.
Quota/SKU listings do not guarantee allocation, portal eligibility or venue network access.

**While provisioning, read [Meet Aetherion](overview.md).**
After success, retain the printed **Ops Center HTTPS URL**, **Grafana dashboard URL**, app group and **actual alert name**.
New environments use `aetherion-major-incident`; attached older environments retain their real names.

!!! warning "Protect state and leave cleanup to your facilitator"
    Local state contains database credentials/APIM keys; never commit, paste or share it.
    The scripts isolate their kubeconfig and reject a different selected subscription.
    Attendees do not tear down or broaden the agent to subscription/node-group Reader access.

## If a stage fails

- Fix the printed error, then **rerun the same provisioning command**. Saved settings and names are reused; it does not create another suffixed environment.
- Missing access/providers/quota, blocked policy, unavailable regional capacity or registry access: involve the facilitator. Use only an approved alternate region/SKU.
- No local state but groups already exist: **do not overwrite credentials**. Recover explicitly:

    ```powershell
    .\scripts\attach-environment.ps1 -SubscriptionId "<assigned-subscription-id>" -ResourceGroup "rg-aetherion"
    .\scripts\04-validate.ps1
    ```

- HTTPS, Grafana dashboard import or telemetry validation failing: resolve it before C1, rather than treating HTTP fallback as setup success.

??? info "Architecture and deeper help"
    [Architecture](../reference/architecture.md) explains the independent Ops Center/API front doors.
    [Commands](../reference/commands.md) lists recovery entry points.
    [Troubleshooting](../reference/troubleshooting.md) covers common failures.

!!! success "Ready means validation passed"
    [Meet Aetherion →](overview.md){ .md-button .md-button--primary }
