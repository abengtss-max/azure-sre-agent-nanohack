---
description: Check what your Sev1 plan already did, then lead the recovery of the flight board, crew, check-in and API edge.
---

# Challenge 5 · Final major incident

<p class="aet-meta">Act IV · Major incident · Agent mode: Autonomous (your Sev1 plan) · Agent access: what your plan and limits allow</p>

[![Sam, Aria and Elena restore global check-in before peak departure](../assets/storyboard/img-challenge-7.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-7.webp)

Restore global check-in before peak departure. The flight board, crew, check-in and API edge are failing, and your Sev1 plan has already woken the agent.

**Your goal:** check what the agent already did, then lead the rest of the recovery.

## Start

Check that your Sev1 plan from Challenge 4 is still the only plan and is On ([settings](04-autonomous-recovery.md)).

```powershell
.\scripts\start-challenge.ps1 5
```

The script waits for any earlier alert to clear. Give the faults a few minutes to settle.

## Steps

1. Open your `[Sev1]` incident thread from **Incidents**, not a new chat. Earlier chat instructions don't carry into it, so restate your limits.
2. [Paste the prompt](#prompt), then check each unattended action against the cluster change history. [How to](../help/verify-yourself.md)
3. Ask whether earlier investigations or runbooks apply. Separate what it remembers from new findings.
4. Fix the rest, flight board and legal-to-fly first. Use reversible changes, and never delete data resources.

    !!! warning "A green board can hide a broken edge"
        The Operations Center skips API Management.

5. From your own machine, compare the direct call with the API Management call:

    ```powershell
    $st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
    (Invoke-WebRequest "http://$($st.gatewayIp)/api/status" -SkipHttpErrorCheck).StatusCode
    (Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
        -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
        -SkipHttpErrorCheck).StatusCode
    ```

6. Check which tiles are still red in the Operations Center. [How to](../help/operations-center.md)
7. Reload your live report during triage and after recovery. Record UTC times and values, and verify each fix yourself. [How to](../help/live-report.md)

## Prompt

```text
You picked this incident up before I did. List every unattended action and how
I can verify it. What remains broken, what should I address first, and which
prior evidence or runbooks apply?
```

!!! success "You're done when"
    - [ ] every service answers (it can still be slow at peak)
    - [ ] the services run their normal versions and capacity
    - [ ] crew answers in under 800 ms
    - [ ] the API returns 200 through API Management
    - [ ] your Sev1 alert fired during this challenge

    ```powershell
    .\scripts\check-challenge.ps1 5
    ```

**Keep for later:** the thread link, your action audit, the service evidence and the recovery time, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Restore the layer that changed, not a workaround.
    - Fixing the API edge can reveal hidden problems.
    - If you built Extra B, name `aks-triage` and `crew-query-path-recovery` in the thread.

??? question "Something isn't working"
    - Find the thread: **Incidents** → your alert → **Full page**. Its chat title starts with `[Sev1]`.
    - **In progress** means working. **Completed** means that turn ended, not that everything recovered.
    - The agent may fix several tiers but wait for your approval before changing a container image, and leave the alert open. Check what it did, then approve in the same thread and name the exact image.
    - Alerts can't take comments, so record progress in the thread. The agent only acknowledges the alert.
    - **Resolved** doesn't mean every tier recovered. Verify each one yourself, directly and through API Management.
    - No thread: check your plan settings and that the alert fired, then ask your facilitator.
    - Direct call returns 200 but the API Management call fails: look at the API edge.
    - More help: [Troubleshooting](../reference/troubleshooting.md)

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
