# Finish

## Before you leave: switch the agent off { #before-you-leave }

Do the extras first: they need your token and the lab files. Then switch these off:

- [ ] **Sev1 plan:** in **Triggers & response plans**, open your plan, set **Status** to **Off** and save.
- [ ] **Daily health check:** in **Automation** → **Scheduled tasks**, switch your task to **Off**.
- [ ] **Agent mode:** set it back to **Review** ([Switch mode](../help/agent-mode.md)).
- [ ] **GitHub token:** in GitHub, **Settings** → **Developer settings** → **Personal access tokens**, delete it.
- [ ] **Codespace:** stop or delete it on [your Codespaces page](https://github.com/codespaces).

Your facilitator removes your environment afterwards.

## What you can now do

<div class="grid cards" markdown>

-   __Investigate read-only__

    Find the cause with evidence.

-   __Use a live report__

    Create once, reload in every incident.

-   __Recover safely__

    With approval, or within your limits.

-   __Ground and extend__

    Runbooks, subagents and skills, in the extras.

-   __Close the loop__

    An RCA handover and a leadership briefing.

</div>

## What changed in your platform

Every incident today was an ordinary change made badly.

| Incident | What changed | How it was undone |
|---|---|---|
| Check-in slowdown | A “cache migration” pointed `booking` at a cache that never answers, so every read waited for a timeout | Restore the repository setting |
| Flight Ops dark | A release pinned `flight-ops` to an image tag that was never published | Set the published image (rollout undo can restore the bad tag) |
| Crew scheduling | The index behind the crew duty lookup went missing, so every request scanned the whole roster | Rebuild the index (your plan may have) |
| Baggage errors | A canary revision served the wrong API behind the same Service | Repair or remove the canary |
| Check-in at peak | A cost cut lowered the CPU limit for `booking` and pinned its replica count | Restore the limit and autoscaling |
| API front door | A backend override was published to the API Management product policy | Restore the default policy |

## Tell us how it went

Your answers open as a GitHub issue to review before sending. Don’t include tokens, keys or subscription IDs: the issue is public.

<form class="aet-feedback" data-repo="abengtss-max/azure-sre-agent-nanohack">
<label>Overall, how was it?
<select name="rating"><option value="">Choose</option><option>5 - Great</option><option>4 - Good</option><option>3 - OK</option><option>2 - Hard</option><option>1 - Poor</option></select></label>
<label>Which part slowed you down most?
<select name="slow"><option value="">Choose</option><option>Set up</option><option>Challenge 1</option><option>Challenge 2</option><option>Challenge 3</option><option>Challenge 4</option><option>Challenge 5</option><option>Challenge 6</option><option>An extra</option><option>Nothing</option></select></label>
<label>Which step or page confused you?
<input type="text" name="confusing" maxlength="200" placeholder="For example: Challenge 4, step 3"></label>
<label>How many minutes did you take in total?
<input type="number" name="minutes" min="0" max="900" placeholder="For example: 210"></label>
<label>What is the one thing to change?
<textarea name="change" rows="3" maxlength="800"></textarea></label>
<button type="submit" class="md-button md-button--primary">Review on GitHub</button>
</form>

<button class="aet-progress-reset" type="button">Reset progress</button>

## Where to go next

- [Azure SRE Agent documentation](https://learn.microsoft.com/en-us/azure/sre-agent/overview)
- [Permissions and agent modes](https://learn.microsoft.com/en-us/azure/sre-agent/permissions)
- [See all feedback and known issues](https://github.com/abengtss-max/azure-sre-agent-nanohack/issues)
