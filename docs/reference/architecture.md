# Architecture

Aetherion AirOps runs as microservices on Azure Kubernetes Service (AKS), behind Azure API Management. It uses PostgreSQL and Redis, and is monitored with Application Insights, Log Analytics and managed Prometheus. Azure SRE Agent works across all of it.

## Environment at a glance

[![NanoHack architecture: the app resource group with API Management, AKS, PostgreSQL and monitoring, the load generator, and Azure SRE Agent with its live report](../assets/architecture/aetherion-architecture.png){ loading=lazy }](../assets/architecture/aetherion-architecture.png)

Blue: requests and data. Purple: telemetry to the agent. Red: the Sev1 alert. Select the picture to see it full size.

## Executive view

[![Executive view: users reach API Management, the application and its data, while Azure SRE Agent watches and recovers every tier](../assets/architecture/aetherion-executive.png){ loading=lazy }](../assets/architecture/aetherion-executive.png)

Traffic enters through the API front door and reaches the services and their data. The agent watches and recovers every tier, grounded in monitoring, source code and runbooks.

## What you watch

- Operations Center: live service health and business impact. Your first stop.
- Application Insights (`aetherion-appi`): requests, dependencies and errors.
- Log Analytics (`aetherion-law`): container logs, searched with KQL.
- Managed Prometheus: CPU and memory over time, so you can tell busy from waiting.
- Grafana dashboard: a second view for double-checking the agent.
- Your live report: built inside the agent in Challenge 1.
- Activity log and GitHub: what changed, and when.

The Operations Center doesn’t go through API Management, so you can still see the Operations Center when the API is down.
