---
description: Fix the booking fault you found, approve the change on the approval card and check that latency recovers.
---

# Challenge 3 · Controlled recovery

<p class="aet-meta">Agent mode: Review · Agent access: broader than Reader, writes only after you approve</p>

[![Sam, Aria and Elena run a controlled recovery. Speech bubbles: “Fix check-in, but do it safely.” “A change rolled out minutes ago. I can propose a reversible rollback for approval.” “Fix it, but ask me before you change anything.”](../assets/storyboard/img-challenge-3.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-3.webp)

Elena wants check-in restored safely. The incident from Challenge 2 is still open.

**Your goal:** fix the booking fault with your approval, then check the setting and the latency.

In Review mode the agent asks for your approval before supported Azure changes, such as this fix. It makes the change with its own access, not yours.

## Start

```powershell
.\scripts\start-challenge.ps1 3
```

No new fault is injected. Continue in your Challenge 2 chat.

## Steps

1. In your Challenge 2 chat, [paste the prompt](#prompt).

    !!! warning "The approval card appears only when the agent tries to make the change"
        It doesn't appear when the agent proposes a plan.

2. When the plan looks good, say "Apply the booking fix now."
3. When the approval card appears, check the command and the target. Then select **Approve action**. [Approve actions](../help/approve-action.md)
4. Check Booking & Check-in is green in the Operations Center. Then compare booking latency with your baseline in your live report. [Live reports](../help/live-report.md)

## Prompt

```text
Check-in is still slow. Compare the live booking deployment with the
repository and propose the smallest safe fix that restores it to what the
repository declares. Name the permission it needs. Change nothing yet.
```

!!! success "You're done when"
    - [ ] the booking setting matches the repository
    - [ ] booking latency is under 400 ms, near your baseline
    - [ ] you approved the change on the card

    ```powershell
    .\scripts\check-challenge.ps1 3
    ```

**Keep for later:** the approval time, the command and the measured recovery, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Restore what changed. Leave the cache and the database alone.
    - A new value is not a restore: the live setting should match what the repository declares.
    - Check the change history with `kubectl rollout history deploy/booking -n aetherion`. A fix can show the bad change’s cause text, so compare revision numbers and times.
    - Learn more: [Approve mitigations](https://learn.microsoft.com/azure/sre-agent/execute-mitigations)

??? question "Something isn't working"
    - You lost the Challenge 2 chat: use **Search chats and pages** and open your original investigation.
    - No approval card: ask the agent to apply the plan.
    - Access denied: read the error and ask your facilitator. Keep access narrow.
    - Latency still looks high: the 30-minute window includes the fault. Check a window that starts after the fix.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
