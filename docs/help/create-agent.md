# Create your agent

[← Challenge 1 · Part A](../challenges/01-onboard-and-baseline.md#part-a-create-and-connect-your-agent). Creating the agent gives it no access yet; you connect it next.

**Before you start:** setup has finished and you know your subscription ID.

1. Open [sre.azure.com](https://sre.azure.com/), sign in and select **Create agent**.
2. Select your **Subscription**, wait for the list to reload, then select the existing resource group `rg-aetherion`.
3. Enter an **Agent name**, for example `sre-alex-7c2f`. Choose your facilitator’s **Region**, normally Sweden Central.
4. Under **Model provider**, select **Azure OpenAI (1x)**, not **OpenAI (1x) · Preferred**. Check it says **Covered by EU Data Boundary commitments**.
5. Keep **Create new** for the managed identity and Application Insights. They belong to the agent, not the app.
6. Select **Next**, check the summary, then select **Create**.
7. Wait for **Deployment succeeded**, usually 2–5 minutes, then select **Set up your agent**.

<!-- SCREENSHOT NEEDED: the Basics tab with subscription, resource group, agent name, region and model provider filled in. Save it as docs/assets/howto/create-agent-basics-tab-with-subscription.png, then remove the comment markers from the next line. -->
<!-- ![The Basics tab with subscription, resource group, agent name, region and model provider filled in](../assets/howto/create-agent-basics-tab-with-subscription.png){ loading=lazy } -->

**It worked if** the deployment succeeded and the setup page opens. Next: [Connect your agent](connect-agent.md).

??? question "If something looks wrong"
    - The name is rejected: its first 15 characters must be unique and differ from the resource group’s name.
    - `rg-aetherion` isn’t listed: check you picked the right subscription.
    - The agent site doesn’t load: select **Back to home** and open the same agent once more.
