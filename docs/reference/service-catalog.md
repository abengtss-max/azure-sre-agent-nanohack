# Service catalog

Every microservice runs from a single Node.js image that takes on a role via
configuration. All services run in the AKS namespace `aetherion`.

## Microservices

| Service | Role | Depends on | Represents |
|---------|------|------------|------------|
| `gateway` | Node.js API/board aggregator | AKS services | Ops Center bypasses APIM; APIM forwards API traffic to it |
| `flight-ops` | Flight status and operational decisions | none | Live departures/arrivals view |
| `crew-scheduling` | Crew assignment | PostgreSQL | Roster and duty-time logic |
| `booking` | Booking and passenger check-in | PostgreSQL, Redis | Ticket sales and check-in |
| `baggage` | Baggage routing | none | Bag tracking and sortation |
| `telemetry-ingest` | Aircraft telemetry ingestion | PostgreSQL | Maintenance signal pipeline |

## Platform services

| Resource | Name / type | Purpose |
|----------|-------------|---------|
| API front door | Azure API Management | Partner/mobile entry, subscription-key auth, rate limiting |
| Compute | AKS (saved `aksName`) | Hosts all microservices + in-cluster Redis |
| Relational data | Azure Database for PostgreSQL Flexible Server | Crew, booking and telemetry data |
| Cache | In-cluster `redis` container (AKS) | Booking/check-in session and cache tier |
| App telemetry | Application Insights `aetherion-appi` | Requests, dependencies, exceptions |
| Logs | Log Analytics `aetherion-law` | Container and node logs, KQL |
| Dashboards | Azure Managed Grafana | Metrics, traces, autoscaling correlation |
| Native Live Report | Inside Azure SRE Agent | Created by each attendee in C1; saved and reloaded through scoped read-only data tools, independently checked against Grafana/App Insights |
| Change history | Azure Activity Log + GitHub | Deployment and resource change correlation |
| Load generator | Pinned k6 in the paired ACI resource group | Independent synthetic traffic, including surge load |
| Reliability agent | Attendee-named Azure SRE Agent | Investigate, plan, remediate within approved scope |

## Business impact

A disruption immediately affects flight departures/arrivals, passenger check-in,
crew assignment, baggage routing, regulatory reporting and revenue-generating
bookings, which is why the Operations Center leads with **business impact**, not
just service health.
