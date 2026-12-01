# Create and reload your live report

You create the report in [Challenge 1 · Part B](../challenges/01-onboard-and-baseline.md#part-b-baseline-and-live-report) and reload it in every challenge after that.

**Before you start:** your agent is connected to your app repository copy, `aetherion-law` and `rg-aetherion`.

## Create it

1. In your agent, select **Live reports** → **New report**. A report chat opens.
2. Paste the [report prompt from Challenge 1](../challenges/01-onboard-and-baseline.md#report-prompt) and select **Send**.
3. The agent lists the tools it wants. Allow only tools that read data, such as a log query. Decline any that change or delete.
4. When it asks to save the report, check the name is **Aetherion Operations Baseline**. Then select **Allow once**.
5. Wait until the report appears in the **Live reports** gallery.

<!-- SCREENSHOT NEEDED: the Live reports gallery with the New report button. Save it as docs/assets/howto/live-report-live-reports-gallery-with.png, then remove the comment markers from the next line. -->
<!-- ![The Live reports gallery with the New report button](../assets/howto/live-report-live-reports-gallery-with.png){ loading=lazy } -->

## Reload it

1. Open the report from the gallery and select **Reload**.
2. Check the time window and when the data was retrieved.
3. Compare two values with [Application Insights](verify-yourself.md#a-value-in-application-insights) for the same time window.

**It worked if** the panels show recent data and the two values are close. New data can shift counts a little.

Reload always shows current data. Saved report versions keep the layout, not old values, so compare against the baseline in your [shift log](shift-log.md).

??? question "If something looks wrong"
    - Panels are empty or stale: check the subscription, resource group and time window, then select **Reload**.
    - Failures show as 0.000%: select **Edit in chat** and ask to show small rates as <0.001%.
    - You want to change the report: select **Edit in chat** and describe the change.

Creating or editing a report uses agent units (AAUs). A data-only reload doesn’t, though the data queries can still cost a little. [Learn more](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports)
