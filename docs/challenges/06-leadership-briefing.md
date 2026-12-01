---
description: Tell leadership what happened, what fixed it and what could still go wrong, and hand over an RCA with a PDF briefing.
---

# Challenge 6 · Leadership briefing

<p class="aet-meta">Act IV · Major incident · Agent mode: Review · Agent access: Reader on <code>rg-aetherion</code></p>

[![Sam and Elena brief airline leadership as boarding resumes](../assets/storyboard/img-challenge-8.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-8.webp)

Boarding resumes. A green Operations Center doesn't close the incident: Elena needs to know what happened and what risk remains.

**Your goal:** brief leadership and hand over an RCA.

## Start

```powershell
.\scripts\start-challenge.ps1 6
```

No fault is added and load returns to steady state. Wait until every tile in the Operations Center is green.

## Steps

1. Switch **Agent mode** back to **Review**. [How to](../help/agent-mode.md)
2. Reload your live report. Add the current values to your [shift log](../help/shift-log.md). [How to](../help/live-report.md)
3. Start a new chat and paste your shift log notes.
4. [Paste the prompt](#prompt).
5. Open the PDF and check every page. [How to](../help/download-file.md)

A good briefing answers five questions: What happened? Who was affected, and for how long? What fixed it? What could still go wrong? What will we change?

## Prompt

```text
Use my notes to write (1) a short, impact-first leadership briefing: impact,
cause, recovery, risk and lessons; and (2) an engineering RCA: actions,
verification, remaining risks, rollout history and API Management Activity
Log evidence. Separate symptom, cause, fix and permanent fix. Render the
briefing as a downloadable PDF with an incident timeline chart. Make no
resource changes and publish nothing.
```

!!! success "You're done when"
    - [ ] the platform is healthy
    - [ ] the briefing and the RCA answer the five questions
    - [ ] the PDF opens, reads well and has a timeline

    ```powershell
    .\scripts\check-challenge.ps1 6
    ```

**Keep for later:** the PDF, the RCA and your report link, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Leadership wants impact. Engineering wants exact actions, sources and remaining risks.
    - Kubernetes changes aren't Azure Activity Log events. Look for **Set Product policy configuration** instead, and report a gap if it's missing.
    - Say what you know, what you estimate and what's missing.

??? question "Something isn't working"
    - Agent mode still says Autonomous after you save: wait for it to show Review. [How to](../help/agent-mode.md)
    - The PDF button fails: reopen the same chat and retry once, then ask for a fresh file. [How to](../help/download-file.md)
    - The timeline is clipped or missing UTC labels: ask the agent to fix it, then check again.
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Optional · GitHub issue and pull request"
    You need no write-back token for the core challenge.

    1. Use your private app copy, not a fork or the lab repository.
    2. Add the GitHub connector with OAuth or a short-lived token for your one repository. For branch changes, add GitHub (MCP) with a token that has write access to that copy.
    3. Select only the tools you need. Ask for an RCA issue and a runbook pull request, then check them in GitHub.

    Review mode doesn't cover GitHub or MCP writes: see [Meet the SRE Agent](../getting-started/sre-agent-fundamentals.md). Revoke your token afterward.
