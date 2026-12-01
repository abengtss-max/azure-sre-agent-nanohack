# Create a subagent

[← Extra B](../challenges/extra-b-engineer-the-agent.md). A subagent is a specialist with its own instructions and only the tools it needs.

1. In the agent, open **Build + configure** → **Agent Canvas**, then select **Create** → **Custom agent**. This opens **Create a custom agent**.
2. Switch to the **YAML** tab and paste `agents/aks-triage.agent.yaml` from your lab repository.
3. Check the **Tools** list has the eight tools from the file.
4. Check it includes `RunKubectlReadCommand` and not `RunKubectlWriteCommand`.
5. Select **Create**.
6. In chat, type `/agent`, select `aks-triage` and ask your question.

[![The Create a custom agent dialog on the YAML tab](../assets/howto/subagent-create-subagent-dialog-on.png){ loading=lazy }](../assets/howto/subagent-create-subagent-dialog-on.png)

**It worked if** the answer names `aks-triage`.

Call the subagent with `/agent` to use it. Asking the agent to “act as” a specialist only changes its tone. The tool list is enforced; instructions are only advice.
