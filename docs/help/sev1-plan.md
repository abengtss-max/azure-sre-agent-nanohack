# Set up the Sev1 response plan

[← Challenge 4 · Part B](../challenges/04-autonomous-recovery.md#part-b-prepare-the-sev1-plan). The settings are in the table there.

**Before you start:** your alert name is in your [shift log](shift-log.md).

1. Open **Incidents** → **Connect an incident platform**. Select **Azure Monitor**, not PagerDuty, then **Save**.
2. Wait for **Azure Monitor is connected**.
3. In **Triggers & response plans**, delete the default quickstart plan if there is one.
4. Select **Add a response plan** and enter the settings from the table.
5. Under **Severity**, choose only **Sev1**, not **All severity**.
6. Under **Alert reinvestigation cooldown**, untick **Enable**.
7. Select **Next**, then **Create**. Check the plan shows **On**.

<!-- SCREENSHOT NEEDED: the response plan form with Sev1, your alert name and Meta Agent. Save it as docs/assets/howto/sev1-plan-response-plan-form-with.png, then remove the comment markers from the next line. -->
<!-- ![The response plan form with Sev1, your alert name and Meta Agent](../assets/howto/sev1-plan-response-plan-form-with.png){ loading=lazy } -->

**It worked if** exactly one plan exists, it’s On and every setting matches the table.

??? question "If something looks wrong"
    - The wizard closed: check the plan list before trying again, so you don’t create a second plan.
    - Lost your alert name: run `(Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json).incidentAlertName`.
    - **Incidents preview** shows old alerts: that’s expected.
