# Challenge 6 · Boarding Resumes: Brief Airline Leadership

!!! abstract "Challenge 06 of 06 · Act IV: Major Incident"
    **Run mode:** Review · **Core:** evidence and reporting

## Goal

Tell **Elena** what happened, what recovery achieved and what risk remains. A green board alone does not close the incident.

## Start

```powershell
.\scripts\start-challenge.ps1 6
```

No fault is added; load returns to steady state. Wait for a healthy board.

## Steps {#tasks}

1. Select **Settings → General → Agent mode → Edit → Review → Save**. Wait until General shows **Review**; the incident response plan has its own mode.
2. **Reload your saved SRE Agent Live Report** to confirm steady-state recovery against independent telemetry. Preserve its current UTC readings alongside the original C1 measurements, hypothesis, actions and service/edge evidence; saved report versions are not historical snapshots.
3. In a **new normal chat**, supply your preserved incident evidence. Produce a concise **leadership briefing** and a separate **engineering RCA handover**.
4. Include rollout history/change causes and the APIM policy's **Azure Activity Log** evidence; distinguish missing evidence from “no change.”
5. Render a **downloadable PDF with an incident-timeline chart** in the agent's Python sandbox; open it and check its contents.

![Challenge 6 storyboard: Sam and Elena brief airline leadership as boarding resumes](../assets/storyboard/img-challenge-8.webp){ .story-panel loading=lazy }

## Prompt {#suggested-prompt}

!!! quote "Paste into the agent chat"
    ```text
    Use today's preserved evidence to create (1) a short, impact-first leadership
    briefing: impact, root cause, recovery, risk and lessons; and (2) an engineering
    RCA: actions, verification, remaining risks, rollout history and APIM Activity
    Log evidence. Separate symptom, cause, mitigation and permanent fix. Render
    the briefing as a downloadable PDF with an incident-timeline chart.
    Make no resource changes or external publications.
    ```

## Done {#success-criteria}

Healthy platform; defensible briefing and RCA; **opened, readable PDF with a timeline**. State timing/cost uncertainties, not invented benefits.

## Check

!!! success "Verify your work"
    ```powershell
    .\scripts\check-challenge.ps1 6
    ```
    Platform checks are objective; reporting/PDF quality is self-attested. GitHub work is **optional**.

## Keep for later

Retain the PDF, RCA, native report link and timestamped evidence for the next on-call. A report link does not grant access or freeze its data. C2 investigation and C5 recovery times are different tasks, not causal proof of memory savings.

??? tip "Hints"
    - Leadership wants impact; engineering needs exact actions, sources and residual risks.
    - Kubernetes workload changes are not Azure Activity Log events. Query the APIM event within your subscription and app scope.
    - Open the named PDF file button in the original reporting chat. If it fails, request a fresh file and verify it again.

??? question "Stuck? Step by step"
    1. Open **Settings → General**. Beside **Agent mode**, select **Edit**,
       choose **Review**, then **Save**. Saving is asynchronous: the editor can
       close while General still says **Autonomous**, with editing disabled
       and a change notification in progress. Wait for **Review**; do not
       repeatedly save, change permissions/model or assume the change failed.
    2. Select **New chat** after the saved mode is visible. The C5 incident
       conversation belongs to a separately configured response plan; changing
       the parent mode does not establish that incident conversation's mode.
       Supply the C5 incident summary, UTC readings, exact actions, approvals,
       residual failures and known evidence gaps. Label copied observations
       separately from newly queried data.
    3. Ask for an under-one-page briefing without Kubernetes jargon, then a
       technical handover with exact sources. For the APIM policy, look for
       **Set Product policy configuration**; report an evidence gap if it
       cannot be retrieved. An Activity Log entry alone does not provide the
       policy's XML diff.
    4. Request Python-sandbox PDF rendering with a timeline. Wait for the
       completed reply, then select its **named PDF file button**. The portal
       supplies the conversation context needed for the download; a copied
       relative `/api/files/...` link is not a standalone URL.
    5. Open the downloaded PDF. Check every page for readable text, an
       unclipped timeline, UTC labels and honest exact/approximate times.
       Preserve the separate engineering handover too. If the file button
       fails, reopen this same reporting chat and retry it once, then ask for
       a fresh file. Do not treat a file-route error as permission to broaden
       access or paste an authentication token.

??? note "Optional · GitHub issue and pull request"
    Core completion needs **no write-back token**.
    1. Use **your private template app copy**, not a fork or the lab repo.
    2. Add the **GitHub Connector** for an RCA issue: OAuth or a short-lived, selected-repository fine-grained PAT with Issues/Pull requests write access.
    3. For branch/file changes, add **GitHub (MCP)** with Streamable-HTTP and its prefilled URL. This path requires a PAT; grant **Contents, Issues and Pull requests: Read and write** only on your copy. An organization may require approval.
    4. Select only necessary tools, within the agent's shared tool limit. Ask for an RCA issue and a PR improving the runbook, then verify them in GitHub.

    **Review mode is not a universal GitHub/MCP/sandbox approval barrier.** Restrict token and tool permissions/policies, explicitly approve the intended publication workflow, inspect the destination/content, and revoke the temporary token afterward. Never paste credentials into prompts or commit them.

??? info "Reference"
    ### Reference
    - [Connect source code](https://learn.microsoft.com/en-us/azure/sre-agent/connect-source-code)
    - [MCP connectors](https://learn.microsoft.com/en-us/azure/sre-agent/mcp-connectors)

!!! success "NanoHack complete"
    [Finish: you kept Aetherion flying →](finish.md){ .md-button .md-button--primary }
