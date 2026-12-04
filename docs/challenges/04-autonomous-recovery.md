---
description: Let the agent fix a small baggage fault on its own, then set up the Sev1 response plan for Challenge 5.
---

# Challenge 4 · Autonomous recovery and Sev1 plan

<p class="aet-meta">Agent mode: Autonomous · Agent access: wider from this challenge (API policies, subscription alerts)</p>

[![Sam, Priya and Aria review the autonomous recovery. Speech bubbles: “Small blast radius, known fix: you’ve got this one.” “Recovering autonomously within guardrails.” “Let’s make sure autonomy doesn’t mean runaway cost.”](../assets/storyboard/img-challenge-6.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-6.webp)

**Your goal:** let the agent fix baggage alone, then set up the Sev1 plan that Challenge 5 needs.

## Start

```powershell
.\scripts\start-challenge.ps1 4
```

Let errors appear. Note the alert name the script prints, usually `aetherion-major-incident`.

This start gives the agent two more roles: API Management Service Contributor on your API Management, and Monitoring Contributor on your subscription. [What it can access](../getting-started/sre-agent-fundamentals.md#what-it-can-access-in-this-lab)

## Part A · Let the agent fix it

1. Reload your live report. Baggage failures can appear under another service. [Live reports](../help/live-report.md)
2. Switch **Agent mode** to **Autonomous**. [Switch mode](../help/agent-mode.md)
3. Start a new chat and [paste the prompt](#prompt). It includes your limits.
4. Check that each action the agent lists stayed within your limits.

## Part B · Prepare the Sev1 plan

1. Under **Incidents**, connect **Azure Monitor** and select **Save**. [Sev1 plan](../help/sev1-plan.md)
2. In **Triggers & response plans**, delete the default quickstart plan if it exists.
3. Select **Create a response plan**, enter these settings, then **Next** → **Create**.

    !!! warning "Set Title contains to your exact alert name"
        Severity also matches other Sev1 alerts. Check the preview lists only yours.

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
    - The wizard closes without saving: check the plan list before you retry, so you don't create duplicates. [Sev1 plan](../help/sev1-plan.md)
    - Monitoring Contributor is missing: run `.\scripts\grant-agent-monitor-access.ps1`, wait a few minutes, then ask your facilitator if it still fails.
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Optional · Priya's cost questions"
    Open Build + configure → Monitor → Agent consumption. Note the two largest consumers in agent units (AAUs).
    Ask the agent for three cost levers and their reliability trade-offs, using only your figures.
    [Check what the agent costs](../help/agent-usage.md) explains the numbers.
