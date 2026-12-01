# Connect your agent

[← Challenge 1 · Part A](../challenges/01-onboard-and-baseline.md#part-a-create-and-connect-your-agent). The agent can only see what you connect here.

**Before you start:** you selected Set up your agent and changed Quickstart to Full setup.

!!! warning "Connect only what the agent needs"
    Your private app repository copy, `aetherion-law` and `rg-aetherion`. Never the lab repository, the whole subscription or a node group.

1. On **Code**, select **Connect repositories**, enter your app copy’s URL and sign in to GitHub.
2. Select **Next**, keep only your app copy, then **Save**. Wait for indexing to finish.
3. On the Logs card, select **Connect logs** → **Log Analytics Workspace**. Name it `aetherion-app-logs` and select `aetherion-law`.
4. On the Azure resources card, select **Add resources** → **Resource group** and tick only `rg-aetherion`.
5. Keep the Reader permission level, then select **Add resource group**.
6. Select **Done and go to agent**, and skip the tour.
7. In **Settings** → **General**, check the agent shows Review and Azure OpenAI.

<!-- SCREENSHOT NEEDED: the Code, Logs and Azure resources cards, all connected. Save it as docs/assets/howto/connect-agent-code-logs-and-azure.png, then remove the comment markers from the next line. -->
<!-- ![The Code, Logs and Azure resources cards, all connected](../assets/howto/connect-agent-code-logs-and-azure.png){ loading=lazy } -->

**It worked if** all three cards show as connected and the agent can list what’s in `rg-aetherion`.

## Use a token

??? note "GitHub asks for access to all repositories?"
    Use a token for your one repository instead:

    1. In GitHub, create a fine-grained personal access token with a short expiry.
    2. Choose **Only select repositories** and pick your app copy.
    3. Grant Contents: Read-only. Nothing else.
    4. In the agent, choose **Personal access token (PAT)**, paste it into **Provide PAT** and select **Connect**.

    Paste it only there, never into chat. Ignore the Generate one shortcut: it asks for a broad token.
