# Challenge 3 · Controlled Recovery

!!! abstract "Challenge 03 of 06 · Act II: Human-Guided Operations"
    **Run mode:** Review · **Task:** human-approved Azure recovery

## Goal

**Elena Vasquez** wants check-in restored safely. Recover the **still-open C2 incident**, then verify the actual setting and latency.

## Start

```powershell
.\scripts\start-challenge.ps1 3
```

No new fault is injected. Continue your **C2 investigation chat**.

## Steps {#tasks}

1. Request a concrete, least-disruptive plan and the permission each action needs.
2. Keep **Review** mode. Once satisfied, say **“Apply the booking remediation now.”**
3. Read the attempted command, target and credential information, then **Approve action**. Grant a narrow app-scope permission only if the actual authorization failure requires it.
4. Compare configuration with the repository. **Reload your saved SRE Agent Live Report** and compare latency with the timestamped C1 baseline; cross-check independent telemetry.

![Challenge 3 storyboard: Sam, Aria and Elena run a controlled recovery](../assets/storyboard/img-challenge-3.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "Paste into the C2 chat"
    ```text
    Check-in is still slow. Propose the least-disruptive fix and name its required
    permission. Do not change anything yet.
    ```

!!! warning "A plan is not an approval card"
    The card appears **when an Azure write is attempted**, not when a plan is proposed.
    Review does not automatically gate every GitHub, MCP or sandbox write; those need separate tool permissions/policies.

## Done {#success-criteria}

The altered setting matches the declared baseline; `booking` latency recovers without compensating around the fault.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 3
    ```

## Keep for later

Save the approval card/time, command, credential evidence, rollout and measured recovery. Label any unverified execution principal explicitly.

??? tip "Hints"
    - Restore what changed; do not restart the cache or alter the database.
    - Ask Aria to compare the deployment with the repository, not invent a setting.

??? question "Stuck? Step by step"
    - Lost the C2 chat: **Search chats and pages** → select your original investigation. Do not start a fresh remediation chat.
    - No card: explicitly request application of the agreed remediation.
    - In the tested remove-override flow, expand **Execute kubectl set command** and inspect the target, exact command and **RunKubectlWriteCommand** details. Select **Approve action**, not a persistent auto-approval option. Check **Completed**, then verify the rollout and configuration.
    - The card can say **Agent permissions** without identifying the Kubernetes principal. A kubeconfig user label or tool executor ID is not proof of that principal; see [approval and identity evidence](../getting-started/portal-walkthrough.md#h-write).
    - A denied write: inspect the specific authorization failure, rather than widening to subscription access. An unsupported `kubectl auth` preflight is not itself a denied remediation.
    - A recovered service can still have a high **30-minute p95** because the window includes the fault. Check the service trend and a timestamped, wholly post-rollout telemetry window, allowing for ingestion delay. Do not repeat a successful write just to make a tile green.
    - Preserve the actual approval card/time. The agent's tool response may not expose the separate UI approval; its omission does not prove that the action ran ungated.
    - Audit `kubectl rollout history deploy/booking -n aetherion`; missing change causes are an engineering lesson, not evidence of a human actor.

??? info "Reference"
    ### Reference
    - [Approve mitigations](https://learn.microsoft.com/en-us/azure/sre-agent/execute-mitigations)
    - [Roles and permissions](https://learn.microsoft.com/en-us/azure/sre-agent/manage-permissions)

!!! success "Up next: bounded autonomy"
    [Challenge 4 · Autonomous Recovery →](04-autonomous-recovery.md){ .md-button .md-button--primary }
