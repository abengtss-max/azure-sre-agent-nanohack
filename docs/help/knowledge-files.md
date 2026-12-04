# Add knowledge files

[← Extra A](../challenges/extra-a-ground-the-agent.md). The runbooks teach the agent Aetherion’s own rules.

**In a Codespace**, first download the folder: right-click `knowledge` in the Explorer and select **Download**.

1. Ask your question first, before adding anything, and keep the answer.
2. In the agent, open **Build + configure** → **Knowledge sources**.
3. Select **Add file** and add every file in the `knowledge/` folder of your lab clone except `runbook-database.md`.
4. When all six show **Indexed**, add `runbook-database.md` on its own and wait for **Indexed**.
5. Ask the same question again and compare the answers.

[![Knowledge sources with every file Indexed](../assets/howto/knowledge-files-knowledge-sources-with-every.png){ loading=lazy }](../assets/howto/knowledge-files-knowledge-sources-with-every.png)

**It worked if** the agent now cites Aetherion’s runbook: repair the query path, never delete the database.
