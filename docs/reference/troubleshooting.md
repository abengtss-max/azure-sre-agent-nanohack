# Troubleshooting

Find what you see, then open it. For a challenge, also check its “You’re done when” list.

## Setup

??? question "Setup stops with an access or quota error"
    **Why:** you need Owner on your subscription, and the region needs enough capacity.

    **Fix:** check `az account show` shows your subscription. Ask your facilitator about access, policy or quota.

??? question "Setup says it couldn't finish in a region"
    **Why:** Azure can't supply a resource in that region right now. Setup picks another EU region before it builds, and only asks you when something is already built.

    **Fix:** read what it will delete. Type your resource group name to continue, or press Enter to stop. To continue later, run `.\scripts\provision-environment.ps1 -SubscriptionId "<id>" -Relocate`. Then use the region setup prints when you create your agent.

??? question "Setup can't find the image release file, or images won't pull"
    **Why:** setup uses the release file your facilitator provides.

    **Fix:** get `release-images.json` from your facilitator and run setup again. For a pod that won’t start, run `kubectl describe pod <name> -n aetherion`.

??? question "HTTPS or Grafana isn't ready after setup"
    **Fix:** fix the error the script printed, then run `.\scripts\04-validate.ps1`. The HTTP link is for diagnosis only.

??? question "Your local settings file is missing"
    **Why:** the resource groups exist, but `scripts/.env.aetherion.json` doesn’t.

    **Fix:** reconnect with `.\scripts\attach-environment.ps1 -SubscriptionId "<id>" -ResourceGroup "rg-aetherion"`, then run `.\scripts\04-validate.ps1`.

??? question "Your alert has a different name"
    **Why:** older environments keep their original alert name.

    **Fix:** use the name setup printed. Find it with `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).incidentAlertName`.

??? question "kubectl isn't recognised"
    **Why:** setup adds kubectl to the path for that terminal only.

    **Fix:** run the `az aks install-cli` and `PATH` lines from [Set up](../getting-started/environment.md) again in this terminal.

??? question "start-challenge.ps1 isn't recognised"
    **Why:** the scripts run from the lab folder.

    **Fix:** run `Set-Location azure-sre-agent-nanohack`, then the command again.

## Agent portal

??? question "The agent site doesn't load"
    **Fix:** select **Back to home** and open the same agent once more. Still failing? Give your facilitator the **Resource ID** and **Session ID** shown. Your network may block `*.azuresre.ai`.

??? question "Buttons stop responding"
    **Why:** browsers pause tabs that are in the background, so clicks wait forever. This is your browser, not your agent.

    **Fix:** bring the tab to the front and reload once. Still stuck? Open the same agent address in a new tab. Check what was saved before you repeat anything.

??? question "The mode change looks stuck"
    **Why:** saving takes a moment.

    **Fix:** wait until **General** shows the new mode. Select **Save** only once.

??? question "GitHub asks for access to all repositories"
    **Fix:** use a token for your one repository. [How to](../help/connect-agent.md#use-a-token)

## During the challenges

??? question "Everything stopped responding at once"
    **Why:** your cluster and database may have been stopped, for example by overnight cost-control automation. Your resources and data are still there.

    **Fix:** tell your facilitator, then check and start them, database first:

    ```powershell
    az aks show -g rg-aetherion -n aetherion-aks --query powerState.code -o tsv
    az postgres flexible-server list -g rg-aetherion --query "[].{name:name,state:state}" -o table
    az postgres flexible-server start -g rg-aetherion -n "<server-name>"
    az aks start -g rg-aetherion -n aetherion-aks
    ```

    Wait a few minutes, then run `.\scripts\04-validate.ps1`.

??? question "The agent says it can't update the alert"
    **Why:** Azure Monitor alerts can't take comments. The agent acknowledges the alert for you and keeps its notes in the incident thread.

    **Fix:** follow progress in the thread. Keep the agent's access as it is; no extra tool is missing.

??? question "The alert check fails"
    **Why:** the check couldn't read Azure Monitor. That doesn't mean your alert cleared.

    **Fix:** fix the sign-in or command error it shows, then run the check again. An old alert from Challenge 4 doesn't count for Challenge 5.

??? question "Your live report is empty or stale"
    **Fix:** check the subscription, resource group and time window, then select **Reload**. Missing data isn’t healthy data: ask your facilitator to help fix the connection.

??? question "The report shows 0.000% failures"
    **Fix:** select **Edit in chat** and ask it to show small rates as <0.001%.

??? question "The approval card never appears"
    **Why:** a plan isn’t an action. The card appears only when the agent tries the change.

    **Fix:** ask the agent to apply the plan, for example “Apply the booking fix now.”

??? question "The Sev1 plan never starts an investigation"
    **Fix:** check Azure Monitor is connected and exactly one plan is On, with **Sev1** only, your exact alert name, **Meta Agent**, **Autonomous** and no cooldown. If the agent lacks its monitoring role, run `.\scripts\grant-agent-monitor-access.ps1`.

??? question "The Operations Center is green but customers still fail"
    **Why:** the Operations Center doesn’t go through API Management.

    **Fix:** run the [front door check](../help/verify-yourself.md) from your own machine.

??? question "A download link doesn't work"
    **Fix:** reopen the same chat and try once more. Then ask the agent for a fresh file.

??? question "A check isn't passing yet"
    **Fix:** read the check’s details and the challenge’s “You’re done when” list. Reset only if you must: `.\scripts\reset-environment.ps1` interrupts the current incident. Avoid it between Challenges 2 and 3.

## Still stuck?

Ask your facilitator. Say which step failed and what the error says. Never share your settings file, tokens or kubeconfig.
