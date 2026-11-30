# Architecture

Aetherion AirOps is a microservices estate on Azure Kubernetes Service, fronted
by Azure API Management, backed by PostgreSQL and Redis, and observed through
Application Insights, Log Analytics, managed Prometheus and Grafana. The
**Azure SRE Agent** reasons across every tier, not just the cluster.

## Environment at a glance

[![NanoHack architecture: dedicated subscription, independent HTTPS Ops Center, immutable images, Grafana telemetry and an attendee-created SRE Agent Live Report](../assets/architecture/nanohack-architecture.svg){ .arch-diagram loading=lazy }](../assets/architecture/nanohack-architecture.svg)

*Request/data flow runs left to right (solid blue); telemetry and control flow to
observability and the Azure SRE Agent (dashed purple); alerting is shown in red.
**Click the diagram to open it full size.** The agent runs governed remediation back into APIM and AKS, correlating change via
Azure Activity Log and GitHub history.*

## Executive view

[![Aetherion AirOps executive view: business flow and the Azure SRE Agent](../assets/architecture/aetherion-executive.png){ .arch-diagram loading=lazy }](../assets/architecture/aetherion-executive.png)

*The business-level picture: traffic enters through the API front door, flows to
the Aetherion AirOps services and their data, and the **Azure SRE Agent** watches
and recovers across every tier, grounded in monitoring, source control and your
runbooks. **Click to open full size.***

## Where faults hide

The symptom almost always appears at the **edge** (APIM 5xx or timeouts), but the
root cause can live in any tier. The hack deliberately rotates incidents across
the gateway, the cluster and the database so attendees learn to reason across the
whole estate.

| Tier | Example fault | First signal |
|------|---------------|--------------|
| Edge (APIM) | A backend override published to the product policy | Gateway 5xx while services are healthy |
| Compute (AKS) | A release pinned to an image that can't be pulled | Pods never start, the tile goes dark |
| Compute (AKS) | A resource limit cut too far | CPU throttling, latency climbs under load |
| App rollout | A canary revision serving the wrong API surface | A slice of requests fails, the rest succeed |
| Data (PostgreSQL) | A query with no supporting index over a grown table | Database CPU saturated, pods idle and waiting |

## Observability plane

- **Operations Center GUI**: live service health, operational-risk gauge, flight
  map, incidents and business impact. First place to confirm a symptom.
- **Application Insights** (`aetherion-appi`): requests, dependencies,
  exceptions and the application map.
- **Log Analytics** (`aetherion-law`): container and node logs for deep-dive KQL.
- **Managed Prometheus** (Azure Monitor workspace `aetherion-amw-*`): pod and node
  CPU/memory time series scraped from AKS. This is what makes "is it CPU-bound or
  is it waiting?" answerable rather than a guess.
- **Grafana telemetry dashboard**: 13 Azure Monitor data panels provide an
  independent cross-check. Managed Grafana remains in place; a separately gated
  Portal Grafana prototype is not an SRE Agent Live Report.
- **Azure SRE Agent Live Report**: each attendee creates **Aetherion Operations
  Baseline** in C1 through **Live Reports → + New report**, using connected,
  scoped read-only tools. Save it in the gallery and **Reload** in C2-C6.
  Preserve the C1 measurements separately: report versions retain layout, not
  historical data. Native reports are not provisioned by the setup script.
- **Azure Activity Log + GitHub**: change history for incident correlation.

## Delivery boundaries

Each attendee provisions their own dedicated subscription through one script,
using approved immutable application, Redis, database-client and k6 images.
Default app/load groups are `rg-aetherion` and `rg-aetherion-loadgen`.
Managed PostgreSQL is General Purpose D2ds_v5; AKS uses the approved supported
event version. ACR is retained only for an explicitly selected legacy build.

The HTTPS Ops Center bypasses APIM; an edge outage must not remove the incident
commander's view. Agent Reader is scoped to the app group, not subscription/node
groups. Facilitators verify cleanup, including known managed groups and access residue.
