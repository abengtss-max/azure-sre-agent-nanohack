---
description: Find the likely cause of the slow check-in from two signals, without changing anything in Azure.
---

# Challenge 2 · Detect and investigate

<p class="aet-meta">Agent mode: Review · Agent access: broader than Reader</p>

[![Sam and Aria investigate the slow check-in read-only. Speech bubbles: “Is check-in slow because something broke, or just busy?” “Read-only. Let’s correlate latency with CPU and replicas first.”](../assets/storyboard/img-challenge-2.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-2.webp)

Check-in has slowed during a departure surge. Challenge 3 fixes this same incident.

**Your goal:** find the likely cause from two signals, without changing production.

## Start

```powershell
.\scripts\start-challenge.ps1 2
```

Wait a few minutes until the Operations Center shows the slowdown. Most booking requests succeed but slowly, and a few time out at the gateway, so the error rate can still look close to zero.

## Steps

1. Open your Operations Center and note which service tile isn't green. [Operations Center](../help/operations-center.md)
2. Reload your live report and compare booking latency with the baseline in your [shift log](../help/shift-log.md). [Live reports](../help/live-report.md)
3. Start a new chat and [paste the prompt](#prompt).
4. Ask the agent which two signals best support its answer.
5. Write the likely cause, the two signals and a proposed fix in your shift log. Don't apply the fix.

## Prompt

```text
Check-in has slowed to a crawl. Investigate read-only. Correlate duration,
CPU, replicas, dependencies, load and recent changes, then give the most
likely cause with supporting evidence. Change nothing.
```

!!! success "You're done when"
    - [ ] your shift log has the likely cause, two signals and a proposed fix
    - [ ] you approved nothing, so nothing in Azure changed

    ```powershell
    .\scripts\check-challenge.ps1 2
    ```

**Keep for later:** the likely cause and your two signals, in your [shift log](../help/shift-log.md). Keep this chat open: Challenge 3 continues in it.

??? tip "Hints"
    - Compare the change from your baseline, not unrelated time windows.
    - High latency with low CPU points to waiting, not saturation.
    - Compare the live configuration with the manifest in your connected repository.
    - Cross-check the change in the Operations Center and Application Insights. [Find your links](../help/find-your-links.md)
    - Learn more: [Deep investigation](https://learn.microsoft.com/azure/sre-agent/deep-investigation) · [Root cause analysis](https://learn.microsoft.com/azure/sre-agent/root-cause-analysis)

??? question "Something isn't working"
    - The agent gives vague answers: ask for booking duration, dependency durations, CPU, replicas and rollout history over the last 30 minutes.
    - The report still looks healthy: new data can take a few minutes to appear. Reload again.
    - The agent offers to change something: say "Change nothing" and ask for a proposal only.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
