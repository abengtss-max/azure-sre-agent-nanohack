# Troubleshooting

For deliberate incidents, use the Operations Center, independent telemetry and
[your saved SRE Agent Live Report](../getting-started/portal-walkthrough.md#d3-live-report).
For setup failures, fix the reported cause and rerun the **same provisioning command**.

## Setup

??? question "Access, provider, quota, policy or regional capacity fails"
    Your attendee identity needs Owner on its **dedicated subscription before provisioning**.
    The wrapper registers required providers and checks full autoscale headroom.
    Ask the facilitator about policy/region/capacity; a SKU listing is not an allocation guarantee.
    Do not bypass the approved image release or silently select another subscription.

??? question "Wrong subscription or missing local state"
    Compare `az account show` with the assigned GUID and saved state. Select that subscription explicitly.
    If groups already exist without state, recover with `attach-environment.ps1 -SubscriptionId "<id>" -ResourceGroup "rg-aetherion"`.
    Do not rotate the database password or create a second environment to evade the guard.

??? question "No approved image release or image pulls fail"
    Obtain the facilitator-approved `release-images.json`. Anonymous manifest verification must pass before deployment.
    Private GHCR visibility, venue registry restrictions or a missing digest are provisioning blockers.
    Inspect `kubectl describe pod <name> -n aetherion` and rerun after the cause is resolved.

??? question "HTTPS, Grafana or telemetry is not ready"
    Trusted certificate issuance, Grafana dashboard import and request telemetry are required.
    The wrapper reports failures; use `.\scripts\04-validate.ps1` after repairing them.
    Direct HTTP is a diagnostic path, **not** a substitute for attendee-ready HTTPS.
    Managed Grafana is independent telemetry, not your native SRE Agent Live Report.

## During the hack

??? question "Everything stopped responding at once (HTTPS resets, `no such host` from kubectl)"
    The environment's compute may have been **stopped**, for example by tenant cost-control automation overnight.
    Resources and data remain, but the cluster and database are not running. Check, then start them:

    ```powershell
    az aks show -g rg-aetherion -n aetherion-aks --query powerState.code -o tsv
    az postgres flexible-server list -g rg-aetherion --query "[].{name:name,state:state}" -o table
    ```

    If either shows **Stopped**, start the database first, then the cluster, and wait several minutes:

    ```powershell
    az postgres flexible-server start -g rg-aetherion -n "<server-name-from-the-list>"
    az aks start -g rg-aetherion -n aetherion-aks
    .\scripts\04-validate.ps1
    ```

    Tell your facilitator: the same automation can stop it again. Do not recreate the environment or the agent.

??? question "My native Live Report is missing, empty or stale"
    Create it **inside your agent → Live Reports → + New report**, after setup.
    Check read/write access on the agent and healthy supported data connectors.
    Inspect app subscription/group/workspace filters and the query time window;
    select **Reload** and verify timestamps/measurements against independent telemetry.
    Report creation grants no new source access. Repair the specific connection
    with the facilitator; do not broaden roles or label missing data healthy.
    A provisioned Grafana link or normal chat answer is not this task's completion.
    Report versions preserve layout, not old readings; use the saved C1 baseline.

??? question "The agent cannot read the cluster or correct logs"
    Connect **Reader on the app resource group only**, and the app's **`aetherion-law`**.
    Do not broaden Reader to the subscription or node groups. Connect your private app template copy for source grounding.

??? question "The plan has no approval button"
    A proposed plan is not a pending write. After reviewing it, explicitly request application.
    The approval card appears on an attempted supported Azure action. Inspect its command and acting identity.
    Review does not automatically govern external GitHub/MCP/sandbox writes.

??? question "C4/C5 response plan never triggers"
    Verify **Azure Monitor connected**, exactly **one enabled plan**, **Sev1**, exact saved alert title,
    empty exclusion, **Meta Agent**, **Autonomous**, and **cooldown disabled**.
    The agent needs subscription Monitoring Contributor; run `.\scripts\grant-agent-monitor-access.ps1` if necessary.
    Allow propagation and prior-alert resolution. Do not restart the whole incident until you have diagnosed the trigger.

??? question "Board green but customers still fail"
    The board bypasses APIM. Run the two [C5 checks](../challenges/05-major-incident.md#tasks)
    from your own machine. A sandbox proxy error is not proof of an Azure edge fault.

??? question "A live check is not yet passing"
    Read its evidence/detail and the challenge's **Done** section. Missing health/probes are not success.
    Reset only if needed: `.\scripts\reset-environment.ps1` verifies the baseline but interrupts the current incident.
    Preserve the C2 chat and do not reset between C2 and C3.

??? question "Optional knowledge or GitHub work fails"
    For Extra A, check every file is **Indexed**; retry un-indexed files individually.
    For optional C6 writes, verify the short-lived token, selected app repository, required write scopes and tool policies.
    Select only necessary MCP tools within the agent's shared tool limit. Core C6 does not depend on a token or PR.

## Still stuck

Ask the facilitator with the **stage/error and assigned environment**, not a pasted state file,
credential, token or kubeconfig. Preserve evidence before resetting.
