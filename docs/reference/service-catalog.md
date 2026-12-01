# Services

Every service runs from one Node.js image, in the AKS namespace `aetherion`.

## Microservices

| Service | What it does | Depends on |
|---|---|---|
| `gateway` | Serves the Operations Center and routes API calls | The other services |
| `flight-ops` | Flight status and departures | None |
| `crew-scheduling` | Crew rosters and duty time | PostgreSQL |
| `booking` | Booking and check-in | PostgreSQL, Redis |
| `baggage` | Bag tracking | None |
| `telemetry-ingest` | Aircraft telemetry | PostgreSQL |

## Platform

| Part | Service | Used for |
|---|---|---|
| API front door | Azure API Management | Partner and mobile API traffic |
| Compute | Azure Kubernetes Service | All services and Redis |
| Database | Azure Database for PostgreSQL | Crew, booking and telemetry data |
| Cache | Redis, in the cluster | Booking and check-in sessions |
| App telemetry | Application Insights | Requests, dependencies and errors |
| Logs | Log Analytics | Container logs and KQL |
| Dashboards | Azure Managed Grafana | A second view for checking |
| Live report | Inside Azure SRE Agent | Created in Challenge 1, reloaded later |
| Change history | Activity log and GitHub | What changed, and when |
| Load | k6 in Azure Container Instances | Steady and surge traffic |
| Reliability agent | Azure SRE Agent | Investigates and fixes, within your limits |
