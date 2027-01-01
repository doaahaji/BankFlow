# Reproducing the Bank Marketing demonstration

These instructions describe the archived project configuration. The eight manifests in `kargo/` and the compressed validation set are based on the original project files; the Git repository URL in the Stage manifests has been updated to the canonical BankFlow URL after the repository rename. Files under `kargo/bootstrap/` are newly prepared setup examples, not exports of the historical cluster. The complete cluster was not restarted to test these setup examples.

## 1. Prerequisites

- Docker Desktop (Linux containers) and a running Kubernetes cluster; `kubectl` with access to the intended test context.
- Argo CD in namespace `argocd`; Argo Rollouts (including AnalysisTemplate and AnalysisRun CRDs); KServe in Standard deployment mode with its required dependencies; Kargo with its Argo CD integration enabled. The original UI capture identifies Kargo v1.12.7.
- Access to the [BankFlow GitOps repository](https://github.com/doaahaji/BankFlow) and GHCR packages `ghcr.io/doaahaji/bank-marketing` and `ghcr.io/doaahaji/bank-marketing-model`. Package access may require authentication. Existing cluster installations that still reference the old repository name should update the Argo CD Application source URLs and Kargo Git credentials together before reapplying the renamed Stage manifests; keep existing pinned revisions and do not delete resources.
- Docker images `1.0.0` (v1) and `2.0.0` (v2) available with their original digests for an exact historical reproduction.

Use a fresh, isolated demonstration cluster and an appropriately configured test repository for a replay. **Do not reset the existing Git history or force-promote a rejected version.** In a fork, change the Git repository URL, image/model registry names, all hard-coded image references in stage verification expressions, and the image/digest references in the overlays to match your own resources. The original configs use branch `main` and write to it during promotions. Verify the target before enabling promotions.

## 2. Local API check

Run the following commands from the repository root in PowerShell:

```powershell
docker build --build-arg MODEL_VERSION=v1 -f release/Dockerfile.release -t bank-marketing:local-v1 release
docker run --rm -p 8000:8000 bank-marketing:local-v1
```

In a second terminal:

```powershell
Invoke-RestMethod http://localhost:8000/health
Invoke-RestMethod -Uri http://localhost:8000/predict -Method Post -ContentType 'application/json' -InFile 'release/artefacts/requete-exemple.json'
```

Expect `status: pret`, `version: v1`, and a `predictions` array containing one `yes` or `no`. Stop the container before repeating with `MODEL_VERSION=v2` and `bank-marketing:local-v2`. The API contract does not change.

## 3. Check the cluster and configuration

```powershell
kubectl config current-context
kubectl get nodes
kubectl get crd stages.kargo.akuity.io
kubectl get crd analysistemplates.argoproj.io
kubectl get crd inferenceservices.serving.kserve.io
kubectl -n argocd get pods
kubectl kustomize overlays/dev
kubectl kustomize overlays/staging
kubectl kustomize overlays/prod
```

Stop if the context points to the wrong cluster or the prerequisites are missing. For a fresh cluster, create namespaces `dev`, `staging` and `prod` and the Kargo Project `bank-marketing`. Example commands (skip namespace creation if they already exist):

```powershell
kubectl create namespace dev
kubectl create namespace staging
kubectl create namespace prod
kubectl apply -f kargo/bootstrap/project.yaml
```

Wait until the Kargo Project namespace `bank-marketing` exists. Before applying Applications, configure repository read access for Argo CD, Git read/write and registry read access for Kargo, and the `ghcr-pull` image-pull secret in each workload namespace (`dev`, `staging`, `prod`) if packages require authentication. Use the credential mechanism supported by your installed versions. Never commit access tokens, passwords, kubeconfigs or Kubernetes Secret data. Confirm that Kargo is authorized to update all three Argo CD Applications. The bootstrap Application examples include the stage authorization annotation; adjust it if your installation requires a different configuration.

Review the examples before applying (do not overwrite existing working Applications):

```powershell
kubectl apply -f kargo/bootstrap/argocd-applications.yaml
kubectl -n argocd get applications
```

Each Application should use its corresponding path `overlays/dev`, `overlays/staging` or `overlays/prod` and deploy into the matching namespace. The overlays in the committed repository represent the **final** demonstration state, not an initial empty or all-v1 state.

## 4. Register the original Kargo and analysis resources

The staging check needs `validation.csv.gz` mounted from a ConfigMap, with the exact name and key used by the AnalysisTemplate. The following commands are run from the repository root after the Kargo Project exists:

```powershell
kubectl -n bank-marketing create configmap bank-marketing-validation --from-file=validation.csv.gz=kargo/validation.csv.gz --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f kargo/analysis-dev.yaml -f kargo/analysis-staging.yaml -f kargo/analysis-prod.yaml
kubectl apply -f kargo/warehouse.yaml
kubectl apply -f kargo/stage-dev.yaml -f kargo/stage-staging.yaml -f kargo/stage-prod.yaml
kubectl -n bank-marketing get warehouses,stages,freights
kubectl -n bank-marketing get analysistemplates
```

The service-image Warehouse tracks SemVer tags. Each Stage writes the appropriate Kustomize `release-patch.yaml` using the selected image digest, commits and pushes its change, and updates Argo CD to the resulting Git revision. Verification is a separate gate: a successful promotion operation does not by itself imply that its analysis passed.

For the separate image-plus-model artifact discovery experiment, apply `kargo/warehouses-modelkits.yaml` after both referenced packages/tags exist:

```powershell
kubectl apply -f kargo/warehouses-modelkits.yaml
kubectl -n bank-marketing get warehouses,freights
```

These two Warehouses discover bundles, but the three Stage manifests use `bank-marketing-images` as their requested origin. The historical combined Freight JSON exports are in `evidence/`. Re-publishing ModelKits generates new tags; update the exact tag regexes in the combined Warehouses if needed.

## 5. Replay the experiment using the Kargo UI

Open the Kargo UI in your configured cluster and select Project `bank-marketing`.

1. Select service-image Freight `1.0.0`, promote to dev and wait for Argo CD synchronization, workload readiness and a successful dev AnalysisRun.
2. Promote the verified `1.0.0` Freight to staging. The staging Job checks the version, evaluates F1 on 6,782 examples, then sends 50 requests with concurrency 5 and checks p95 latency against 1 second. Historical validation F1 for v1 was 0.5018; staging verification succeeded.
3. Manually promote the verified `1.0.0` Freight to prod and wait for its production AnalysisRun to succeed.
4. Select the service-image Freight `2.0.0` and promote it to dev. Wait for the new pod to serve v2; if the first integration check runs against the old pod, retry verification after readiness (this happened in the historical demo).
5. Promote verified v2 to staging. Its historical F1 was 0.2463, below 0.35. The quality check fails before the load test. **Do not bypass verification or manually approve the failed Freight into production.**
6. Confirm prod remains on v1, with v2 deployed only in dev and staging. Staging's deployment may be healthy while its Kargo verification is failed.

The original expected-version expressions in all three Stage YAMLs map only tags `1.0.0` and `2.0.0` to v1/v2. If using new immutable release tags, intentionally extend these mappings before promoting; a new tag alone is not sufficient.

## 6. Collect evidence

```powershell
kubectl -n bank-marketing get stages
kubectl -n bank-marketing get freights
kubectl -n bank-marketing get promotions --sort-by=.metadata.creationTimestamp
kubectl -n bank-marketing get analysisruns --sort-by=.metadata.creationTimestamp
kubectl -n bank-marketing get jobs
kubectl -n dev get inferenceservice,pods,svc
kubectl -n staging get inferenceservice,pods,svc
kubectl -n prod get inferenceservice,pods,svc
```

For analysis details, find the appropriate Job in `bank-marketing`, then run `kubectl -n bank-marketing logs job/<job-name>` (replace the placeholder with the actual name). To test prod directly, port-forward the service and call the same API:

```powershell
kubectl -n prod port-forward svc/bank-marketing-predictor 8004:80
```

In another terminal:

```powershell
Invoke-RestMethod -Uri http://localhost:8004/predict -Method Post -ContentType 'application/json' -InFile 'release/artefacts/requete-exemple.json'
```

Expect `version: v1`. Consult the [evidence index](../evidence/README.md) for the recorded histories and screenshots.

## 7. Release publication (optional)

The original GitHub Actions workflows are manually triggered (`workflow_dispatch`). Enable Actions in repository settings if disabled and grant the repository appropriate package write access in GHCR. Run `release.yml` with a model version and a new unused SemVer tag (the workflow builds the image, tests the API and publishes its digest). Run `modelkits.yml` to publish both model packages with KitOps. The historical image publication `1.0.1` succeeded, and the historical ModelKit publication succeeded. An exact replay of the historical staging experiment still uses `1.0.0` and `2.0.0` or explicitly updated tag mappings.

## 8. Interpretation

The original image-only demonstration verifies multi-environment promotion, automated checks, manual production approval, and preservation of the accepted model when a weak release fails. The subsequent 30 December experiment successfully promoted a combined image + ModelKit Freight through all three stages and measured an approximate 79/21 Canary traffic split through a separate Argo Rollout in dev, followed by a return to v1. See [the follow-up guide](BUNDLE_CANARY.md) and [actual experimental results](../evidence/bundle-canary-20261230-185106/summary.json). The inference artifacts and validation subset are included; the original training scripts and full raw/train/test datasets are not part of this GitOps repository.
