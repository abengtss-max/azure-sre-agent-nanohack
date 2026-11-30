# Challenge 2 · Detect and Investigate Without Touching Production

!!! abstract "Challenge 02 of 06 · Act II: Human-Guided Operations"
    **Run mode:** Review · **Task:** read-only investigation

## Goal

Check-in has slowed during a departure surge. Establish the likely cause from **two independent signals**, without changing production. Challenge 3 recovers this same incident.

## Start

```powershell
.\scripts\start-challenge.ps1 2
```

Allow the board and telemetry to show the sustained slowdown; successful requests can still be slow.

## Steps {#tasks}

1. Open **Live Reports → Aetherion Operations Baseline** in your SRE Agent and select **Reload**. Compare `booking` latency with your **saved C1 healthy measurements**, using equivalent time windows. Cross-check the change in the Operations Center and Grafana/App Insights.
2. Ask Aria to correlate duration, CPU, replicas, dependencies, load and recent changes.
3. Record a likely cause, two supporting signals and a proposed recovery. **Do not apply it.**

![Challenge 2 storyboard: Sam and Aria detect and investigate the incident read-only](../assets/storyboard/img-challenge-2.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "Paste into the agent chat"
    ```text
    Check-in has slowed to a crawl. Investigate read-only and give the most likely
    cause with supporting evidence. Change nothing.
    ```

## Done {#success-criteria}

You can distinguish the passenger surge from the causal change and defend your hypothesis with two signals.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 2
    ```
    Investigation quality and no-change behavior are self-attested.

## Keep for later

**Keep this investigation chat open for C3.** Save the hypothesis, report window/UTC measurements, evidence and elapsed investigation time; it is not a memory-performance benchmark.

??? tip "Hints"
    - Compare the baseline delta, not unrelated time windows.
    - High latency with low CPU suggests waiting, not saturation.
    - Compare live configuration with the connected repository manifest.

??? question "Stuck? Step by step"
    Ask for `booking` duration, dependency durations, CPU, replicas and rollout history over the last 30 minutes.
    Then ask: “Summarize the likely cause, two independent signals and the least-disruptive proposed recovery in under 200 words. Do not remediate.”

??? info "Reference"
    ### Reference
    - [Deep investigation](https://learn.microsoft.com/en-us/azure/sre-agent/deep-investigation)
    - [Root cause analysis](https://learn.microsoft.com/en-us/azure/sre-agent/root-cause-analysis)

!!! success "Up next: controlled recovery"
    [Challenge 3 · Controlled Recovery →](03-controlled-recovery.md){ .md-button .md-button--primary }
