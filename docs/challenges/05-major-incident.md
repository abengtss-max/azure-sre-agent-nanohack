---
description: Check what your Sev1 plan already did, then lead the recovery of Flight Ops, Crew Scheduling, Booking & Check-in and the API front door.
---

# Challenge 5 · Final major incident

<p class="aet-meta">Agent mode: Autonomous (your Sev1 plan) · Agent access: what your plan and limits allow</p>

[![Sam, Aria and Elena restore global check-in before peak departure. Speech bubbles: “Triage by business impact: restore in order.” “Get us flying before peak departure.” “Sev1 plan triggered automatically. Here’s the ranked list.”](../assets/storyboard/img-challenge-7.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-7.webp)

Restore global check-in before peak departure. Flight Ops, Crew Scheduling, Booking & Check-in and the API front door are failing, and your Sev1 plan has already woken the agent.

**Your goal:** check what the agent already did, then lead the rest of the recovery.

## Start

Check that your Sev1 plan from Challenge 4 is still the only plan and is On ([settings](04-autonomous-recovery.md#part-b-prepare-the-sev1-plan)).

```powershell
.\scripts\start-challenge.ps1 5
```

The script waits for any earlier alert of yours to clear. Give the faults a few minutes to settle.

## Steps

1. Open **Incidents**, select your alert, then **Full page**. Pick the row created today: its title starts with `[Sev1]`. Work in this thread.
2. [Paste the prompt](#prompt). Check each action against the change history. which one can’t be undone exactly? [Check yourself](../help/verify-yourself.md)
3. Ask what is still broken with the [follow-up prompt](#follow-up-prompt). **Completed** only means the turn ended.
4. Approve in the same thread, naming that exact image and nothing else.
5. In your terminal, compare the direct call with the API Management call:

    ```powershell
    $st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
    (Invoke-WebRequest "http://$($st.gatewayIp)/api/status" -SkipHttpErrorCheck).StatusCode
    (Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
        -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
        -SkipHttpErrorCheck).StatusCode
    ```

    !!! warning "Green doesn't mean the API works"
        The Operations Center skips API Management.

6. Check the tiles in your Operations Center, then reload your live report. Write the UTC time and values in your shift log. [Live reports](../help/live-report.md)

## Prompt

```text
You picked this incident up before I did. My limits: make only reversible
changes inside rg-aetherion, never delete a data resource, and tell me how
to roll back each change. List every unattended action and how I can verify
it. What remains broken, what should I fix first, and which earlier evidence
or runbooks apply?
```

Follow-up prompt:
{ #follow-up-prompt }

```text
What is still broken, in order of passenger impact? For each, give the
evidence and the smallest reversible fix. An image change must name the exact
image and wait for my approval.
```

!!! success "You're done when"
    - [ ] every service answers (it can still be slow at peak)
    - [ ] the services run their normal versions and capacity
    - [ ] Crew Scheduling answers in under 800 ms
    - [ ] the API returns 200 through API Management
    - [ ] your Sev1 alert fired during this challenge

    ```powershell
    .\scripts\check-challenge.ps1 5
    ```

**Keep for later:** the thread link, your action audit, the service evidence and the recovery time, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Restore the layer that changed, not a workaround.
    - Fixing the API front door can reveal hidden problems.

??? question "Something isn't working"
    - **In progress** means working. If the agent seems stuck, ask it for its current step.
    - Alerts can't take comments, so record progress in the thread. The agent only acknowledges the alert.
    - **Resolved** doesn't mean every service recovered. Verify each one yourself, directly and through API Management.
    - No thread: check your plan settings and that the alert fired, then ask your facilitator.
    - Direct call returns 200 but the API Management call fails: look at the API front door.
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Incident timeline (fictional scenario)"
    | Time | Event |
    |---|---|
    | 18:07 | Flight release changes |
    | 18:12 | Check-in slows |
    | 18:14 | Crew times out |
    | 18:17 | Flight Ops dark |
    | 18:21 | API front door fails |
    | 18:23 | Sev1 triggers the agent |
    | 18:25 | You take incident command |
