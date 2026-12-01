# Switch agent mode

[← Challenge 4](../challenges/04-autonomous-recovery.md#part-a-let-the-agent-fix-it) and [Challenge 6](../challenges/06-leadership-briefing.md). In Review mode the agent waits for your approval. In Autonomous mode it acts within its permissions.

1. Open **Settings** → **General**.
2. Beside **Agent mode**, select **Edit**.
3. Choose **Review** or **Autonomous**, then select **Save**.
4. Wait until **General** shows the new mode. Saving can take a moment.

<!-- SCREENSHOT NEEDED: Settings, General, with the Agent mode editor open. Save it as docs/assets/howto/agent-mode-settings-general-with-the.png, then remove the comment markers from the next line. -->
<!-- ![Settings, General, with the Agent mode editor open](../assets/howto/agent-mode-settings-general-with-the.png){ loading=lazy } -->

**It worked if** the General page shows the mode you chose.

Response plans and scheduled tasks have their own autonomy settings. Changing the agent mode doesn’t change them.

??? question "If something looks wrong"
    - The old mode still shows: wait. Select **Save** only once.
    - Buttons stop responding: bring the tab to the front and reload once.
    - You changed the wrong setting: use **Agent mode**, not **Agent permissions level**.
