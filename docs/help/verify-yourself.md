# Check the agent's work yourself

Use these to confirm what the agent tells you. They only read; they change nothing.

## Pods and rollouts

```powershell
kubectl get pods -n aetherion
kubectl describe deploy flight-ops -n aetherion
kubectl rollout history deploy/flight-ops -n aetherion
```

## What changed, and when

- Workload changes: `kubectl rollout history deploy/<service> -n aetherion` shows each revision and its change cause.
- Azure changes, such as an API Management policy: open the resource group → **Activity log** and filter by when the problem started.

Changes made straight to the cluster don’t appear in the Activity log.

## The API front door

When customers fail but the board looks healthy, compare a direct call with a call through API Management:

```powershell
$st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
(Invoke-WebRequest "http://$($st.gatewayIp)/api/status" -SkipHttpErrorCheck).StatusCode
(Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
    -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
    -SkipHttpErrorCheck).StatusCode
```

If the direct call returns 200 but the API Management call fails, the problem is at the front door.
