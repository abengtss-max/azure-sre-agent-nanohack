# Challenge 1 · Onboard the Agent and Establish the Baseline

!!! abstract "Challenge 01 of 06 · Act I: Foundation"
    **Run mode:** Review · **Agent resource access:** Reader on your app resource group

## Goal

You are **Sam Rivera**, starting your first Aetherion shift. Onboard **Aria**, capture healthy measurements and **create your own Azure SRE Agent Live Report** before incidents begin.

## Start

```powershell
.\scripts\start-challenge.ps1 1
```

No fault is injected. If the board is unhealthy, reset and wait for a verified baseline:
`.\scripts\reset-environment.ps1`.

## Steps {#tasks}

1. Open the **Operations Center** and **Grafana dashboard** printed by provisioning. Confirm healthy services and live AKS/Application Insights signals. Grafana is independent telemetry, **not** your SRE Agent Live Report.
2. Open **[Azure SRE Agent](https://sre.azure.com/) → Create agent**. Use your dedicated subscription, existing app group (default `rg-aetherion`), and approved region. Use a short name such as `sre-alex-7c2f`: its **first 15 characters must be unique and different from the resource group's**. Create separate agent Application Insights. [Exact wizard steps](../getting-started/portal-walkthrough.md#d-create-agent).
3. Select **Azure OpenAI**, not Anthropic; confirm the wizard's **Covered by EU Data Boundary commitments** label. Keep **Review** mode.
4. After deployment, select **Set up your agent** and change **Quickstart** to **Full setup**. Connect:
    - **Code → Connect repositories → GitHub → Repository URL:** your **private template copy of `aetherion-airops-platform`**, never the lab repository. Complete repository-scoped authentication; no extra write-back PAT is needed here.
    - **Logs → Connect logs:** the application's **`aetherion-law`**, not the agent's workspace.
    - **Azure resources → Add resources:** **Reader on your app resource group only**. Do not select Subscription or `MC_…` node groups.
5. In a normal agent chat, capture the baseline below. Record its **UTC timestamp and measured values**; spot-check replicas/latency against the board and Grafana.
6. In the agent, select **Live reports → New report** and use the second prompt below. Review the proposed tools: allow only expected **read-only** access to your app. Wait for **Aetherion Operations Baseline** to save; open its tile from the gallery and select **Reload**. Verify your resource filters, time window, current data and at least two measurements against independent telemetry. Missing tools/data are a blocker to resolve, not “healthy.” [Click-by-click help](../getting-started/portal-walkthrough.md#d3-live-report).
7. Return to the **normal baseline chat**, not report authoring. Ask: “Schedule this health check daily at **08:00 UTC** and report drift.” Do not schedule report authoring or rebuilding. [Verify the task](../getting-started/portal-walkthrough.md#d4-schedule).

![Challenge 1 storyboard: Sam and Aria onboard the SRE Agent and read the baseline](../assets/storyboard/img-challenge-1.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "First: capture the healthy baseline in a normal agent chat"
    ```text
    Generate a healthy baseline for the aetherion namespace: services, ready
    replicas, PostgreSQL/Redis/API dependencies, booking and flight-board latency,
    and signals to watch. Cite telemetry, the time window and UTC timestamp.
    Make no Azure resource changes.
    ```

!!! quote "Then: Live reports → New report"
    ```text
    Create and save a native Live Report named "Aetherion Operations Baseline".
    Use only already-connected read-only tools for my app resource group and
    application telemetry, not the agent's own workspace. State the actual
    subscription/resource filters and sources; never broaden access.
    Show request volume, failure rate and p95 request duration by service over
    the last 30 minutes, with a time-range selector, trend charts, a service
    table and retrieval times. Include ready/desired replicas for namespace
    aetherion only if an available read-only tool supports them.
    Label missing or stale data explicitly, never as healthy. Reload should
    retrieve data without model analysis or write actions. Save it in Live
    Reports, not as a chat-only answer, PDF or Grafana dashboard.
    Keep exact failure counts; display positive rates below 0.001% as <0.001%,
    not zero. Preserve genuine zero values.
    ```

## Done {#success-criteria}

Healthy platform, correct model/connections, a timestamped baseline, **your native report saved in Live Reports and successfully reloaded with meaningful app data**, and an enabled daily **08:00 UTC** health-check task.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 1
    ```
    Native report/data quality, the private-copy URL identity and baseline/chat context are **self-attested**. Clone readiness and the Active daily **08:00 UTC** schedule are separately probed. A Grafana link or chat answer does not satisfy the report check.

## Keep for later

Save the baseline chat, UTC measurements and native report link for C2-C6. **Report versions preserve layout, not historical data**; later Reloads are not your original baseline.

Creating/editing a report uses active-flow AAUs. Connector-only refresh does not; model analysis on refresh does, and underlying data-query charges can still apply. [Live Reports and costs](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports). [Review-mode scope](../getting-started/sre-agent-fundamentals.md#how-you-control-it-two-independent-dials).

??? tip "Hints"
    - Ask which repositories and log sources are connected; expect your app copy and `aetherion-law`.
    - Check **Build + configure → Context → Code access** shows only your app
      copy, **Connected** and a successful **Last synced** time. The verifier
      also checks the underlying clone's **Ready** state; it does not require
      your copy to keep the template's name. You attest the URL is your private
      app copy, separately from clone readiness.
    - Query `kubectl get deploy -n aetherion` to audit replica claims.

??? question "Stuck? Step by step"
    1. Open **[sre.azure.com](https://sre.azure.com/) → Create agent**.
       This is the dedicated agent portal, not an Azure portal resource-creation
       blade. [Follow the full creation guide](../getting-started/portal-walkthrough.md#d-create-agent).
    2. Explicitly select your allocated **Subscription**, wait for the group list,
       then select the existing app group. Do not accept another default
       subscription, create a replacement group or choose a node/managed group.
    3. Enter a short unique **Agent name**, choose the approved **Region**, then
       explicitly select **Azure OpenAI (1x)**. **OpenAI (1x) · Preferred** is
       not the same choice.
    4. Keep **Create new** for the user-assigned identity and agent Application
       Insights; check the Insights region. Select **Next**, check
       **Review + create**, then **Create**.
    5. Wait for **Deployment succeeded** and the agent-site warm-up. Select
       **Set up your agent → Full setup**; do not leave **Quickstart** selected.
       If **Failed to load agent site** appears, use **Back to home** and reopen
       the same agent once. Persistent failure needs facilitator/network help
       with the displayed Resource ID and Session ID, not another agent or
       broader permissions.
       If the console loads but buttons stop responding, foreground its tab
       and reload once. If that still fails, open the same agent-console URL
       in a new visible tab, wait for loading to finish and inspect the saved
       state before repeating an action. Do not create another agent.
    6. Use **Code → Connect repositories**, paste your private app-copy URL, and
       review the credential scope after it finishes loading. If OAuth offers
       **All repositories**, stop and follow the
       [selected-repository read-only token steps](../getting-started/portal-walkthrough.md#d-setup).
       Do not use the portal's broad **Generate one** token shortcut.
       With **Personal access token (PAT)**, enter the token directly into
       **Provide PAT → Connect**; never share it in chat. Then select **Next**,
       keep only your app-copy URL, and **Save**. Wait for indexing.
       Use **Logs → Connect logs → Log Analytics Workspace → Next**.
       Name it `aetherion-app-logs` (no spaces), select the allocated subscription,
       app group and `aetherion-law`, and keep the agent's managed identity.
       Select **Next → Add connector** after checking the review.
       Then **Azure resources → Add resources → Resource group → Next**:
       check only the app group in the correct subscription, **Next**, keep the
       **Reader** preset, review its bundled roles, and **Add resource group**.
       Do not select **Privileged** or **Select all**.
       [Connection and permission details](../getting-started/portal-walkthrough.md#d-setup).
    7. After the three app sources are connected, select **Done and go to agent**
       and **Skip** the optional first-use tour. In **Settings → General**,
       verify **Agent mode: Review** and **Model provider: Azure OpenAI**.
       Then start **New chat** and run the baseline prompt.
       Missing source access is a blocker, not
       permission to use a subscription-wide role or substitute the lab repo.
    8. Follow the [native report guide](../getting-started/portal-walkthrough.md#d3-live-report)
       to create, reopen and **Reload** the report. Empty/stale panels are not
       healthy. Match UTC windows and precision; newly ingested samples can
       change recent counts. Keep exact failure counts visible. If a positive
       rate rounds to **0.000%**, use **Edit in chat** to request **<0.001%**
       below that threshold, save the new version and reload the same report.
    9. Return to the normal baseline chat to schedule **08:00 UTC**; do not
       schedule the report-authoring conversation. In **Automation → Scheduled
       tasks**, confirm your task is **On**. Open it and **Edit task** to inspect
       its read-only prompt, daily frequency, same-chat grouping and **Review**.
       **Time of day (GMT+1): 09:00** means **08:00 UTC**; the display uses local
       time. **Cancel** after inspection. [Full schedule checks](../getting-started/portal-walkthrough.md#d4-schedule).

??? info "Reference"
    ### Reference
    - [Create and set up](https://learn.microsoft.com/en-us/azure/sre-agent/create-and-set-up)
    - [Scheduled tasks](https://learn.microsoft.com/en-us/azure/sre-agent/create-scheduled-task)
    - [Create and reload Live Reports (preview)](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports)

!!! success "Up next: the first symptom"
    [Challenge 2 · Detect and Investigate →](02-detect-and-investigate.md){ .md-button .md-button--primary }
