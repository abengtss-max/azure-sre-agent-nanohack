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
| Permissions (Azure RBAC) | Reader, up to narrow write roles | What the agent is allowed to do |
| Agent mode | Review or Autonomous | Whether it waits for your approval |

You start read-only and earn autonomy.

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
