# Azure portal walkthrough

New to Azure or to the SRE Agent? This page is your **complete, click-by-click
reference** for every action the challenges ask you to perform. Each challenge
links back to the exact procedures below, so you never have to guess where a
button is.

!!! info "Portal UI may vary"
    Agent creation below uses the dedicated **[Azure SRE Agent portal](https://sre.azure.com/)**.
    Keep the **[Azure portal](https://portal.azure.com)** for resource IAM, AKS and
    Activity Log checks. Its blades and the dedicated agent portal do not always
    use the same buttons; do not mix the two creation flows. Challenge help
    sections link to the relevant procedure here.

Use the names printed by your provisioning script. The NanoHack defaults are:

| Setting | Value |
|---------|-------|
| Subscription | One dedicated subscription per attendee |
| App resource group | `rg-aetherion` |
| Region | Facilitator-approved; default `swedencentral` |
| AKS cluster | Saved `aksName`; namespace `aetherion` |
| SRE Agent | Your short, unique name, for example `sre-alex-7c2f` |

!!! note "Use your actual environment"
    Different subscriptions can each have `rg-aetherion`. An explicitly attached
    legacy environment may keep its older name. Use the exact app group, cluster,
    workspace and URLs in your local state, never another attendee's resources.

---

## A · Sign in to the Azure portal { #a-sign-in }

1. Open **[https://portal.azure.com](https://portal.azure.com)** and sign in with
   the account that owns the subscription you provisioned.
2. Confirm the correct directory/subscription: select your avatar (top-right) →
   **Switch directory** if you have more than one.
3. In the top search bar, type your resource group name
   (default `rg-aetherion`) and open it. Pin it (the star icon) so it's
   one click away all day.

---

## B · Open the Operations Center { #b-ops-center }

The Operations Center is the live health board you use to detect and verify every
incident.

1. The provisioning script opened it automatically. If you lost the tab, get the
   URL again by running in your terminal:
   ```powershell
   $st = Get-Content ./scripts/.env.aetherion.json | ConvertFrom-Json
   if ($st.httpsUrl) { $st.httpsUrl } else { "http://$($st.gatewayIp)/" }
   ```
2. Open the saved HTTPS URL. If it is missing, setup is not ready: resolve HTTPS
   with your facilitator instead of treating HTTP as completion. The flight board,
   service tiles and operational-risk gauge should all render.
3. **Healthy reference:** overall status is operational, every service tile is green
   and the risk gauge is low.
   This is what you compare against when something breaks.

---

## C · Open Grafana and sign in { #c-grafana }

1. Open the **Grafana dashboard** link printed by provisioning. The normal path
   is **Azure Managed Grafana**; any Portal Grafana comparison is separately gated.
2. Sign in with your Azure account (single sign-on). If prompted for access, you
   need at least **Grafana Viewer** on the workspace.
3. Open the **Aetherion** dashboard. It has 13 data panels; check that the resource
   selection is yours and baseline data is flowing, including **AKS** and
   **Application Insights**. Missing panels need repair, not a completion tick.

This provisioned telemetry dashboard is **not** Azure SRE Agent Live Reports.
You create your native report yourself in [D3](#d3-live-report), after agent setup.

---

## D · Create the SRE Agent { #d-create-agent }

Do this once, in Challenge 1. **Creating** the agent and **setting it up** are two
separate steps. Create alone grants no access to your app.

1. Open **[https://sre.azure.com/](https://sre.azure.com/)** and sign in to your
   workshop directory. An existing `az login` does not sign this browser in.
   Select **Create agent**.
2. In **Basics**, open **Subscription** and explicitly select your allocated
   subscription. Match its name to the subscription ID in your allocation or
   provisioning output; do not accept whichever subscription is selected first.
3. Wait for the resource-group list to reload. Open **Select an existing resource
   group** and select **`rg-aetherion`**, or your explicitly attached app group.
   Do not select **Create new**, `NetworkWatcherRG`, the load-generator group,
   an `MC_...` node group or an `MA_...` monitoring-managed group. If your app group
   is missing, verify the subscription and provisioning result before continuing.
4. Enter **Agent name**, for example `sre-alex-7c2f`. Its **first 15 characters must
   be unique and different from the resource group's**. Choose **Region**:
   the facilitator-certified region, normally **Sweden Central**.
5. After selecting the region, explicitly select **Azure OpenAI (1x)** under
   **Model provider** and check **Covered by EU Data Boundary commitments**.
   The current UI also offers **OpenAI (1x)** marked **Preferred**. That is a
   different option: do not leave it selected or select Anthropic for this lab.
6. Keep **User-assigned managed identity → Create new** and
   **Application Insights → Create new**. Check **Application Insights region**
   matches the approved region. These new agent telemetry resources are separate
   from the application's `aetherion-law` and Application Insights.
7. Select **Next** to reach **Review + create**. Check the agent name, region,
   subscription and app group. Use **Back** to correct any mismatch, then
   select **Create**. Review the provider's pricing/data handling before creation;
   the review summary does not repeat every provider detail.
8. On **Deploy**, wait for **Deployment succeeded**, including
   **Warming up your agent → Agent Site · Succeeded**. Select
   **Set up your agent**. Creating the resource is not completion:
   connect the app sources in D2 before asking for a baseline.

Reference: [Create and set up](https://learn.microsoft.com/en-us/azure/sre-agent/create-and-set-up)
· [Complete your setup](https://learn.microsoft.com/en-us/azure/sre-agent/complete-setup)

---

## D2 · Set up your agent: connect context { #d-setup }

After **Set up your agent**, change **Setup mode** from the default
**Quickstart** to **Full setup**. The data-source cards have these buttons:

| Card | Button | Use in this lab |
|---|---|---|
| Code | **Connect repositories** | Your private application-template copy |
| Logs | **Connect logs** | The application's saved Log Analytics workspace |
| Azure resources | **Add resources** | Reader on the app resource group only |
| Incidents | **Connect platform** | Configure in Challenge 4, not during the baseline |
| Knowledge files | **Add file** | Optional Extra A, not required here |

1. **Code → Connect repositories** opens **Add repositories**.
   On **Connection**, keep **GitHub** selected and enter the full
   **Repository URL** of **your private template-created app copy**, not the lab
   repository. The source template is
   [aetherion-airops-platform](https://github.com/abengtss-max/aetherion-airops-platform).
   Connection controls appear after the URL is entered. Review the settled
   credential-scope banner before signing in. If it says **All repositories in
   github.com** or includes unrelated repositories, do not approve OAuth.
   Use the selected-repository token steps below instead.
   **Next** stays disabled while authentication is incomplete. After connection,
   select **Next** to reach **Add repositories**. Keep exactly your app-copy URL,
   confirm its display name, and select **Save**. Wait for indexing to complete;
   authentication alone does not establish a usable knowledge source.
2. **Logs → Connect logs → Log Analytics Workspace → Next**.
   Enter a connector name such as **`aetherion-app-logs`**: spaces are not
   accepted. Explicitly select your subscription, app resource group and
   **`aetherion-law`**, not the new `workspace...` created for the agent.
   Keep the agent's existing user-assigned **Managed identity**. Select
   **Next**, check **Review + add**, then **Add connector**. Wait for creation
   to finish; the card should show **1 log provider**.
3. **Azure resources → Add resources → Resource group → Next**.
   In **Select resource groups**, verify the subscription filter and check
   **only the app resource group**, not **Select all**, the load group,
   `MC_...`, `MA_...` or `NetworkWatcherRG`. Select **Next**.
   In **View agent permissions**, keep the **Reader** permission level, not
   **Privileged**. Review the bundled roles, then **Add resource group** and
   wait for role assignments to complete. The picker lists only groups where
   you can grant access; if your app group is absent, ask the facilitator to
   check your allocation rather than choosing a different group.
4. Confirm all three app sources are connected before selecting
   **Done and go to agent**. **Skip** the optional first-use tour. In
   **Settings → General**, verify **Agent mode: Review**, **Model provider:
   Azure OpenAI**, the subscription ID and app group. Use **New chat** for the
   baseline. A completed creation screen or entered repository URL alone does
   not establish source access.

??? question "GitHub requests all repositories: connect only your private app copy"
    1. In GitHub, open
       [New fine-grained personal access token](https://github.com/settings/personal-access-tokens/new).
       Choose a short expiration covering the lab and your account as resource owner.
    2. Under **Repository access**, choose **Only select repositories** and select
       **only your private application copy**.
    3. Under **Repository permissions**, grant **Contents: Read-only**.
       **Metadata: Read-only** is included automatically. Do not add write
       permissions or organization/account permissions.
    4. Generate the token. In the agent's **Connection** step, choose
       **Personal access token (PAT)**, enter it directly in **Provide PAT**,
       then select **Connect**. Never paste the token into chat or a repository.
    5. After authentication succeeds, select **Next**, keep only your private
       app-copy URL in **Add repositories**, and select **Save**. Do not use
       **Add repository** to include other sources.
    6. Revoke the token after the workshop. If authentication fails, ask the
       facilitator to diagnose it; do not widen repository access or use a
       package-publishing credential.

!!! warning "Do not use the broad token shortcut"
    The portal warns that everyone with access to this agent can use the
    connection's granted account permissions. Its **Don't have a token? Generate
    one** shortcut currently requests a **classic `repo` token**, not the
    selected-repository read-only token above. Do not use that shortcut.
    Connections are stored per GitHub domain; the fine-grained token itself must
    enforce the repository boundary. A source-reading connection does not
    require the C6 write-back permissions.

!!! warning "Scope the agent to the app resource group only"
    Do **not** choose *Subscription* or *Management group* scope. Resource-group
    scope keeps the agent focused on just this application.

!!! note "Reader is a portal permission preset"
    The current **Reader** screen proposes eight roles, including Kubernetes
    reader/cluster-user and Log Analytics roles, not just the single Azure
    **Reader** role. It also lists **HDInsight Cluster Operator**, which can
    modify HDInsight configurations. Together with the agent's initial
    **Monitoring Contributor**, this is not a strictly read-only identity.
    Keep the target app-group-only, do not choose **Privileged**, and explicitly
    require **no changes** during C1-C2. Raise unexpected roles or writes with
    the facilitator; do not broaden access to cure missing data.

> **Knowledge** is connected later, in Extra A, not here.

---

## D3 · Create your SRE Agent Live Report { #d3-live-report }

Do this in Challenge 1, **after** connecting the agent and recording healthy
measurements in a normal chat.

1. Open your agent → **Live reports → New report** (the plus-icon button).
   This opens a separate **New live report** authoring chat and discovers
   data sources. If **Report focus** offers generic choices, type the
   [C1 report prompt](../challenges/01-onboard-and-baseline.md#suggested-prompt)
   into **Chat input** and select **Send** instead.
2. The agent checks available tools. Review the proposed tools and behavior;
   allow only expected **read-only app data**. Creating a report does not add
   connectors or grant data access. If a required source is missing, repair the
   connection with the facilitator; do not broaden scope or invent data.
   In Review mode, saving can show **SaveReport** with the report name,
   `htmlPath` and `allowedTools`. For this report, verify the expected
   **Aetherion Operations Baseline** name and the read-only Azure Monitor
   workspace-query tool, then **Allow once**. This approves that report save
   and its declared data tool, not arbitrary future writes.
3. Wait for **Aetherion Operations Baseline** to save and appear in the gallery.
   Return to **Live Reports** and open its tile. A normal chat answer, PDF or
   Grafana dashboard is not a saved native report.
4. Check your subscription/app group, sources, service filters, **last 30 minutes**
   and retrieval timestamps. Verify request volume, failure rate and p95 duration
   by service against Grafana/App Insights over the same window. Optional
   replica data must come from an available read-only tool, not a guess.
5. Select **Reload** to bypass the short-lived connector cache and request current
   data. Verify at least two measured values, not just the presence of charts.
   Empty, stale or failed sections do not prove a healthy baseline.
   Match the exact UTC window and displayed precision. Recently ingested samples
   can increase counts after a snapshot; record retrieval times and investigate
   differences rather than claiming exact agreement.
   Keep exact failure counts visible. A positive failure rate below the shown
   precision must read **<0.001%** (or equivalent), not **0.000%**. If the
   generated report rounds real failures to zero, use **Edit in chat** to
   correct the formatter, save a new version and reload the same report.
6. Save the report link and timestamped healthy measurements. **Report versions
   retain layout/configuration, not past data**. Later challenges reload this
   same report and compare with your separately preserved C1 baseline.

!!! warning "If the console says Failed to load agent site"
    Select **Back to home** and reopen the **existing** agent once. If it still
    fails, give the facilitator the displayed **Resource ID** and **Session ID**.
    Follow the screen's network check for **`*.azuresre.ai`** with your network
    administrator. A successful ARM deployment or shell HTTP check does not
    prove the browser console loads. Do not recreate the agent, widen roles,
    disable browser/TLS protections or use the bare endpoint as a substitute.
    Resolve console access before claiming report Reload or approval success.

To change the report, select **Edit in chat** and describe the edit.
Keep the normal baseline chat's **08:00 UTC** health-check schedule separate:
do not schedule report authoring, rebuilding or continuous model-based refresh.

You need read/write access on the agent and access to its connected sources.
Sharing the link grants no access. **Download HTML** produces a static sanitized
snapshot; handle it as operational data, not a live replacement or the C6 PDF.

Creating/updating consumes active-flow AAUs. A connector-only refresh does not;
model-assisted analysis on refresh does, and underlying query charges can still
apply. Avoid automatic model loops.

Reference: [Live Reports (preview)](https://learn.microsoft.com/en-us/azure/sre-agent/live-reports)

---

## D4 · Verify the daily health-check task { #d4-schedule }

Create this task from the **normal baseline chat**, not the report-authoring
chat. Ask for the read-only app health check daily at **08:00 UTC**, with no
resource changes or report regeneration.

1. Select **Automation → Scheduled tasks**. Find your health-check task and
   confirm **Status: On**.
2. Open its name, then **Edit task** to inspect **Task details**, **Frequency:
   Daily**, **Message grouping for updates: Use same chat thread** and **Agent
   autonomy level: Review**. The details must identify your app scope and
   explicitly forbid changes and report rebuilding.
3. Check the offset beside **Time of day**. The editor and list display browser
   local time: **09:00 at GMT+1** is **08:00 UTC**, not a schedule error.
   Do not change the UTC target to match the local display. Ask the normal chat
   to confirm cron `0 8 * * *` and the next execution at `08:00:00Z`.
4. If only inspecting, select **Cancel**, not **Save**.
5. To smoke-test execution, select **Run task now** once. Inspect the execution's
   **Run status** and linked normal chat for actual read-only results; a trigger
   acknowledgment alone does not prove that the health check completed.
   This manual trigger runs immediately, outside the daily time. Do not change
   the recurring schedule just because the agent notes that difference.

The local verifier separately checks an Active daily task, a bound chat and
its next **08:00 UTC** execution. You attest the task's prompt/chat purpose.
A manual run does not prove that tomorrow's timed trigger has fired. Scheduled
agent health checks consume active-flow AAUs; they are not connector-only Live
Report refreshes.

---

## E · Give the agent read-only (Reader) access { #e-reader }

The **Set up your agent** wizard (section D2) grants its **Reader preset**.
The manual assignment below grants only the single Azure **Reader** role:
it is sufficient for ARM resource inventory, but not a replacement for the
wizard's Kubernetes/log-access bundle. Use D2 to finish those connections.
Review approval applies to supported Azure mitigation actions, not every
external write.

1. Open your **app resource group** → **Access control (IAM)**.
2. Select **Add** → **Add role assignment**.
3. **Role:** search and pick **Reader**.
4. **Members:** choose **Managed identity** → select your agent's documented
   action identity, not an unrelated identity with a similar name.
5. Select **Review + assign**.
6. Back in the agent, ask it to *"list the resources in the resource group and
   summarise the application"* to confirm scope.

!!! note "Permissions vs. run mode"
    Creating and setting up the agent grants its identity **Monitoring Contributor**
    plus a reader bundle, so the identity is *not* strictly read-only. The
    Review governs supported Azure mitigation writes (section F). External
    GitHub/MCP/sandbox writes need separate permissions and tool policies.
    In the read-only investigation, explicitly require **no changes**.

Reference: [Manage roles and permissions](https://learn.microsoft.com/en-us/azure/sre-agent/manage-permissions)

---

## F · Set the run mode (Review vs Autonomous) { #f-run-mode }

1. In your agent console, open **Settings → General**.
2. Beside **Agent mode**, select **Edit**. Open the **Agent mode** dropdown,
   choose **Review** or **Autonomous**, then **Save**.
3. Wait until **General → Agent mode** shows the saved value. Saving is
   asynchronous: the editor can close while the old mode remains visible,
   editing is disabled and the notification still shows the change in
   progress. Do not repeat **Save** while it is pending. Do not change
   **Agent permissions level** or **Model provider** to switch modes.
   In VS Code, keep the integrated-browser tab visible while using these
   controls. A background tab reports itself hidden and the browser pauses its
   rendering, so valid controls appear to hang (verified: a hidden tab never
   receives animation frames, while a foreground tab does). This is the browser,
   not your agent; ordinary foreground browsers are unaffected. Foreground the
   existing tab rather than forcing hidden elements.
   If normal controls remain unavailable after a dialog closes, reload that
   same visible agent page once. Reload discards unsaved form entries. If that
   does not restore the controls, open the same agent-console URL in a new
   visible tab and wait for loading to finish. Inspect the saved state before
   repeating a change or creating a duplicate plan; do not recreate the agent
   or broaden permissions to repair a stale browser tab.
4. **Review** (default): supported Azure mitigation actions wait for approval when
   a write is attempted, not when a plan is proposed. External GitHub/MCP/sandbox
   writes require separate tool permissions/policies. Use Review in Acts I-II.
5. **Autonomous:** the agent executes approved classes of action without pausing.
   Only switch a **specific, validated** fault to Autonomous (Challenge 4).
6. Scheduled tasks and response plans have their own autonomy settings; inspect
   those separately. Changing run mode is approved by the **SRE Agent Administrator** role.

---

## G · Ask the agent / start a thread { #g-ask }

1. Open the agent resource → the **chat/console**.
2. Type a specific question, for example *"Give an operational baseline for the
   `aetherion` namespace: services, ready replicas, dependencies, and check-in
   latency."*
3. Read the proposed plan. For a supported Azure mitigation in Review mode,
   approval appears when the agent **attempts the write**, not merely when it
   proposes a plan. Inspect the actual command and target before approving.

For C6, wait for the parent to show **Review**, then select **New chat** for
read-only reporting. Supply the preserved incident evidence; do not assume the
existing incident handler inherited the parent's mode. Response plans and
scheduled tasks have their own settings.

### Download generated report files

1. In the reporting chat, wait for the completed response with the generated
   files. The tested portal renders them as **named file buttons**, not
   ordinary browser links.
2. Select the **PDF filename button** in that original conversation. The
   portal supplies the thread context; a copied relative `/api/files/...`
   path is not a complete download URL.
3. Open the PDF and inspect every page, including its timeline. Download the
   separate engineering RCA using its own file button.
4. If a button fails, reopen the same conversation and retry once, then request
   a fresh file. A file-route error is not proof of expired authentication;
   never paste a token into a link, chat or repository to repair it.

---

## H · Approve a write, or grant a narrow write role { #h-write }

Keep action approval and authorization separate. Granting a role does not
approve a pending write, and approving an action does not grant missing access.

=== "Approve it in Review mode"

    1. Ask the agent for a **remediation plan**, and read it.
    2. A plan on its own queues nothing. Tell the agent to **apply** it — the
       approval card appears when it attempts the write, not when it finishes
       thinking.
    3. Read the exact command, target, risk and credential information, then
       select **Approve action**. In the tested C3 Kubernetes flow, the card is
       **Execute kubectl set command**, **Medium risk / Kubernetes**, with
       **RunKubectlWriteCommand** details.
    4. Check **Completed** and inspect the output, then independently verify the
       rollout, actual setting and post-change telemetry. Do not select a
       persistent auto-approval option.

    The card states **"Agent permissions will be used to complete this action."**
    Completion states **"The action was completed using agent permissions."**
    This identifies the credential path, not necessarily the Kubernetes
    principal. Preserve the card and approval time: the agent's tool result
    may not expose the separate UI approval.

    Check Azure Activity Log for ARM changes and Kubernetes audit evidence,
    where available, for Kubernetes data-plane changes. A configured managed
    identity, kubeconfig user label or tool executor ID alone does not establish
    the Kubernetes principal. Record it as **unverified** if audit evidence is
    unavailable; do not silently change AKS authentication to obtain a name.

    **Verified in this lab (30 November 2026):** with AKS `kube-audit` logging
    enabled, the agent's `RunKubectlReadCommand` reached the API server as user
    **`masterclient`** in group **`system:masters`**, the cluster's local
    administrator, regardless of the agent's Reader/Low Azure access setting.
    So Kubernetes RBAC is not the guardrail here. Review-mode approval and the
    tool's allow-list are: the read tool accepts only `get`, `describe`, `logs`,
    `top`, `api-resources`, `api-versions`, `explain`, `version`, `cluster-info`,
    `config` and `rollout`, and requires `-o`; `kubectl auth` is rejected.

    Best when you want a human decision on each change.

=== "Grant a scoped role"

    1. First inspect the actual authorization failure and authentication path.
       A failed or unsupported preflight command is not proof that another role
       is needed. The tested C3 action succeeded without an additional IAM grant.
    2. If a grant is required, decide the **narrowest** role and scope that cover
       that specific action, not the whole subscription. Kubernetes
       authorization also depends on the cluster's authentication/RBAC setup.
    3. Open the target resource → **Access control (IAM)** → **Add role
       assignment** → pick the role → **Managed identity** →
       your agent's action identity → **Review + assign**.
    4. Retry only the agreed action through the normal Review approval path.

!!! note "On-behalf-of (OBO)"
    The docs describe an OBO path where an action runs using *your* credentials.
    Availability depends on the tool/authentication path. Inspect the action
    card and relevant ARM/Kubernetes audit evidence to establish which identity executed the write; do not
    assume an older pilot's authentication behavior applies to your environment.

Reference: [Security overview](https://learn.microsoft.com/en-us/azure/sre-agent/security-overview)

---

## I · Load the knowledge base (ground the agent) { #i-knowledge }

1. In the agent, open **Builder → Knowledge Sources**.
2. Upload the Markdown files from your **lab clone's** `knowledge/` folder. The
   application repo does not contain them.
3. Check every file reaches **Indexed**. Bulk upload can partially fail.
4. Re-ask your remediation question. The advice should now cite Aetherion's own
   runbook guardrails instead of generic steps.

Reference: [Team onboarding & memory](https://learn.microsoft.com/en-us/azure/sre-agent/team-onboard)

---

## J · Create a specialist subagent { #j-subagent }

1. In the agent, open **Builder → Agent Canvas**, then click **+ Create subagent**.
2. **Custom agent name**: `aks-triage`.
3. **Instructions**: a **narrow remit**, *"AKS reliability triage for the
   `aetherion` namespace: pod status, events, rollout history, dependency
   health."* Say how it should behave and what it should do when the evidence
   points outside its scope, not just what it covers.
4. **Scope the Tools panel deliberately.** Left alone the subagent inherits all
   46 tools, which makes it a persona rather than a specialist. Selecting tools
   *replaces* the inherited set instead of adding to it, so your list has to be
   complete, not a highlight reel. Extra B gives the exact eight tools and
   the reason for each. Instructions are advisory; the tool list is what is
   actually enforced.
5. **Leave Skills inherited while you build.** Who owns which skill is a
   deliberate decision you make in Extra B, Task 3.
6. **Create**, then use it by asking the main agent to **delegate to it by name**
   ("delegate this to your `aks-triage` subagent"). Asking the agent to "act as"
   a specialist does not invoke the subagent. It just adopts the persona.

The **Form / YAML** toggle edits the same definition and exposes
`handoff_description`, `agent_type` and `enable_skills`.

Reference: [Subagents & extensibility](https://learn.microsoft.com/en-us/azure/sre-agent/sub-agents)

---

## K · Create a reusable skill { #k-skill }

1. Same place: **Builder → Agent Canvas → + Create skill** (or **Builder → Skill
   Builder**).
2. **Name** it, then click **Edit** on **Description** and describe *when the
   skill should be reached for*. The description is what the agent matches the
   situation against, so a vague one means the skill is never considered. Do not
   assume a skill fires on its own. Name it when you want it used.
3. In the pre-scaffolded **SKILL.md**, fill in the `name` / `description`
   frontmatter and encode a well-defined procedure (e.g. the crew query-path
   recovery) as steps, keeping the guardrails (confirm which layer is saturated,
   repair the query path, **never** delete the database).
4. **Create**.

Reference: [Skills](https://learn.microsoft.com/en-us/azure/sre-agent/skills)

---

## L · Review agent consumption (AAUs) { #l-consumption }

1. In the agent, open **Build + configure → Monitor → Agent consumption**.
   **Monitor** is a navigation group, not the Azure Monitor resource.
   For unresponsive integrated-browser controls, use the
   [existing-agent tab recovery](#f-run-mode), not another deployment.
2. Select the month, note **Last updated**, then **Refresh**. Use **Thread type**
   to compare **Chats**, **Incidents**, **Scheduled tasks** and **Triggers**.
   Under **Consumption by thread**, compare the **AAUs** column; **Last active**
   and **Status** have separate filters.
3. Keep the **always-on flow** separate from the displayed **active flow**
   consumption and allocation. Whole-AAU figures do not establish the exact
   cost of one report creation or Reload, nor prove zero refresh cost.
4. **Download** exports the thread table as a real CSV
   (`aau-consumption-<year>-<month>.csv`) with the thread title and type, AAUs,
   status, last-active date and thread ID. It reports AAUs per thread, not US
   dollars. Embedded or automated browsers may create the file without showing a
   download; use your normal desktop browser. Do not disable browser protections.
5. Use only real figures from your environment or the official
   [pricing & billing doc](https://learn.microsoft.com/en-us/azure/sre-agent/pricing-billing).
   Never invent rates or savings.

---

## M · Inspect AKS (pods, events, rollout) { #m-aks }

You can let the agent do this, or check directly:

- **In the portal:** app resource group → **your saved AKS cluster** → **Workloads** →
  select a deployment (e.g. `flight-ops`) → **Pods** and **Events**.
- **In your terminal** (read-only):
  ```powershell
  kubectl get pods -n aetherion
  kubectl describe deploy flight-ops -n aetherion
  kubectl rollout history deploy/flight-ops -n aetherion
  ```

---

## N · Correlate a change with rollout history & the Activity Log { #n-activity }

1. For workload changes, start with the cluster's own change record:
   ```powershell
   kubectl rollout history deploy/<service> -n aetherion
   ```
   Each revision carries the change cause recorded with it.
2. For Azure-resource changes (for example an API Management policy), open the
   resource or resource group → **Activity log** and filter by the time the tile
   went red.
3. Note the gap: changes applied straight to the cluster never appear in the
   Activity Log, which is exactly why teams route changes through a pipeline.
   Proximity in time is your strongest lead for a change-induced outage.

---

## O · Compare direct-vs-APIM (front-door problems) { #o-direct-apim }

When clients fail but the backend looks healthy, the problem is at the front door:

```powershell
# Load env once
$st = Get-Content ./scripts/.env.aetherion.json | ConvertFrom-Json

# Through the API front door (APIM)
Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
  -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } -UseBasicParsing

# Direct to the Ops Center (bypasses APIM). Inspect the body as well as HTTP status
Invoke-RestMethod "$($st.httpsUrl.TrimEnd('/'))/api/status"
```

If direct returns healthy service data but APIM fails, investigate the edge
independently. A direct HTTP 200 proves reachability, not that every service is
healthy or that the edge fault's cause has already been established.

---

Return to any challenge. Each one tells you exactly which of these procedures to
run, in order.
