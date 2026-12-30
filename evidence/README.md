# Experimental evidence

The files below are copies from the original Bank Marketing demonstration, not newly generated experimental results.

| File | What it documents |
| --- | --- |
| [rapport-captures.pdf](rapport-captures.pdf) | Original 15-page illustrated project report: API, KServe, GitOps, promotions, release and ModelKit publication |
| [docker-predict-v1-et-v2.png](docker-predict-v1-et-v2.png) | HTTP 200 results from the local API for both model versions |
| [kserve-dev-prediction-et-etat.png](kserve-dev-prediction-et-etat.png) | Ready KServe predictor and successful dev request |
| [promotions-et-analyses-v1.png](promotions-et-analyses-v1.png) | Successful promotion operations and analyses for v1 in dev, staging and prod |
| [blocage-f1-v2.png](blocage-f1-v2.png) | Staging Job rejects v2: F1 = 0.2463 on 6,782 rows, below 0.35 |
| [pipeline-v2-bloquee.png](pipeline-v2-bloquee.png) | Final pipeline state: v2 dev verified, v2 staging failed, v1 production preserved |
| [historique-promotions-kargo.txt](historique-promotions-kargo.txt) | Exported promotion operations; no v2 production promotion |
| [historique-analyses.txt](historique-analyses.txt) | Successful and failed AnalysisRuns, including v2 retry in dev and staging failure |
| [historique-git.txt](historique-git.txt) | Git commit history for traceability |
| [workflow-publication-image.png](workflow-publication-image.png) | Historical successful GitHub Actions image-publication run (and earlier failed attempt) |
| [publication-modelkits.png](publication-modelkits.png) | Successful publication of both versioned ModelKits |
| [freight-1.0.0.json](freight-1.0.0.json) / [capture-freight-1.0.0.png](capture-freight-1.0.0.png) | Combined image and ModelKit Freight for v1 |
| [freight-2.0.0.json](freight-2.0.0.json) / [capture-freight-2.0.0.png](capture-freight-2.0.0.png) | Combined image and ModelKit Freight for v2 |

The two `capture-freight` images are readable visualizations of Kubernetes exports; the JSON files preserve the corresponding records. They show artifact association/discovery rather than complete promotion of those combined Freights. The historical promotion and AnalysisRun records must be read separately: a promotion operation may succeed while the subsequent verification fails.

## Follow-up experiment (2026-12-30)

The combined v1 Freight was subsequently promoted through dev, staging and prod, and a separate dev Canary experiment measured actual request sharing. The following records are new experimental evidence, not recreated screenshots.

| File | Observation |
| --- | --- |
| [Completed run summary](bundle-canary-20261230-185106/summary.json) | Both objectives completed; 158 v1 and 42 v2 responses out of 200; rollback result |
| [Stages](bundle-canary-20261230-185106/stages.txt) | Same combined Freight verified in all three stages |
| [Promotions](bundle-canary-20261230-185106/promotions.txt) and [analyses](bundle-canary-20261230-185106/analysisruns.txt) | Historical promotion and gate outcomes, including retries |
| [Dev bundle](bundle-canary-20261230-185106/dev-bundle.json), [staging bundle](bundle-canary-20261230-185106/staging-bundle.json), [prod bundle](bundle-canary-20261230-185106/prod-bundle.json) | Both immutable artifact references and verification per environment |
| [Staging test log](bundle-canary-20261230-185106/staging-analysis.log) | F1 0.5018 and p95 0.034 s, both above/below their acceptance thresholds as appropriate |
| [Canary state](bundle-canary-20261230-185106/02-canary-rollout.json) and [traffic sample](bundle-canary-20261230-185106/02-canary-traffic.json) | Four ready stable replicas, one ready candidate, and 79/21 observed traffic split |
| [Restored traffic](bundle-canary-20261230-185106/03-restored-traffic.json) | All 30 requests reach v1 after returning to stable |
| [Partial earlier run](bundle-canary-20261230-184455/staging-before-retry.log) | First staging analysis reached an old v2 pod before v1 readiness; retry required |

The follow-up demonstrated a combined Freight promotion and a replica-based Argo Rollouts Canary in dev, not an exact traffic-manager split or KServe-native production Canary.
