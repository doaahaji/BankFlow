# Complete combined-Freight and Canary demonstrations

This follow-up experiment keeps the original image-only demonstration and the historical failure of v2 in staging intact. It selects the original paired v1 Freight and records the service image and ModelKit as immutable references in each environment. The ModelKit is tracked alongside the service image; the deployed image carries the trained model, rather than downloading the ModelKit at runtime.

## Prerequisites

Use the existing Docker Desktop cluster and the cloned Bank Marketing GitOps repository. The verified v1 combined Freight must exist in `bank-marketing`, and the original Kargo dev/staging/production stages, Argo CD applications, AnalysisTemplates and GHCR credentials must be configured. This script assumes the combined v1 promotion was already initiated in dev and staging. The user approves production manually only after the preceding gates have succeeded. The script will stop rather than override failed checks.

From the repository root in PowerShell, run `& ([scriptblock]::Create((Get-Content -Raw -LiteralPath 'scripts/finish-demo.ps1')))`. Watch the logs. When prompted after staging verification, enter `PROMOTE` to explicitly approve production. If a verification started before the expected model was ready, the script waits for v1 and requests one fresh analysis; it will not approve a failed result. The script writes only real observations to a timestamped `evidence/bundle-canary-*/` folder. A missing `summary.json` means the run did not finish successfully.

## Canary experiment

The independent `bank-marketing-canary-demo` Argo Rollout and ClusterIP Service run in `dev`, with a distinct label selector from the KServe predictor. There are five replicas. The stable configuration starts with v1, then the candidate patch introduces v2 at `setWeight: 20` and pauses. Without a traffic manager, this is a replica-based, approximate distribution (four ready v1 pods, one ready v2 pod). The client sends 200 independent HTTP prediction requests from inside the cluster to the shared Service, recording the version returned by every successful request. It saves the observed counts and verifies that both versions receive requests. The independent test never changes the production service. Finally the stable manifest is reapplied, and a fresh sample verifies that only v1 answers. Because v2 previously failed the quality gate, it is not advanced to production. This demonstrates actual request sharing and a return to stable, not a precise router-enforced 80/20 SLA or a KServe-native canary.

The script leaves the isolated Rollout serving v1 after a successful experiment. The three original KServe environments remain separate from this extra test. No real results are claimed here until the run has finished; inspect the generated summary and actual logs for evidence. To manually repeat the experiment, review the manifests and script, preserve the prior evidence, and verify that the cluster and credentials are authorized for the same test repository.

Do not commit token values, kubeconfig files, or Kubernetes Secret objects. The runner does not export Secrets.

## Recorded results (30 December 2026)

The follow-up run completed and produced [summary.json](../evidence/bundle-canary-20261230-185106/summary.json). All three stages verified the same v1 Freight; staging obtained F1 = 0.5018 and p95 = 0.034 s. During the paused 20% Canary, 158 of 200 requests reached v1 and 42 reached v2, with no inference errors. After reapplying the stable configuration, all 30 requests reached v1. Production continued serving v1. The first partial run is retained separately as evidence of the staging retry; it is not the completed experiment.
