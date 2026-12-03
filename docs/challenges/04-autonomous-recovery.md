---
description: Let the agent fix a small baggage fault on its own, then set up the Sev1 response plan for Challenge 5.
---

# Challenge 4 · Autonomous recovery and Sev1 plan

<p class="aet-meta">Act III · Autonomous · Agent mode: Autonomous · Agent access: the changes you allow in <code>rg-aetherion</code></p>

[![Sam, Priya and Aria review the autonomous recovery](../assets/storyboard/img-challenge-6.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-6.webp)

Baggage is failing for some passengers. This time the agent fixes it without you.

**Your goal:** let the agent fix baggage alone, then set up the Sev1 plan that Challenge 5 needs.

## Start

```powershell
.\scripts\start-challenge.ps1 4
```

Let errors appear. Note the alert name the script prints, usually `aetherion-major-incident`.

## Part A · Let the agent fix it

1. Reload your live report. Baggage failures can appear under another service. [How to](../help/live-report.md)
2. Switch **Agent mode** to **Autonomous**. [How to](../help/agent-mode.md)
3. Start a new chat and [paste the prompt](#prompt). It includes your limits.
4. Read the actions the agent lists in its reply. Check that each one stayed within your limits.

Checkpoint: after a reload, baggage is healthy and the reply lists only allowed changes.

## Part B · Prepare the Sev1 plan

1. Under **Incidents**, connect **Azure Monitor** and select **Save**. [How to](../help/sev1-plan.md)
2. In **Triggers & response plans**, delete the default quickstart plan if it exists.

    !!! warning "Set Title contains to your exact alert name"
        Severity also matches other Sev1 alerts. Check the preview lists only yours.

3. Select **Create a response plan** and enter these settings. Then select **Next** → **Create**.

| Field | Required value |
|---|---|
| Plan name | `aetherion-major-incident-sev1` |
| Status | **On** |
| Severity | **Sev1** |
| Title contains | **Your exact saved alert name** |
| Title does not contain | **Empty** |
| Response subagent | **Meta Agent** (the default) |
| Agent autonomy level | **Autonomous** |
| Alert reinvestigation cooldown | **Disabled**, not the default three hours |

Checkpoint: your plan is the only plan, and it's On.

## Prompt

```text
Baggage returns intermittent errors to a slice of traffic. My limits: make
only reversible changes inside rg-aetherion, never delete a data resource,
and tell me how to roll back each change. Within these limits, find the
fault, apply the fix on your own, and report each action and why
automating it was safe.
```

!!! success "You're done when"
    - [ ] baggage is healthy
    - [ ] the agent's actions stayed within your limits
    - [ ] one plan exists, it's On and it has every setting in the table

    ```powershell
    .\scripts\check-challenge.ps1 4
    ```

**Keep for later:** the agent’s action list, your alert name and the plan settings, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Think about how much a change affects, and whether you can undo it, before you switch mode.
    - Removing a bad workload revision isn't deleting a data resource.
    - The Meta Agent should coordinate the whole incident, not one specialist.

??? question "Something isn't working"
    - The mode won't change: use the selector beside Agent mode, not Agent permissions level.
    - The report says baggage is clean but requests fail: compare the failing route with the Kubernetes Service and pods.
    - Old errors remain after recovery: check a window that starts after the fix.
    - You lost your alert name: run `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).incidentAlertName`
    - The wizard closes without saving: check the plan list before you retry, so you don't create duplicates. [How to](../help/sev1-plan.md)
    - Monitoring Contributor is missing: run `.\scripts\grant-agent-monitor-access.ps1`, wait a few minutes, then ask your facilitator if it still fails.
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Optional · Priya's cost questions"
    Open Build + configure → Monitor → Agent consumption. Note the two largest consumers in agent units (AAUs).
    Ask the agent for three cost levers and their reliability trade-offs, using only your figures.
    [Check what the agent costs](../help/agent-usage.md) explains the numbers.
