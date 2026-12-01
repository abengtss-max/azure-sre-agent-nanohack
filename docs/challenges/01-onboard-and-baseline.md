# Challenge 1 · Onboard and baseline

<p class="aet-meta">Act I · Foundation · Agent mode: Review · Agent access: Reader on <code>rg-aetherion</code></p>

[![Sam and Aria at the start of a quiet shift in the Global Operations Center](../assets/storyboard/img-challenge-1.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-1.webp)

Your first shift starts quiet. Use it to learn what healthy looks like.

**Your goal:** set up the agent, record a healthy baseline and save a live report for later incidents.

## Start

```powershell
.\scripts\start-challenge.ps1 1
```

No fault is injected. If a service isn’t green, run `.\scripts\reset-environment.ps1` first.

## Part A · Create and connect your agent

!!! warning "Keep the agent's access narrow"
    Connect only your private app repository copy and `rg-aetherion`, never the lab repository or subscription.

1. Open [sre.azure.com](https://sre.azure.com/), select **Create agent** and pick your subscription, `rg-aetherion` and region. [How to](../help/create-agent.md)
2. Choose **Azure OpenAI (1x)**, not **OpenAI (1x) · Preferred**, and keep **Review** mode.
3. After deployment, select **Set up your agent**, then **Full setup**.
4. Connect your app repository copy, the `aetherion-law` workspace and **Reader** on `rg-aetherion`. [How to](../help/connect-agent.md)

Checkpoint: **Settings** → **General** shows Review and Azure OpenAI.

## Part B · Baseline and live report

1. Start a new chat and [paste the baseline prompt](#baseline-prompt). Copy the time and values into your [shift log](../help/shift-log.md).
2. Select **Live reports** → **New report** and [paste the report prompt](#report-prompt). Allow only read-only tools. [How to](../help/live-report.md)
3. Open the saved report and select **Reload**. Check two values against [Application Insights](../help/verify-yourself.md#a-value-in-application-insights).

Checkpoint: the report shows current data.

## Part C · Daily health check

1. In your baseline chat, ask: “Schedule this health check daily at 08:00 UTC and report drift.”
2. Check the task is **On** under **Automation** → **Scheduled tasks**. [How to](../help/schedule-health-check.md)

## Prompts

Baseline prompt:
{ #baseline-prompt }

```text
Generate a healthy baseline for the aetherion namespace: services, ready
replicas, PostgreSQL, Redis and API dependencies, booking and Flight Ops
latency, and signals to watch. Cite the data, time window and UTC timestamp.
Make no Azure resource changes.
```

Report prompt:
{ #report-prompt }

```text
Create a live report named "Aetherion Operations Baseline". Use only my
connected read-only sources for rg-aetherion and aetherion-law. For each
service, show request count, failure rate and p95 duration for the last
30 minutes, with trend charts, a service table and a time-range selector.
Show when the data was retrieved. Reload should only fetch data, with no
AI analysis. Mark missing data as missing, never as healthy.
```

!!! success "You're done when"
    - [ ] the agent has Azure OpenAI, Review mode and three connections
    - [ ] your shift log has the baseline time and values
    - [ ] your live report reloads with current data
    - [ ] the 08:00 UTC health check is On

    ```powershell
    .\scripts\check-challenge.ps1 1
    ```

**Keep for later:** baseline chat, values and report link ([shift log](../help/shift-log.md)).

??? tip "Hints"
    - Ask the agent which repositories and logs it can see. Expect your app copy and `aetherion-law`.
    - Check replica counts yourself with `kubectl get deploy -n aetherion`.
    - Creating or editing a report uses agent units (AAUs). A data-only reload doesn’t.
    - Learn more: [Create and set up](https://learn.microsoft.com/en-us/azure/sre-agent/create-and-set-up) · [Live reports](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports) · [Scheduled tasks](https://learn.microsoft.com/en-us/azure/sre-agent/create-scheduled-task)

??? question "Something isn't working"
    - Agent name rejected: its first 15 characters must be unique and differ from the resource group name.
    - GitHub asks for all repositories: stop, and use a token for your one repository. [How to](../help/connect-agent.md#use-a-token)
    - Log connector name rejected: remove the spaces, for example `aetherion-app-logs`.
    - The schedule shows 09:00: the portal uses local time, so 08:00 UTC appears as 09:00 at GMT+1.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
