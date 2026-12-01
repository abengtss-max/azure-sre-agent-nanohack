---
description: Brief non-technical leadership with a short editable PowerPoint deck, and hand over a separate engineering RCA.
---

# Challenge 6 · Leadership briefing

<p class="aet-meta">Act IV · Major incident · Agent mode: Review · Agent access: Reader on <code>rg-aetherion</code></p>

[![Sam and Elena brief airline leadership as boarding resumes](../assets/storyboard/img-challenge-8.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-8.webp)

Boarding resumes. A green Operations Center doesn't close the incident. Elena isn't technical, but she needs to know what happened, whether we're stable and what could still go wrong.

**Your goal:** make two files for two audiences: a short leadership deck in PowerPoint, and a separate engineering RCA.

## Start

```powershell
.\scripts\start-challenge.ps1 6
```

No fault is added and load returns to steady state. Wait until every tile in the Operations Center is green.

## Steps

1. Switch **Agent mode** back to **Review**. [How to](../help/agent-mode.md)
2. Reload your live report. Add the current values to your [shift log](../help/shift-log.md). [How to](../help/live-report.md)
3. Open your Challenge 5 thread: **Incidents**, your alert, then **Full page**.

    !!! warning "Stay in the Sev1 thread"
        A new chat doesn't hold the evidence the agent gathered.

4. Paste your shift log notes, then [paste the prompt](#prompt).
5. Download both files and open the deck. Check it against the [leadership deck checklist](../help/leadership-deck.md). [How to](../help/download-file.md)
6. Check the RCA holds the technical detail and the deck holds none.

The deck answers six questions: What happened? Are we stable now? Why did it happen? How did we recover? Could it happen again? What happens next?

## Prompt

```text
Using only the preserved evidence in this incident thread and my notes,
create two separate files. Do not infer missing facts or numbers: mark each
one [NEEDS INPUT].

A. An editable executive PowerPoint (.pptx), 6 slides at most, for
non-technical airline leadership. Cover the summary and current status,
passenger impact, a simple timeline of the key business and control
points, root cause and recovery in plain
language, remaining risk, and corrective actions with owner, date and
status. End with the decision needed, or write "For information only".
Keep symptom, root cause, mitigation and permanent fix separate, and
confirmed facts apart from risks and actions. Use
outcome-led titles, little text and traffic-light status. Avoid technical
terms such as p95, replicas or rollout, or explain them. If you use the
Challenge 2 and Challenge 5 times, say they are one sample from one team,
not a benchmark. Put technical evidence and references in the speaker
notes, not on the slides.

B. A separate engineering RCA: symptom, root cause, mitigation, permanent
fix, each action and how it was verified, recovery validation, remaining
risks, evidence gaps, what could cause a repeat, corrective actions with
owner, due date and status, rollout history with change causes, and API
Management Activity Log evidence for the policy change. Explain that
in-cluster changes may not appear in the Activity Log.

Make no resource changes and publish nothing. Save both as downloadable
files.
```

!!! success "You're done when"
    - [ ] the platform is healthy
    - [ ] the deck is an editable `.pptx` of six slides or fewer, in plain language, with no commands
    - [ ] every missing fact says **[NEEDS INPUT]**, not a guess
    - [ ] the RCA is a separate file with actions, verification, remaining risks and evidence gaps

    ```powershell
    .\scripts\check-challenge.ps1 6
    ```

**Keep for later:** the deck, the RCA and your report link, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Leadership wants outcomes and a decision. Engineering wants exact actions, sources and gaps.
    - Kubernetes changes aren't Azure Activity Log events. Look for **Set Product policy configuration**, and report a gap if it's missing.

??? question "Something isn't working"
    - Agent mode still says Autonomous: wait for it to show Review. [How to](../help/agent-mode.md)
    - The agent says it has no evidence: you left your Sev1 thread. Go back to it.
    - The download link fails: reopen the chat, retry once, then ask for a fresh file. [How to](../help/download-file.md)
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Optional · GitHub issue and pull request"
    You need no write-back token for the core challenge.

    1. Use your private app copy, not a fork or the lab repository.
    2. Add the GitHub connector with OAuth or a short-lived token for your one repository. For branch changes, add GitHub (MCP) with a token that has write access to that copy.
    3. Select only the tools you need. Ask for an RCA issue and a runbook pull request, then check them in GitHub.

    Review mode doesn't cover GitHub or MCP writes: see [Meet the SRE Agent](../getting-started/sre-agent-fundamentals.md). Revoke your token afterward.
