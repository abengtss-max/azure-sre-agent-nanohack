# Troubleshooting

Find what you see, then open it. For a challenge, also check its “You’re done when” list.

## Setup

??? question "Setup stops with an access or quota error"
    **Why:** you need Owner on your subscription, and the region needs enough capacity.

    **Fix:** check `az account show` shows your subscription. Ask your facilitator about access, policy or quota.

??? question "Setup stops with no output near the end"
    **Why:** an older Azure CLI waited for you to approve installing an extension, and the prompt was hidden. Current setup installs the two extensions it needs, by itself, before it starts.

    **Fix:** get the latest lab files with `git pull`, then run the same command again. If it still shows nothing for 3 minutes, press **Enter** once, then run the same command again.

??? question "Your terminal restarted and kubectl says the context is not set"
    **Why:** a Codespace or a terminal that sat idle was stopped. Its PowerShell session was lost. Your Azure sign-in and your settings file are still there.

    **Fix:** type `pwsh`, then run `.\scripts\04-validate.ps1`. It reconnects kubectl to your cluster. To prevent it, raise the Codespaces idle timeout in your GitHub settings (up to 240 minutes).

??? question "Setup says “command not found” in a Codespace"
    **Why:** the terminal opened in bash instead of PowerShell, which also removes the backslashes.

    **Fix:** type `pwsh`, then run the command again.

??? question "The first terminal line shows strange characters in a new Codespace"
    **Why:** the terminal printed a control sequence while it was still starting. Pasting a command there would fail.

    **Fix:** press `Ctrl+C` to clear the line, then paste the command again.

??? question "Setup says it couldn't finish in a region"
    **Why:** Azure can't supply a resource in that region right now. Setup normally picks a region that works before it builds. If the problem only shows once building has started, setup lists exactly what it would delete and asks you first.

    **Fix:** read the list. Type your resource group name to continue, or press Enter to stop; nothing is deleted if you stop. Azure deletes the failed attempt in the background while setup builds again in the next EU region, in a new resource group (for example `rg-aetherion-r1`). You do not wait for the deletion: expect about 18 minutes from your confirmation. If you stopped and want to continue later, run `.\scripts\provision-environment.ps1 -SubscriptionId "<id>" -Relocate`. Then use the region and resource group setup prints.

??? question "Setup refuses to delete a resource group"
    **Why:** before it deletes anything, setup checks that your own setup run created the group, that the group holds only what setup creates, and that nothing locks it. If it can't prove that, it stops. Nothing was deleted and your settings are unchanged.

    **Fix:** tell your facilitator the group name and the message. Leave the group in place; your facilitator will deal with it.

??? question "Setup says it lost contact with Azure"
    **Why:** your connection stayed down for longer than setup waits. Setup first waits and retries by itself, so a short drop is handled for you. Nothing was deleted, and anything Azure had already started keeps running.

    **Fix:** check your connection, then run the same command again. Setup reconnects to the deployment still running in Azure; it never starts a second copy.

??? question "Setup says Azure is slowing requests down, or had a temporary problem"
    **Why:** Azure limited or briefly failed a request. Setup already retried with growing pauses before showing this. It is not a capacity problem, so setup does not move or delete anything.

    **Fix:** wait a minute, then run the same command again.

??? question "You closed the window, or setup stopped part-way"
    **Why:** Azure keeps building what it already started, even when your terminal closes or PowerShell is stopped.

    **Fix:** run the same command again: `.\scripts\provision-environment.ps1 -SubscriptionId "<assigned-subscription-id>"`. Setup says that Azure is already running the deployment, reconnects to it instead of starting another, and continues. You do not need to delete or clean up anything first.

??? question "Setup says a policy or permission blocked it"
    **Why:** your subscription has a rule (for example allowed locations) or you lack a role. Another region would not help, so setup does not move.

    **Fix:** tell your facilitator which rule or role it names, then run the same command again.

??? question "Setup says your environment is already provisioned"
    **Why:** you ran it again after it finished. It checks health instead of building again, so nothing is changed.

    **Fix:** none needed. To force a full pass, add `-Reconcile`.

??? question "Setup can't find the image release file, or images won't pull"
    **Why:** setup uses the release file your facilitator provides.

    **Fix:** get `release-images.json` from your facilitator and run setup again. For a pod that won’t start, run `kubectl describe pod <name> -n aetherion`.

??? question "Setup says the request logs are still arriving"
    **Why:** you can start the MicroHack now. Setup has confirmed that requests reach Application Insights, which is what the Sev1 alert needs. The request *logs* behind the Grafana report normally appear within about 2 to 5 minutes. This is Azure, not your setup. If the same resource group name was deleted and rebuilt within the last 14 days, Azure brings back the old Log Analytics workspace and the logs can take about 30 minutes.

    **Fix:** nothing, and you do not need to wait. Before Challenge 1's live report, confirm with `.\scripts\04-validate.ps1 -TelemetryLogsOnly`. If the logs are still missing after 30 minutes, ask your facilitator.

    **To avoid the delay:** when you rebuild within 14 days of deleting an environment, use a new resource group name, for example `-ResourceGroup rg-aetherion-2`. Agree the name with your facilitator first, because the guide refers to `rg-aetherion`.

??? question "HTTPS or Grafana isn't ready after setup"
    **Fix:** fix the error the script printed, then run `.\scripts\04-validate.ps1`. The HTTP link is for diagnosis only.

??? question "Your local settings file is missing"
    **Why:** the resource groups exist, but `scripts/.env.aetherion.json` doesn’t.

    **Fix:** reconnect with `.\scripts\attach-environment.ps1 -SubscriptionId "<id>" -ResourceGroup "rg-aetherion"`, then run `.\scripts\04-validate.ps1`.

??? question "Your alert has a different name"
    **Why:** older environments keep their original alert name.

    **Fix:** use the name setup printed. Find it with `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).incidentAlertName`.

??? question "kubectl isn't recognized"
    **Why:** setup adds kubectl to the path for that terminal only.

    **Fix:** run the `az aks install-cli` and `PATH` lines from [Set up](../getting-started/environment.md) again in this terminal.

??? question "start-challenge.ps1 isn't recognized"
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
    **Fix:** use a token for your one repository. [Create token](../help/connect-agent.md#use-a-token)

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
