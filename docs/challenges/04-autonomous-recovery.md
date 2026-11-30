# Challenge 4 · Autonomous Recovery and Sev1 Plan

!!! abstract "Challenge 04 of 06 · Act III: Autonomous"
    **Run mode:** Autonomous within declared bounds

## Goal

Recover a small baggage fault without per-action help, then prepare the **alert-driven handover for C5**.

## Start

```powershell
.\scripts\start-challenge.ps1 4
```

Let errors appear. Keep the **actual alert name** printed by the script; new environments use `aetherion-major-incident`.

## Steps {#tasks}

### A. Autonomous recovery

1. **Reload your saved SRE Agent Live Report**; correlate failing baggage requests with the board/Grafana and routing evidence. A clean application-role row alone does not establish service health. Reuse the report after recovery.
2. State allowed changes, forbidden data-resource deletion and rollback. Choose **Settings → General → Agent mode Edit → Autonomous → Save**, then let Aria recover.
3. Verify recovery and review its action log before proceeding.

### B. Prepare the Sev1 response

1. **Incidents → Connect an incident platform → Azure Monitor → Save**; do not leave PagerDuty selected. Wait for **Azure Monitor is connected**.
2. In **Triggers & response plans**, delete the default **quickstart** plan, if present, then **Add a response plan**.
3. Configure **one enabled plan**, with all settings below:

| Field | Required value |
|---|---|
| Plan name | `aetherion-major-incident-sev1` |
| Status | **On** |
| Severity | **Sev1** |
| Title contains | **Your exact saved alert name** |
| Title does not contain | **Empty** |
| Response subagent | **Meta Agent** |
| Agent autonomy level | **Autonomous** |
| Alert reinvestigation cooldown | **Disabled**, not the default three hours |

Choose **Next → Create**. It must be the **only plan**.

![Challenge 4 storyboard: Sam, Priya and Aria review autonomous recovery](../assets/storyboard/img-challenge-6.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "Paste into the agent chat"
    ```text
    Baggage returns intermittent errors to a slice of traffic. Within our stated
    guardrails, detect the fault, apply the sanctioned reversible fix autonomously,
    and report each action and why automation was safe.
    ```

!!! warning "Scope the trigger, even in your dedicated subscription"
    The agent scans subscription alerts. Match the **exact title**, not severity alone.
    Baggage can fire the same Sev1 rule; C5 must wait for that alert to clear.
    C4 chat instructions do not automatically carry into C5's new incident thread.
    The provisioned alert description carries the app/namespace and no-data-deletion
    bounds; these are operating instructions, not a replacement for IAM/tool controls.

## Done {#success-criteria}

Baggage is healthy; actions stayed within your bounds; **one enabled plan has every required setting**.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 4
    ```
    Inspect plan evidence/probe labels, not just a green tile. Saved mode is
    checked separately from your explicit action-log/guardrails attestation;
    **Autonomous** alone does not prove that the agent performed the repair.

## Keep for later

Save the action log, automation rationale, alert name and plan settings. They drive C5.

??? tip "Hints"
    - Judge blast radius and reversibility before switching mode.
    - Removing a bad workload revision is not deleting a data resource.
    - Meta Agent must coordinate the whole board, not only one specialist.

??? question "Stuck? Step by step"
    - The mode selector is beside **Agent mode**, not **Agent permissions level**. [Follow the tested mode-change path](../getting-started/portal-walkthrough.md#f-run-mode); verify the saved value before starting recovery.
    - Report says the expected role is clean, but requests still fail: correlate the failing gateway route/dependency with the Kubernetes Service, EndpointSlices and pods. Telemetry's **AppRoleName** is a runtime role label, not proof of which Service routed the request. A wrongly configured revision can report under another role; do not fix the report by relabeling or dropping real failures.
    - A rolling report window can retain earlier errors after recovery. Compare fresh probes and a wholly post-change UTC window before repeating a change.
    - A failed Kubernetes lookup is not evidence that the extra workload is gone. Resolve the reported context/access/connectivity error, then rerun the checker.
    - The connection dialog starts on **PagerDuty**, with API-key fields and **Next**. Select **Azure Monitor** instead: it uses the agent's existing scope and changes the action to **Save**; no PagerDuty key is needed.
    - In **Create incident response plan**, enter the name and title. **Severity** is a multi-select: choose only **Sev1**, not **All severity**. Keep **Response subagent → Meta Agent** and **Autonomous (Default)**; leave exclusions empty.
    - Uncheck **Alert reinvestigation cooldown → Enable**; the three-hour input becomes disabled. The AAU reminder is expected: this lab needs a fresh investigation per fire, but disabling cooldown for a noisy production rule can increase consumption.
    - **Next** opens **Incidents preview**. Its default **Last 7 days** can include old resolved alerts, while the Incidents page lists agent investigations. Preview matches do not prove a new C5 fire or automatic thread. Finish with **Create**, then verify the saved plan is **On**.
    - If the wizard closes without saving, inspect the plan list before retrying; do not create duplicates. If the integrated-browser tab becomes hidden, bring that existing tab to the foreground and keep it visible. If controls remain unavailable after the dialog closes, reload that same visible agent page once, then inspect the saved plan list before retrying. Reload discards unsaved form entries. Do not bypass hidden controls, recreate the agent or widen permissions.
    - Recover the alert name with `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).incidentAlertName`.
    - If subscription Monitoring Contributor is missing, run `.\scripts\grant-agent-monitor-access.ps1` and allow propagation. You own this dedicated subscription; ask the facilitator if assignment fails.
    - Confirm exactly one plan is On, with no exclusion and no cooldown.

??? note "Optional · Priya's cost questions"
    Open **Build + configure → Monitor → Agent consumption**. Record the two largest consumers in **Azure Agent Units (AAUs)**.
    Ask for three cost levers, their reliability trade-offs and a minimum reliability floor, using only your figures.
    This is not graded. [Official pricing](https://learn.microsoft.com/en-us/azure/sre-agent/pricing-billing) distinguishes usage from always-on charges; stopping an agent is not proof that all billing ends.

??? info "Reference"
    ### Reference
    - [Response plans](https://learn.microsoft.com/en-us/azure/sre-agent/incident-response-plans)
    - [Azure Monitor alerts](https://sre.azure.com/docs/capabilities/azure-monitor-alerts)

!!! success "Up next: incident command"
    [Challenge 5 · Final Major Incident →](05-major-incident.md){ .md-button .md-button--primary }
