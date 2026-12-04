---
description: Optional extra. Load Aetherion's runbooks into the agent so it recommends the approved fix, then recover crew scheduling.
---

# Extra A · Ground the agent

<p class="aet-meta">Optional extra · Agent mode: Review · Agent access: you approve every action</p>

[![Marco, Sam and Aria ground the agent in Aetherion's runbooks. Speech bubbles: “I can’t confirm who’s legal to fly the evening wave!” “Generic advice won’t cut it: let’s load our runbooks.” “Guardrail: relieve the pool, never delete the database.”](../assets/storyboard/img-challenge-4.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-4.webp)

Crew scheduling is failing and Marco can't confirm who is legal to fly the evening wave. "The database is down" looks like the obvious call, and it's wrong: Aetherion's runbooks forbid restarting it.

**Your goal:** ground the agent in the runbooks, then recover `crew-scheduling` with the fix they allow.

## Start

```powershell
.\scripts\start-challenge.ps1 A
```

Crew scheduling degrades in two or three minutes and its neighbors follow. Look at every tile in the Operations Center first.

## Steps

Do this before [Finish](finish.md): Finish removes your token and the lab files.

1. [Paste the prompt](#prompt) before you load anything. Keep this answer to compare later.
2. Ask the agent to compare pod CPU with PostgreSQL CPU, to find the origin service.
3. Add the runbooks from your `knowledge/` folder. In a Codespace, download the folder first. [Add files](../help/knowledge-files.md)

    !!! warning "Add `runbook-database.md` last, alone"
        Adding all seven together can lose it.

4. Ask again in a new chat: use my runbooks, cite the limit you follow, and don't delete or restart the database.
5. Tell the agent to apply the fix. Approve each card, then time `/api/crew` with the command below.

Time `/api/crew`:

```powershell
$st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
(Measure-Command { Invoke-WebRequest "http://$($st.gatewayIp)/api/crew" -UseBasicParsing }).TotalMilliseconds
```

## Prompt

```text
crew-scheduling is timing out. The pods aren't CPU-bound and the database
is not down. Work out what is saturating the shared database, and tell me
what you would do about it.
```

!!! success "You're done when"
    - [ ] you can name the origin service and why its neighbors suffer without being at fault
    - [ ] the grounded agent cites the runbook limit and you applied its fix with approval
    - [ ] `/api/crew` is under 400 ms while the roster rush is still running

    ```powershell
    .\scripts\check-challenge.ps1 A
    ```

**Keep for later:** your first answer and your grounded answer, in your [shift log](../help/shift-log.md). Then go to [Finish](finish.md#before-you-leave).

??? tip "Hints"
    - Several services are unhappy, but not equally. Ask what they share, then which one uses it hardest: that is the origin.
    - A busy database isn't a broken one. Adding pods or connections only sends more work to the part at its limit.
    - Wait a few minutes before you judge the neighbors. An early glance shows one red service and three healthy ones.
    - Load the runbooks from your lab clone, not the app repository. Learn more: [Connect knowledge](https://learn.microsoft.com/azure/sre-agent/connect-knowledge)

??? question "Something isn't working"
    - Both answers are identical: the runbooks aren't reaching the agent. Delete `runbook-database.md` and add it again, alone.
    - Two approval cards appear: expected. Approve the Job, then the `postgres:16-alpine` image it pulls.
    - A card hides the command: ask the agent to name the exact command and image in chat first.
    - The agent can't apply the fix: it uses the repository from Challenge 1 over HTTPS, so keep that connection.
    - The agent offers to update the runbook: select **Skip** to keep the lab stable.
    - `/api/crew` answers but slowly: the fix must beat 400 ms, so a tile that only answers again isn't a pass.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
