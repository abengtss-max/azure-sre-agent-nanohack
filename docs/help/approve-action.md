# Approve an action

[← Challenge 3](../challenges/03-controlled-recovery.md). In Review mode, the agent asks before it changes your Azure resources.

1. Ask the agent for a fix and read its plan.
2. Tell it to go ahead, for example “Apply the booking remediation now.”
3. When the approval card appears, expand it and check the command and the target.
4. If they match the plan, select **Approve action**. Leave any always-allow option unselected.
5. Wait for **Completed**, then check the result yourself.

<!-- SCREENSHOT NEEDED: an approval card showing the command, the target and Approve action. Save it as docs/assets/howto/approve-action-approval-card-showing-the.png, then remove the comment markers from the next line. -->
<!-- ![An approval card showing the command, the target and Approve action](../assets/howto/approve-action-approval-card-showing-the.png){ loading=lazy } -->

**It worked if** the card shows **Completed** and the change matches the plan.

The card appears only when the agent tries a change, not when it proposes a plan. Only a user with the **Azure SRE Agent Administrator** role can approve. You have this role because you created the agent.

??? question "If something looks wrong"
    - No card: ask the agent to apply the plan.
    - Access denied: read the error and ask your facilitator. Keep the agent’s access as it is.
    - Lost your chat: find it with **Search chats and pages**.
