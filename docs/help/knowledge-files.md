# Add knowledge files

[← Extra A](../challenges/extra-a-ground-the-agent.md). The runbooks teach the agent Aetherion’s own rules.

1. Ask your question first, before adding anything, and keep the answer.
2. In the agent, open **Build + configure** → **Knowledge sources**.
3. Upload every file in the `knowledge/` folder of your lab clone except `runbook-database.md`.
4. When all six show **Indexed**, upload `runbook-database.md` on its own and wait for **Indexed**.
5. Ask the same question again and compare the answers.

<!-- SCREENSHOT NEEDED: Knowledge Sources with every file Indexed. Save it as docs/assets/howto/knowledge-files-knowledge-sources-with-every.png, then remove the comment markers from the next line. -->
<!-- ![Knowledge Sources with every file Indexed](../assets/howto/knowledge-files-knowledge-sources-with-every.png){ loading=lazy } -->

**It worked if** the agent now cites Aetherion’s runbook: repair the query path, never delete the database.
