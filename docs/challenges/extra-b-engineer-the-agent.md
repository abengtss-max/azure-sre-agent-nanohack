---
description: Optional extra. Build a read-only AKS specialist subagent with only the tools it needs, then encode the crew recovery as a skill.
---

# Extra B · Engineer the agent

<p class="aet-meta">Optional extra · Agent mode: Review · Agent access: builder work, no incident to fix</p>

[![Sam and Aria engineer a specialist subagent and reusable skill](../assets/storyboard/img-challenge-5.webp){ .story-banner loading=lazy }](../assets/storyboard/img-challenge-5.webp)

The platform is stable, so it's a good time to invest in tooling. You've repeated the same Kubernetes triage and the same crew recovery. Make both reusable.

**Your goal:** build an AKS specialist subagent with only the tools it needs, then encode the crew recovery as a skill.

## Start

```powershell
.\scripts\start-challenge.ps1 B
```

No fault is injected, so the Operations Center stays green while you build.

## Steps

1. In your lab clone, read `agents/aks-triage.agent.yaml` and `skills/crew-query-path-recovery/SKILL.md`. Ask the agent why these eight tools, and not the other 46.
2. Create the `aks-triage` subagent from the **YAML** tab, not the Form. [How to](../help/subagent.md)
3. Check it has the kubectl read tool, not the write tool.

    !!! warning "Ask for the subagent by name"
        "Act as my AKS specialist" only plays a persona. Ask for `aks-triage` by name.

4. [Paste the prompt](#prompt) and check the thread shows **Parallel subagent execution**.
5. Create the skill `crew-query-path-recovery` from the whole `SKILL.md` file. [How to](../help/skill.md)
6. Decide which agent should own the skill, and write why in your shift log.

## Prompt

```text
Delegate this to your aks-triage subagent rather than handling it yourself.
Triage pod status, events, rollout history and dependency health for the
aetherion namespace, and return a scoped health assessment with likely
causes and evidence. Tell me which agent produced the answer.
```

!!! success "You're done when"
    - [ ] `aks-triage` has a deliberate tool set, with the kubectl read tool present and the write tool absent
    - [ ] you invoked it by name and its triage is useful
    - [ ] the skill captures the recovery with its limits and loads
    - [ ] you can say which agent owns the skill, and why

    ```powershell
    .\scripts\check-challenge.ps1 B
    ```

**Keep for later:** your tool list and who owns the skill, in your [shift log](../help/shift-log.md).

??? tip "Hints"
    - Why these eight tools: read-only kubectl and Azure CLI, metrics, logs and activity log queries, workspace search, and incident knowledge and memory. The write tool is left out on purpose.
    - Decide the specialist's remit in one sentence first. Tools are enforced. Instructions are only advice.
    - Encode why not in the skill: "Crew is slow, add replicas" would do harm here.
    - A skill belongs to the agent with both the remit and the tools to run it. Name the skill when you want it used.

??? question "Something isn't working"
    - The canvas shows `Inherits 46 tools`: selecting tools replaces the inherited set, so list all eight.
    - Some tools are missing from the Form: four come from the built-in MCP server. Use the **YAML** tab.
    - The agent adopts a persona instead of delegating: ask for the subagent by name.
    - The skill isn't used: name it in your request.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
