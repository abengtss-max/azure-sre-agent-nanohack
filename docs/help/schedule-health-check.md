# Schedule the daily health check

[← Challenge 1 · Part C](../challenges/01-onboard-and-baseline.md#part-c-daily-health-check). The agent checks the platform every morning and reports drift.

**Before you start:** your baseline chat from Part B is open.

1. In the baseline chat, ask: “Schedule this health check daily at 08:00 UTC and report drift.”
2. Select **Automation** → **Scheduled tasks**. Check your task shows **On**.
3. Open the task and select **Edit task**. Check **Frequency: Daily** and **Agent autonomy level: Review**.
4. Check the task details name your app and forbid changes.
5. Select **Cancel** to close without changing anything.

<!-- SCREENSHOT NEEDED: the Scheduled tasks list with your task On. Save it as docs/assets/howto/schedule-health-check-scheduled-tasks-list-with.png, then remove the comment markers from the next line. -->
<!-- ![The Scheduled tasks list with your task On](../assets/howto/schedule-health-check-scheduled-tasks-list-with.png){ loading=lazy } -->

**It worked if** your task is On and runs daily at 08:00 UTC.

The portal shows your local time, so 08:00 UTC appears as 09:00 at GMT+1. That’s expected.

??? question "If something looks wrong"
    - You want to test it now: select **Run task now** once and read the result in the linked chat.
    - More help: [Troubleshooting](../reference/troubleshooting.md)
