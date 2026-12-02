# Commands

Run these from the lab folder in PowerShell 7.

## Setup

| Command | What it does |
|---|---|
| `.\scripts\provision-environment.ps1 -SubscriptionId "<id>"` | Builds your whole environment. After fixing an error, run it again. |
| Same, with `-Reconcile` | Builds everything again even when your environment is already ready and healthy. Normally a rerun only checks health. |
| Same, with `-Relocate` | Moves a failed build to another EU region, after you confirm. It never touches a finished environment. |
| Same, with `-PreflightOnly` | Checks access and capacity first, without creating anything. |
| Same, with `-ReleaseFile "<file>"` | Uses a release file from your facilitator. |
| `.\scripts\04-validate.ps1` | Checks that your environment is ready. |

## Challenges

| Command | What it does |
|---|---|
| `.\scripts\start-challenge.ps1 <N>` | Starts challenge N: 1 to 6, or A and B for the extras. |
| `.\scripts\check-challenge.ps1 <N>` | Checks your work for challenge N. |
| `.\scripts\reset-environment.ps1` | Puts the environment back to healthy. It interrupts the current incident. |
| Same, with `-ResetProgress` | Also clears the scripts’ progress record, for a fresh run. |
| `.\scripts\grant-agent-monitor-access.ps1` | Gives the agent the monitoring role it needs in Challenges 4 and 5. |

Your facilitator removes your environment after the session, so there’s no teardown command for you.
