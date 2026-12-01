# Glossary

The one place every term is defined. Hover over an acronym anywhere on the site to see the same definition.

| Term | Meaning |
|---|---|
| AAU | Azure Agent Unit: how Azure SRE Agent usage is measured and billed. |
| Activity log | Azure’s record of who changed which resource, and when. |
| Agent mode | Review waits for your approval before Azure changes. Autonomous acts within the agent’s permissions. |
| AKS | Azure Kubernetes Service, the cluster that runs Aetherion’s services. |
| Alert reinvestigation cooldown | How long the agent waits before it looks at the same alert again. |
| API Management (APIM) | The front door for partner and mobile API traffic. |
| Application Insights | Requests, dependencies, errors and response times for the app. |
| Approval card | The card the agent shows before a change in Review mode. You approve or reject it there. |
| Baseline | The normal values when everything is healthy, so you can spot a change later. |
| Canary | A new version that gets a small share of traffic first. |
| Connector | A connection that lets the agent read a tool, such as GitHub or Log Analytics. |
| Deployment, pod | A deployment keeps a set number of copies of a service running. Each copy is a pod. |
| Drift | A change away from your baseline. |
| HPA | Horizontal Pod Autoscaler: adds or removes copies of a service as load changes. |
| Image tag | The version label of a container image. |
| Incident thread | The chat the agent opens by itself when your Sev1 plan picks up an alert. |
| KQL | Kusto Query Language, used to search Log Analytics. |
| Latency, p95 | How long a request takes. p95 is the time that 95 of every 100 requests beat. |
| Live report | A view you describe in chat; the agent saves it and reloads it with current data. |
| Log Analytics | Stores and searches container and platform logs. |
| Managed identity | An Azure identity for the agent, so it needs no stored secrets. |
| Manifest | The file in the repository that says how a service should run. |
| MCP | Model Context Protocol: a standard way to connect extra tools to the agent. |
| Meta Agent | The default responder in a response plan. Leave it selected. |
| Namespace | A named area in the cluster. All Aetherion services run in `aetherion`. |
| OBO | On-behalf-of: when the agent’s own access isn’t enough, it can ask to use yours for one approved action. Here its own access is normally enough. |
| Operations Center | Aetherion’s live dashboard: service health, risk and business impact. |
| PAT | Personal access token, a GitHub credential. Keep it out of chat. |
| RBAC | Role-based access control: Azure roles decide what an identity may do. |
| RCA | Root cause analysis: what happened, why, and what will change. |
| Reader | The Azure role that can see everything and change nothing. |
| Replica | One running copy of a service. |
| Response plan | Tells the agent which alerts to pick up and how much it may do. |
| Rollout, rollback | A rollout releases a new version of a service. A rollback returns to the previous one. |
| Scheduled task | A prompt the agent runs on a timetable, such as your daily health check. |
| Sev1 | Severity 1: a critical incident. |
| Shift log | Your notes file for things later challenges need. |
| Signal | A measurement that shows something changed, such as response time, errors or CPU. |
| Skill | A reusable procedure the agent follows when you name it. |
| Subagent | A specialist agent with its own instructions and tools. |
| Tier 0 | The most business-critical services: when they fail, the airline stops. |
