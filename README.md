# Azure SRE Agent MicroHack

Operate the fictional Aetherion AirOps platform with Azure SRE Agent through six
core challenges: baseline, read-only investigation, approved recovery, bounded
autonomy, multi-fault incident command and leadership briefing. Extras A/B are optional.

**Core target: 3-4 hours, plus setup. One dedicated Azure subscription per attendee.**

> Site: <https://abengtss-max.github.io/azure-sre-agent-nanohack/>

> **Public review release: `1.0.0-rc.20261130.1`.** The published kit includes its
> immutable image-release file. Automated functional testing has passed; final
> human acceptance and event certification remain pending.

## Start

Obtain your facilitator-approved kit/release and subscription access, then follow
[Set up](https://abengtss-max.github.io/azure-sre-agent-nanohack/getting-started/environment/).
You provision with one script, using approved immutable prebuilt images.
Docker and a C6 write-back token are not required for core delivery.

```powershell
az login
.\scripts\provision-environment.ps1 -SubscriptionId "<assigned-subscription-id>"
.\scripts\start-challenge.ps1 1
.\scripts\check-challenge.ps1 1
```

Required tools: **PowerShell 7, Azure CLI, kubectl, Helm and Git**.
Create a **private template copy** of
[aetherion-airops-platform](https://github.com/abengtss-max/aetherion-airops-platform)
for agent source grounding; never connect the lab repository instead.

## Layout

| Path | Purpose |
|---|---|
| `docs/` | Attendee site and references |
| `scripts/` | One-command provisioning, guarded recovery, start/check |
| `knowledge/`, `agents/`, `skills/` | Optional grounding and extensions |
| `app/`, `infra/`, `k8s/`, `load/` | Platform source/configuration |

Use the printed **HTTPS Ops Center** and **Grafana dashboard** links for
independent telemetry. In Challenge 1, **create your own native Azure SRE Agent
Live Report**, save it in the agent's gallery and reload it during later
challenges. Provisioning does not create that report. Managed Grafana and any
separately gated Portal Grafana comparison are different tools.
The Ops Center is independent of APIM; check API-edge health separately.

This is a **non-production teaching environment**, not safety-of-flight avionics.
Never share/commit local state or kubeconfigs. Work only in your assigned
subscription/environment; **facilitators own cleanup**.
