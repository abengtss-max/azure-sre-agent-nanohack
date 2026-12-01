# Check the agent's work yourself

Used in [Challenge 1](../challenges/01-onboard-and-baseline.md#part-b-baseline-and-live-report) and [Challenge 5](../challenges/05-major-incident.md#steps). Use these to confirm what the agent tells you. They only read; they change nothing.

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

When customers fail but the Operations Center looks healthy, compare a direct call with a call through API Management:

```powershell
$st = Get-Content .\scripts\.env.aetherion.json -Raw | ConvertFrom-Json
(Invoke-WebRequest "http://$($st.gatewayIp)/api/status" -SkipHttpErrorCheck).StatusCode
(Invoke-WebRequest "$($st.apimGatewayUrl)/aetherion/api/status" `
    -Headers @{ 'Ocp-Apim-Subscription-Key' = $st.apimSubscriptionKey } `
    -SkipHttpErrorCheck).StatusCode
```

If the direct call returns 200 but the API Management call fails, the problem is at the front door.

## A value in Application Insights

1. In the [Azure portal](https://portal.azure.com), open `aetherion-appi`.
2. Select **Performance** for response times, or **Failures** for failed requests.
3. Set the same time range as your live report.
4. Compare the value with your report. Small differences are normal while new data arrives.

[← Back to Challenge 1, Part B](../challenges/01-onboard-and-baseline.md#part-b-baseline-and-live-report)
