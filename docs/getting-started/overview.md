# You are the new reliability team for a global airline platform

![Aetherion AirOps Global Operations Center: Sam and the Aria SRE agent at the start of a shift, every service healthy](../assets/storyboard/img-intro-0.webp){ .story-panel loading=lazy }

Aetherion AirOps is a fictional, Tier 0 airline operations platform running on
Microsoft Azure. It is the digital backbone of a global carrier's day-to-day
flying: it runs flight operations and dispatch, crew scheduling, passenger
booking and check-in, baggage tracking, aircraft telemetry ingestion, and the
airport and operational dashboards that controllers watch during every shift.

The platform is **Tier 0** because when it degrades, aircraft do not move on
time. A slow check-in service strands passengers at the gate. A crew-scheduling
outage stops duty managers from confirming who is legal to fly. A dark flight
board removes the operational picture an entire operations center depends on.
The impact is measured in delayed departures, missed connections, stranded
baggage, service-level breaches, and reputational damage.

Today you join Aetherion AirOps as its new Site Reliability Engineering team. You
will run a shift inside the Global Operations Center, take a series of real
incidents as they unfold, and use **Azure SRE Agent** to investigate, recommend and
recover — with you deciding what it is allowed to do, and when. The guardrails are
the same ones a real airline would insist on.

> This is an operational and business platform built for learning. It is **not**
> safety-of-flight avionics and it does not control real aircraft. Every fault in
> this NanoHack is deliberately injected and fictional.

---


## Who you'll be working with

You share the Operations Center with four others. You meet them as the day
brings them in — you don't need to remember them now.

<div class="grid cards cast-cards" markdown>

-   ![Sam Rivera](../assets/cast/sam.webp){ .cast-portrait loading=lazy }

    __Sam Rivera__ · Reliability engineer

    ---

    **This is you.** Your first week in Aetherion's Global Operations Center,
    walking into a shift that will not stay quiet. Every operational decision
    today is yours to make.

-   ![Aria](../assets/cast/aria.webp){ .cast-portrait loading=lazy }

    __Aria__ · Azure SRE Agent

    ---

    **Your AI teammate for the shift.** The hologram beside you in every scene
    *is* the Azure SRE Agent. Treat it like a new SRE joining the team: in
    Challenge 1 you onboard it, scope what it can see, and decide what it is
    allowed to do.

-   ![Elena Vasquez](../assets/cast/elena.webp){ .cast-portrait loading=lazy }

    __Elena Vasquez__ · Operations director

    ---

    Answers for the airline. Wants incidents resolved *safely*, with a human in
    the loop, and expects them explained in business terms afterwards.

-   ![Marco Bianchi](../assets/cast/marco.webp){ .cast-portrait loading=lazy }

    __Marco Bianchi__ · Crew duty manager

    ---

    Runs the crew desk. When crew scheduling degrades, Marco cannot verify which
    crew are rested, qualified and legal to fly — and aircraft do not depart
    without that answer.

-   ![Priya Nair](../assets/cast/priya.webp){ .cast-portrait loading=lazy }

    __Priya Nair__ · FinOps analyst

    ---

    Watches what the platform *and* the agent cost. Autonomy only counts as a win
    if it improves outcomes without turning into runaway spend.

</div>

That spread is deliberate. Whether an agent earns a place in production is never
just an operator's call — it is decided by **execution**, **governance**,
**business continuity** and **cost** together. You will hear from all four today.

---


## The shift ahead: challenge map

Read down the list and you are also reading the agent's arc: it starts read-only
and supervised, then recovers under your approval, and only then is trusted to
act on its own — still inside limits you set.

| # | Challenge | What you practice |
|---|-----------|-------------------|
| 1 | Onboard the Agent and Establish the Baseline | Connect the agent, record a healthy baseline, create your native Live Report and schedule a daily health check |
| 2 | Detect and Investigate Without Touching Production | Detect a symptom, then read-only telemetry/log correlation and a defensible hypothesis |
| 3 | Controlled Recovery | Human-approved remediation of the check-in incident |
| 4 | Autonomous Recovery and Sev1 Plan | Let the agent fix a bounded incident on its own, then arm the Sev1 response plan |
| 5 | Final Incident: Restore Global Check-In Before Peak Departure | End-to-end multi-fault response as incident commander |
| 6 | Boarding Resumes: Brief Airline Leadership | Incident summary and leadership handover |

Optional extras if you finish early: **Extra A** (give the agent Aetherion's operational
knowledge) and **Extra B** (a specialist subagent and a reusable skill).

---


## How the day works

The challenges form **one continuous storyline**, not a set of unrelated
tutorials. Each challenge begins where the last one ended: the baseline you
capture early is the evidence you compare against later; your saved SRE Agent
Live Report is reloaded for current measurements, not mistaken for that historical
baseline; the permissions you
reason about become the approvals you rely on; the autonomy you earn and the Sev1
plan you arm are what meet you in the final incident.

Follow the narrative order: C3 continues C2, and C5 needs C4's response plan.
The scripts do **not** enforce a linear lock. Browser progress is a separate,
manual checklist, not proof that live validation passed. Drive each challenge with:

```powershell
.\scripts\start-challenge.ps1 <N>
.\scripts\check-challenge.ps1 <N>
```

- `start-challenge.ps1` injects the incident (or sets up a configuration
  exercise) **without telling you the root cause**. That is your job to find.
- `check-challenge.ps1` verifies the real end state against the live cluster and
  API Management, with labelled self-attestations where needed. A symptom-only or "wait it
  out" fix will not pass. The underlying fault must genuinely be cleared.

**Work from evidence.** Each challenge gives you the scenario, the business
stakes, the signals you can inspect, the guardrails, and progressive hints,
which is enough to investigate and solve it yourself. Start read-only and use the least
privilege that gets the job done. Review gates supported Azure mitigations, not
every external GitHub/MCP/sandbox write; restrict those tools separately.
Verify recovery with
telemetry after every change, and preserve the evidence you will need for the
incident summary at the end of the shift.

**Use the agent to do the work; use `kubectl` to check the agent.** You have a
terminal, and some of these incidents would be faster to fix by hand. Resist it.
The point of the day is to find out where an agent earns its place and where it
doesn't, and you learn nothing about that by racing it. Where a challenge does ask
you to run something directly, it is to verify a claim the agent made — auditing an
agent through the agent tells you nothing.

Challenges 2 and 3 are **one ongoing incident**: detection and read-only
investigation, then controlled recovery.

---

!!! success "Your shift starts now"
    The board is green, Aria is waiting, and nothing is on fire yet. Go and find
    out what *healthy* looks like before something isn't.

    [Start Challenge 1 →](../challenges/01-onboard-and-baseline.md){ .md-button .md-button--primary }
