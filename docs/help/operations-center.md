# Read the Operations Center

[← Challenge 2](../challenges/02-detect-and-investigate.md). Your fastest way to see which service is unhealthy.

**Before you start:** you have the Operations Center link in your [shift log](shift-log.md).

1. Open the Operations Center and read Service Health. Each tile is a service. Green is healthy, amber is degraded and red is down.
2. Check Operational Risk, Active Incidents and Business Impact to see how serious it is.
3. Check P95 Latency and Error Rate. Write the values in your shift log when it's healthy, so you can compare later.
4. Read Service Health Detail for each service's state and latency.
5. Reload your live report for trends over time. Ask the agent about the service you found. [How to](live-report.md)

The five tiles are Flight Ops, Crew Scheduling, Booking & Check-in, Baggage and Telemetry Ingest.

<!-- SCREENSHOT NEEDED: the Operations Center with one tile red and the risk gauge raised. Save it as docs/assets/howto/operations-center-with-one-tile-red.png, then remove the comment markers from the next line. -->
<!-- ![The Operations Center with one tile red](../assets/howto/operations-center-with-one-tile-red.png){ loading=lazy } -->

**It worked if** you can name the unhealthy service and its state.

The Operations Center shows right now; your live report shows the trend and failure rate. It doesn't go through API Management, so a green tile can still hide a broken front door. [Check it yourself](verify-yourself.md)

??? question "If something looks wrong"
    - Tiles show **Connecting** or stay empty: wait a few seconds. The page refreshes every 2 seconds.
    - Lost the link: see [Find your links](find-your-links.md).
