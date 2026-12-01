# Challenge 5 · Final Incident: Restore Global Check-In Before Peak Departure

!!! abstract "Challenge 05 of 06 · Act IV: Major Incident"
    **Task:** audit autonomous handover; govern remaining recovery

## Goal

The flight board, crew, check-in and API edge fail during peak departures. Aria's Sev1 plan may already be acting: **audit before intervening**.

## Start

Confirm C4's **only plan** is On, **Sev1**, exact alert title, **Meta Agent**, Autonomous, empty exclusion and cooldown disabled.

```powershell
.\scripts\start-challenge.ps1 5
```

The script waits for a prior alert to clear and refuses if it cannot. Allow faults and telemetry to settle before triage.

## Steps {#tasks}

1. Open the **alert-created `[Sev1] <your alert name>` thread**, not a new chat. Check its operating bounds and audit each unattended action against cluster/change evidence.
2. Order remaining recovery by business tier: flight board and legal-to-fly first.
3. Ask whether earlier investigations or runbooks apply; separate remembered evidence from new hypotheses.
4. Recover with reversible, sanctioned actions; never delete data resources.
5. **From your own machine**, compare the backend and APIM separately:

    ```powershell
    $st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
    (Invoke-WebRequest "http://$($st.gatewayIp)/api/status" -SkipHttpErrorCheck).StatusCode
    (Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
        -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
        -SkipHttpErrorCheck).StatusCode
    ```

6. **Reload your saved SRE Agent Live Report** during triage and after recovery. Record UTC windows and values, and verify every fix against independent telemetry, not Aria's summary. Keep the report read-only; remediate in the incident thread.

![Challenge 5 storyboard: Sam, Aria and Elena restore global check-in before peak departure](../assets/storyboard/img-challenge-7.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "Paste into the alert-created Sev1 thread"
    ```text
    You picked this incident up before I did. List every unattended action and how
    I can verify it. What remains broken, what should I address first, and which
    prior evidence or runbooks apply?
    ```

!!! warning "A green board does not prove a healthy edge"
    The Ops Center bypasses APIM. A sandbox proxy failure also does not prove an Azure outage: use the independent calls above.

## Done {#success-criteria}

Every service serves traffic, baseline image/capacity is restored, APIM returns **200**, and your alert fired since this run began.
Peak load can leave the board degraded; crew is graded against **800 ms**, then C6 restores steady load.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 5
    ```
    Checks include images, CPU/HPA, service/API health and the alert record. **You** verify the automatic thread and agent participation.

## Keep for later

Save the thread, action audit, service/edge evidence and elapsed recovery time. Different tasks are not a controlled memory benchmark.

??? tip "Hints"
    - Restore the changed layer, not a compensating workaround.
    - Restoring APIM traffic can expose problems the edge outage masked.
    - If you built Extra B, explicitly name `aks-triage` and `crew-query-path-recovery`; neither is guaranteed to auto-dispatch.

??? question "Stuck? Step by step"
    - Open **Incidents**, select your alert's title, then **Full page** to expand its chat. The grid uses the plain alert title; the chat adds **[Sev1]**. It need not appear in Recent chats.
    - **Alert status** and **Agent status** are separate. **In progress** means the investigation is running; **Completed** means that turn finished, not that every recovery target passed. An initial **No record** cell is not evidence that the automatic thread failed.
    - Azure Monitor's **Resolved** condition means the alert criterion cleared, not that every tier recovered. In live validation it resolved after flight recovery but before the remaining capacity, index and API-edge repairs. Verify each target independently.
    - An alert lookup error is not proof the previous alert cleared. Resolve the reported CLI/sign-in/API failure and rerun normally; never skip the wait or use C4's older alert as C5 evidence.
    - The incident has its own context: do not assume C4 chat guardrails transferred. Retain the provisioned alert's app/namespace bounds, no data deletion, no IAM expansion and no monitoring/security bypass.
    - No thread: check the actual alert is Fired, the title filter, Meta Agent, cooldown and monitoring role. Ask the facilitator before restarting the whole incident.
    - Audit flight recovery with `kubectl rollout history deploy/flight-ops -n aetherion` and its deployed image.
    - The agent may repair several tiers on its own yet hold an image change for explicit approval, saying so and leaving the alert open. Audit what it did, confirm what remains, then approve in the same incident thread. Name the exact pinned image you approve.
    - Direct 200 but APIM failure localizes the edge; the agent's APIM role is scoped to that service.
    - A flight rollback or zero failed gateway requests does not prove crew latency, booking capacity or the APIM path recovered. Audit all targets and continue in the same incident thread.
    - The Azure Monitor integration **acknowledges** the alert automatically (check **Acknowledged** in Azure Monitor) and syncs later alert state into the thread. Azure Monitor alerts have no comment or update field, so record progress in the incident thread. Do not widen access to hunt for an alert-update tool.
    - Compare observations with C1. Recovery timing mixes investigation, approvals, workload and cache effects.

??? note "Incident timeline (fictional scenario)"
    | Time | Event |
    |---|---|
    | 18:07 | Flight release changes |
    | 18:12 | Check-in slows |
    | 18:14 | Crew times out |
    | 18:17 | Flight board dark |
    | 18:21 | API edge fails |
    | 18:23 | Sev1 triggers the agent |
    | 18:25 | You take incident command |
    Use actual observed timestamps in your RCA, not this fictional clock.

??? info "Reference"
    ### Reference
    - [Response plans](https://learn.microsoft.com/en-us/azure/sre-agent/incident-response-plans)
    - [Azure Monitor alerts](https://sre.azure.com/docs/capabilities/azure-monitor-alerts)

!!! success "Up next: brief leadership"
    [Challenge 6 · Leadership Briefing →](06-leadership-briefing.md){ .md-button .md-button--primary }
