# Commands

Use **PowerShell 7** from the lab/kit root. Scripts bind local state, the assigned
subscription and an isolated kubeconfig; they do not use an unrelated selected cluster.

## Provisioning

| Command | Purpose |
|---|---|
| `.\scripts\provision-environment.ps1 -SubscriptionId "<id>"` | The normal attendee entry point: stable groups, approved prebuilt release, HTTPS/report and required validation |
| Same command with `-PreflightOnly` | Read-only resource/permission/capacity checks; no registrations or state writes |
| Same command with `-ReleaseFile "<approved-json>"` | Use a facilitator-approved digest-only release file |
| `.\scripts\04-validate.ps1` | Validate images, service/edge health, trusted HTTPS, load and monitoring; only then record ready |

Rerun the **same command** after fixing a failure. Saved region, names, credentials
and healthy image are reused. Normal attendees do not run image builds.

## Running the hack

| Command | Purpose |
|---|---|
| `.\scripts\start-challenge.ps1 <N>` | Start/brief core challenge 1-6 |
| `.\scripts\check-challenge.ps1 <N>` | Check objective evidence and labelled self-attestation |
| Use `A` or `B` instead of `<N>` | Run/check an optional extra |
| `.\scripts\reset-environment.ps1` | Restore and verify the same environment's baseline |
| Same reset with `-ResetProgress` | Also clear live-script progress for a fresh run, not browser storage |
| `.\scripts\grant-agent-monitor-access.ps1` | Repair the agent's required monitoring role in your own subscription; start C4/C5 also ensures it |

Follow the storyline order; commands do not enforce a linear unlock. Browser progress
is manually marked and does not read the live grader.

## Recovery, not normal setup

```powershell
.\scripts\attach-environment.ps1 -SubscriptionId "<id>" -ResourceGroup "rg-aetherion"
.\scripts\04-validate.ps1
```

Attachment recovers actual deployment/image/credential metadata without renaming resources.
Use `-Force` only to explicitly replace existing local state. It is not proof of readiness.

The numbered deployment scripts are stages of the wrapper, not a second required checklist.
An explicit legacy `-BuildImage` path retains ACR compatibility; it is not an automatic fallback.

## Cleanup

**Facilitators own cleanup through the private event roster.** There is no attendee
“delete all subscriptions/groups” command. Keep local state private, and ask the
facilitator if you need to repeat the workshop.
