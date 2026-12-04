---
description: Brief non-technical leadership with a short editable PowerPoint deck, and hand over a separate engineering RCA.
---

# Challenge 6 · Leadership briefing

<p class="aet-meta">Agent mode: Review · Agent access: broader than Reader</p>

[![Sam and Elena brief airline leadership as boarding resumes. Speech bubbles: “Impact, root cause, recovery, and what we’ll do differently.” “Clear enough for the board. Well flown.”](../assets/storyboard/img-challenge-8.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-8.webp)

Boarding resumes, but a green Operations Center doesn't close the incident. Elena isn't technical: she needs to know what happened, whether we're stable and what could still go wrong.

**Your goal:** make two finished files for two audiences: a short leadership deck in PowerPoint, and a separate engineering RCA. They build on Challenges 2 to 5: the evidence is already in your Sev1 thread.

## Start

```powershell
.\scripts\start-challenge.ps1 6
```

No fault is added and load returns to steady state. Wait until every tile in the Operations Center is green.

## Steps

1. Switch **Agent mode** back to **Review**. [Switch mode](../help/agent-mode.md)
2. Reload your live report. Add the current values to your [shift log](../help/shift-log.md). [Live reports](../help/live-report.md)
3. Open your Challenge 5 thread: **Incidents**, your alert, then **Full page**.

    !!! warning "Stay in the Sev1 thread"
        A new chat doesn't hold the evidence the agent gathered.

4. [Paste the prompt](#prompt). It is complete: you add nothing.
5. Download both files and open the deck. Check it against the [leadership deck checklist](../help/leadership-deck.md). [Download files](../help/download-file.md)
6. Check the RCA holds the technical detail and the deck holds none.

## Prompt

```text
Write the close-out for the major incident in this thread, for Aetherion
AirOps airline leadership and for the engineers who take over. Use only
the evidence in this thread, plus read-only Activity Log queries. Never
invent a figure, time or cause. If
something was not measured, say so once, in plain words, instead of using
a placeholder. Make no resource changes and publish nothing.

Create two separate files and save both as downloads.

1. A leadership deck: an editable PowerPoint (.pptx) of 6 slides for
non-technical executives. Answer in order: what happened and the passenger
impact; are we stable now; why it happened; how we recovered, with a
simple timeline of the key moments; could it happen again; what happens
next. Use outcome-led titles, plain language, little text and traffic-light
status. Keep symptom, root cause, recovery and permanent fix separate, and
facts apart from risks and actions. Show each corrective action with a
proposed owner (a team) and a proposed target date within 30 days. End
with the decision you ask leadership to make, or "For information only".
No placeholders, commands or technical terms such as p95, replicas or
rollout on the slides. Put the technical evidence in the speaker notes.

2. A complete engineering RCA handover: symptom, root cause, mitigation,
permanent fix, and the remediation steps. For each fault, give the numbered
steps taken to recover, in order, each with the change made, how it was
verified and how to roll it back. Then give the numbered steps still needed
to remediate it permanently, each with an owner, due date, status and the
check that proves it worked. Also cover recovery validation, remaining
risks, evidence gaps, what could cause a repeat, rollout history with
change causes, and API Management Activity Log evidence for the policy
change. Explain that in-cluster changes may not appear in the Activity Log.

Don't use the Challenge 2 and Challenge 5 exercise times unless you say they
are one sample from one team, not a benchmark.
```

!!! success "You're done when"
    - [ ] the platform is healthy
    - [ ] the deck is an editable `.pptx` of six plain-language slides with no commands or placeholders, ending in a decision
    - [ ] nothing is invented: what wasn't measured is said once, in words, and each action has a proposed owner and date
    - [ ] the RCA is a separate file with ordered remediation steps, verification, rollback, remaining risks and evidence gaps

    ```powershell
    .\scripts\check-challenge.ps1 6
    ```

**Keep for later:** the deck, the RCA and your report link, in your [shift log](../help/shift-log.md).

**Finished early?** Do the [extras](extra-a-ground-the-agent.md) before [Finish](finish.md): it asks you to remove what they need.

??? tip "Hints"
    - Leadership wants outcomes and a decision. Engineering wants exact actions, sources and gaps.
    - Kubernetes changes aren't Azure Activity Log events. Look for **Set Product policy configuration**, and report a gap if it's missing.

??? question "Something isn't working"
    - Agent mode still says Autonomous: wait for it to show Review. [Switch mode](../help/agent-mode.md)
    - The agent says it has no evidence: you left your Sev1 thread. Go back to it.
    - The download link fails: reopen the chat, retry once, then ask for a fresh file. [Download files](../help/download-file.md)
    - More help: [Troubleshooting](../reference/troubleshooting.md)

??? note "Optional · GitHub issue and pull request"
    You need no write-back token for the core challenge.

    1. Use your private app copy, not a fork or the lab repository.
    2. Add the GitHub connector with OAuth or a short-lived token for your one repository. For branch changes, add GitHub (MCP) with a token that has write access to that copy.
    3. Select only the tools you need. Ask for an RCA issue and a runbook pull request, then check them in GitHub.

    Review mode doesn't cover GitHub or MCP writes: see [Meet the SRE Agent](../getting-started/sre-agent-fundamentals.md). Revoke your token afterward.
