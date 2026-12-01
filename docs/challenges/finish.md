# Finish

!!! success "NanoHack complete"
    You onboarded a read-only agent, fixed an incident with approval, let the agent recover on its own, led a major incident it had already started on, and briefed leadership.

## What you can now do

<div class="grid cards" markdown>

-   __Investigate read-only__

    Find the cause, with evidence, before touching production.

-   __Use a live report__

    Create it once and reload it in every incident.

-   __Recover safely__

    With your approval, or within limits you set.

-   __Ground and extend__

    Runbooks, subagents and skills, in the extras.

-   __Close the loop__

    An RCA handover and a leadership briefing.

</div>

## What changed in your platform

Every incident today was an ordinary change made badly.

| Incident | What changed | How it was undone |
|---|---|---|
| Check-in slowdown | A “cache migration” pointed `booking` at a cache that never answers, so every read waited for a timeout | Remove the override |
| Flight board dark | A release pinned `flight-ops` to an image tag that was never published | `kubectl rollout undo` |
| Crew scheduling | The index behind the crew duty lookup went missing, so every request scanned the whole roster | Rebuild the index, with approval |
| Baggage errors | A canary revision served the wrong API behind the same Service | Remove the bad revision |
| Check-in at peak | A cost cut lowered the CPU limit for `booking` and pinned its replica count | Restore the limit and autoscaling |
| API front door | A backend override was published to the API Management product policy | Restore the default policy |

## Your environment

Your facilitator removes your environment after the session. Don’t run teardown yourself, and revoke any GitHub token you created.

<button class="aet-progress-reset" type="button">Reset progress</button>

## Where to go next

- [Azure SRE Agent documentation](https://learn.microsoft.com/en-us/azure/sre-agent/overview)
- [Permissions and agent modes](https://learn.microsoft.com/en-us/azure/sre-agent/permissions)
- [Share feedback on GitHub](https://github.com/abengtss-max/azure-sre-agent-nanohack)
