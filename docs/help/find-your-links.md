# Find your links

You need these in Set up and Challenge 1.

**Before you start:** the setup script has finished.

1. Copy the Operations Center and Grafana links from the setup output into your [shift log](shift-log.md).
2. Open the Operations Center. Every service tile should be green and the risk gauge low. [How to read it](operations-center.md)
3. Open Grafana and sign in with your Azure account. Open the **Aetherion** dashboard and check data is flowing.
4. In the [Azure portal](https://portal.azure.com), search for `rg-aetherion` and pin it with the star.

<!-- SCREENSHOT NEEDED: the Operations Center with every service tile green. Save it as docs/assets/howto/find-your-links-operations-center-with-every.png, then remove the comment markers from the next line. -->
<!-- ![The Operations Center with every service tile green](../assets/howto/find-your-links-operations-center-with-every.png){ loading=lazy } -->

**It worked if** the board is green and Grafana shows recent data.

Grafana is a second view for double-checking the agent. Your live report is different: you create it inside the agent in Challenge 1.

??? question "If something looks wrong"
    - Lost the Operations Center link: run `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).httpsUrl`.
    - Grafana asks for access: ask your facilitator for Grafana Viewer on the workspace.
    - There’s no HTTPS link: setup isn’t finished. Run the setup script again.
