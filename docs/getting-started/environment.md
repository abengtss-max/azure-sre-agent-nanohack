# Set up

Your facilitator gives you your own Azure subscription. You run one script that builds everything in it.

## 1 · Install the tools

You need PowerShell 7, Azure CLI, kubectl, Helm, Git and a GitHub account. Choose how you’ll work:

=== "Windows"

    ```powershell
    winget install --id Microsoft.PowerShell --exact
    winget install --id Microsoft.AzureCLI --exact
    winget install --id Helm.Helm --exact
    winget install --id Git.Git --exact
    ```

    Restart your terminal and run `pwsh`. Then install the kubectl version that matches the cluster:

    ```powershell
    az aks install-cli --client-version v1.35.9
    $env:PATH = "$HOME\.azure-kubectl;$HOME\.azure-kubelogin;$env:PATH"
    kubectl version --client
    ```

=== "macOS or Linux"

    Install PowerShell 7, Azure CLI, Helm and Git with your package manager, then run `pwsh`. Then install kubectl (add `sudo` if `/usr/local/bin` isn’t writable):

    ```powershell
    az aks install-cli --client-version v1.35.9
    kubectl version --client
    ```

=== "GitHub Codespace"

    - First, in GitHub open **Settings** → **Codespaces** and raise the idle timeout to 240 minutes.
    - In the lab repository select **Code** → **Codespaces** → **Create codespace on main**. If asked, choose **Trust Folder & Continue**.
    - It opens in PowerShell: type `pwsh` if you see “command not found”. The lab is already open, so skip the `git clone` below.

=== "Dev container"

    You need a container host, such as Docker Desktop. Clone the lab (step 2), then reopen it in the container.

## 2 · Copy the app repository

The agent reads the app’s code from your own private copy.

1. Open the [aetherion-airops-platform](https://github.com/abengtss-max/aetherion-airops-platform) template on GitHub.
2. Select **Use this template** → **Create a new repository**.
3. Name it `aetherion-airops-platform` and select **Private** (the form may default to Public). If the name is taken, add your initials and use that name later.
4. Use a template copy, not a fork.

Then, on your own computer, get the lab:

```powershell
git clone https://github.com/abengtss-max/azure-sre-agent-nanohack.git
Set-Location azure-sre-agent-nanohack
```

## 3 · Sign in

Your facilitator makes you Owner of your subscription before you start.

```powershell
az login
az account set --subscription "<assigned-subscription-id>"
az account show --query "{subscriptionId:id, name:name}" -o table
```

If `az login` lists several subscriptions, press **Enter** to keep the default. The second command selects yours. Check that `subscriptionId` matches the ID your facilitator gave you.

## 4 · Run the setup script

```powershell
.\scripts\provision-environment.ps1 -SubscriptionId "<assigned-subscription-id>"
```

**What to expect:**

- About 15 minutes. A **Still working** line each minute is normal.
- It builds `rg-aetherion` (AKS, PostgreSQL, API Management, Managed Grafana, monitoring) and a load generator. Your subscription pays for them until your facilitator removes them.
- Success ends with **Ready for you to start the MicroHack**. A **[PENDING]** request-logs line is fine: [why](../reference/troubleshooting.md#setup).

While it runs, read [Meet Aetherion](overview.md). On your own computer, the first run also installs two Azure CLI extensions (about half a minute).

??? note "Check first (optional)"
    Add `-PreflightOnly` to the same command. It checks access and capacity without creating anything.

!!! warning "Keep your settings file private"
    `scripts/.env.aetherion.json` holds passwords and keys. Never share it or commit it.

!!! success "You're ready when"
    - [ ] the script ends with **Ready for you to start the MicroHack**
    - [ ] your [shift log](../help/shift-log.md) has the Operations Center link, the Grafana link, your resource group and your alert name ([find your links](../help/find-your-links.md))

    [Next: Meet Aetherion](overview.md){ .md-button .md-button--primary }

??? question "If setup fails"
    - Fix the error shown, then run the same command again. It reuses your saved settings.
    - Resource groups exist but your settings file is missing? Reconnect to them:

    ```powershell
    .\scripts\attach-environment.ps1 -SubscriptionId "<assigned-subscription-id>" -ResourceGroup "rg-aetherion"
    .\scripts\04-validate.ps1
    ```

    - More help: [Troubleshooting](../reference/troubleshooting.md)
