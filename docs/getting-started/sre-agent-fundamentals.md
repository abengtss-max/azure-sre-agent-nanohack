# Meet the SRE Agent

Azure SRE Agent is an AI teammate for running production on Azure. It investigates incidents, explains the likely cause with evidence and fixes them, with your approval or within limits you set.

## What it does

- Finds what broke and when, from metrics, logs, traces and recent changes.
- Investigates read-only before anyone touches production.
- Proposes a fix for you to approve, or acts on its own within your limits.
- Learns your runbooks and remembers past incidents.
- Builds live reports you can reload during an incident.
- Runs scheduled checks and responds to alerts.

## Two controls you’ll use all day

| Control | Options | What it decides |
|---|---|---|
| Permissions (Azure RBAC) | Reader | The level you pick; the agent’s real access is wider (see below) |
| Agent mode | Review or Autonomous | Whether it waits for your approval |

You start read-only and earn autonomy.

## What it can access in this lab

“Reader” is the name of the permission level you choose. The agent’s real access is wider, so judge autonomy by this list, not by the name:

| Where | What the agent can do |
|---|---|
| `rg-aetherion` | Read everything. Monitoring Contributor lets it change alert rules and monitoring settings. Its Kubernetes credential is cluster-admin on this cluster, so treat it as able to change anything in the cluster. |
| Your API Management instance | API Management Service Contributor, from Challenge 4: it can change API policies. |
| Your subscription | Monitoring Contributor, from Challenge 4, so it can acknowledge alerts. |
| Your own rights | None, unless you select **Grant permissions** on a card. Select **Cancel** instead. |

In Review mode the agent asks before supported Azure changes. The real guardrails are what you approve and the limits you set, not the role names.

[![The agent portal: the left menu used in every challenge, from Operations hub to Settings](../assets/howto/agent-portal-overview.png){ loading=lazy }](../assets/howto/agent-portal-overview.png)

!!! info "Review mode covers Azure changes"
    In Review mode, the agent asks before supported Azure changes. It doesn’t ask before every GitHub, MCP or sandbox action, so limit those tools separately.

## Your day with the agent

- Onboard it
- Investigate
- Recover with approval
- Recover on its own
- Lead a major incident
- Brief leadership

Optional extras come last: ground it in your runbooks, then build a subagent and a skill.

## Learn more

[Overview](https://learn.microsoft.com/en-us/azure/sre-agent/overview) · [Create and set up](https://learn.microsoft.com/en-us/azure/sre-agent/create-and-set-up) · [Live reports](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports) · [Permissions and agent modes](https://learn.microsoft.com/en-us/azure/sre-agent/permissions) · [Subagents](https://learn.microsoft.com/en-us/azure/sre-agent/sub-agents) · [Pricing and billing](https://learn.microsoft.com/en-us/azure/sre-agent/pricing-billing)

[Start Challenge 1](../challenges/01-onboard-and-baseline.md){ .md-button .md-button--primary }
