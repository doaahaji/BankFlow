# BankFlow — GitOps-Based ML Model Promotion with Kargo

An end-to-end MLOps project implementing controlled machine learning
model promotion across development, staging, and production environments
using Kubernetes, Kargo, Argo CD, and GitOps.

## Overview

This project demonstrates how machine learning models can be deployed,
validated, promoted, and monitored throughout multiple environments
while ensuring that low-performing models do not reach production.

The use case is based on the UCI Bank Marketing dataset, with the
objective of predicting whether a customer will subscribe to a
bank term deposit.

Two model versions were developed to demonstrate both successful
promotion and controlled rejection of a degraded model.

## Technologies

![Python](https://img.shields.io/badge/Python-3776AB?logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-009688?logo=fastapi&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?logo=docker&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?logo=kubernetes&logoColor=white)
![Kargo](https://img.shields.io/badge/Kargo-Model_Promotion-6B46C1)
![Argo CD](https://img.shields.io/badge/Argo_CD-GitOps-EF7B4D)
![KServe](https://img.shields.io/badge/KServe-Model_Serving-326CE5)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-CI/CD-2088FF?logo=githubactions&logoColor=white)
![KitOps](https://img.shields.io/badge/KitOps-ModelKits-6B46C1)

## Project Objectives

- Train and version machine learning models.
- Containerize the inference API using Docker.
- Deploy models on Kubernetes with KServe.
- Manage environment configurations through GitOps and Kustomize.
- Orchestrate model promotions using Kargo.
- Execute automated integration, quality, and load tests.
- Require manual approval before production deployment.
- Prevent degraded models from reaching production.
- Maintain a traceable history of model releases.

## System Architecture

```mermaid
flowchart TD
    A[Bank Marketing Dataset] --> B[Model Training and Evaluation]
    B --> C[Model Artifacts]

    C --> D[FastAPI and Docker]
    C --> E[KitOps ModelKits]

    D --> F[GitHub Actions]
    E --> F

    F --> G[GitHub Container Registry]
    G --> H[Kargo Warehouse]
    H --> I[Kargo Freight]

    I --> J[Development]
    J --> K{Integration Tests}

    K -->|Passed| L[Staging]
    L --> M{Quality and Load Tests}

    M -->|Passed| N[Manual Approval]
    M -->|Failed| O[Promotion Blocked]

    N --> P[Production]

    J --> Q[GitOps Repository]
    L --> Q
    P --> Q

    Q --> R[Argo CD]
    R --> S[Kubernetes and KServe]
```

## Machine Learning Models

The dataset was divided into three independent subsets:

| Dataset | Samples |
|---|---:|
| Training | 31,647 |
| Validation | 6,782 |
| Testing | 6,782 |

The `duration` feature was excluded to prevent data leakage.

| Model | Algorithm | Release | Validation F1 | Test F1 |
|---|---|---|---:|---:|
| V1 | CatBoost | 1.0.0 | 0.5018 | 0.4825 |
| V2 | Decision Tree | 2.0.0 | 0.2463 | 0.2398 |

V1 represents the reference model, while V2 was intentionally
created as a degraded candidate to evaluate the effectiveness
of the model promotion safeguards.

## Multi-Environment Promotion

### Development

- API availability verification.
- Expected model version verification.
- Integration and prediction tests.

### Staging

- Model evaluation on 6,782 validation samples.
- Minimum F1-score: 0.35.
- Load testing with 50 requests and 5 concurrent clients.
- Maximum p95 latency: 1 second.

Only models satisfying the quality and latency requirements
are eligible for promotion to production.

### Production

- Manual promotion approval through Kargo.
- Deployment through Argo CD and KServe.
- Final inference verification.

## Experimental Results

| Verification | Release 1.0.0 | Release 2.0.0 |
|---|---|---|
| Development integration tests | Passed | Passed after retry |
| Staging quality evaluation | Passed | Failed |
| Staging load testing | Passed | Not executed |
| Production approval and promotion | Successful | Blocked |
| Production inference | Successful | Not deployed |

### Successful Promotion

```mermaid
flowchart LR
    A[Model 1.0.0] --> B[Dev: Passed]
    B --> C[Staging: Passed]
    C --> D[Manual Approval]
    D --> E[Production: Successful]

    style B fill:#dcfce7,stroke:#16a34a,color:#14532d
    style C fill:#dcfce7,stroke:#16a34a,color:#14532d
    style E fill:#dcfce7,stroke:#16a34a,color:#14532d
```

### Blocked Promotion

```mermaid
flowchart LR
    A[Model 2.0.0] --> B[Dev: Passed]
    B --> C[Staging: F1 = 0.2463]
    C --> D[Promotion Blocked]

    E[Production: Model 1.0.0]

    style B fill:#dcfce7,stroke:#16a34a,color:#14532d
    style C fill:#fee2e2,stroke:#dc2626,color:#7f1d1d
    style D fill:#fee2e2,stroke:#dc2626,color:#7f1d1d
    style E fill:#dcfce7,stroke:#16a34a,color:#14532d
```

The production environment remained healthy and continued serving
release `1.0.0` after the rejection of release `2.0.0`.

## Follow-up validation: combined Freight and Canary (30 December 2026)

The original image-only experiment above shows that v2 was rejected in staging. A second experiment completed the combined artifact promotion and an isolated Canary demonstration. The final verified state of all three Kargo stages is now **v1**, using the same combined Freight `2cd4e08318f562b637b984083c44ad31fa15fe36` (`alert-shrimp`). The original failure of v2 remains recorded in the history.

| Check | Observed result |
| --- | --- |
| Combined image + ModelKit Freight in dev | Successful verification |
| Combined Freight in staging | F1 = 0.5018 / threshold 0.35; p95 = 0.034 s / threshold 1 s |
| Combined Freight in production | Manually approved, successful verification, API returned v1 |
| Canary baseline | 30/30 successful v1 predictions |
| Canary at 20% configured weight | 200/200 successful predictions: 158 v1 (79%), 42 v2 (21%) |
| Return to the stable version | 30/30 successful v1 predictions; no v2 requests |

Both the service-image digest and ModelKit digest are recorded in each GitOps environment patch. The served weights remain embedded in the service image; the ModelKit is tracked as a separate immutable release artifact. The Canary uses a separate Argo Rollout and Service in dev (four ready v1 replicas and one ready v2 replica), so the observed 79/21 distribution is approximate replica-based traffic sharing, not an exact traffic-manager SLA or a production KServe canary. V2 was not promoted to production.

- [Original demonstration and reproduction guide](docs/REPRODUCTION.md)
- [Combined Freight and Canary experiment](docs/BUNDLE_CANARY.md)
- [Actual experiment summary](evidence/bundle-canary-20261230-185106/summary.json)
- [Complete evidence index](evidence/README.md)
