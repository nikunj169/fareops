# FareOps: Self-Healing MLOps Platform

FareOps serves a NYC taxi fare prediction model (LightGBM) on a local Kubernetes cluster.
It detects data drift, retrains itself, promotes the new model through GitOps,
canary-releases it, and rolls back automatically if the new model performs worse live.

- **CI/CD**: a push to `main` triggers Jenkins (`Jenkinsfile`, GitHub hook trigger) and
  GitHub Actions (`.github/workflows/ci.yml`). The pipeline runs lint and tests, builds
  four images, runs a Trivy gate, pushes to Docker Hub (Jenkins) or GHCR (Actions), and
  makes a `deploy:` commit to [fareops-gitops](https://github.com/nikunj169/fareops-gitops).
- **Deployment**: Flux applies the GitOps repo. Argo Rollouts canary-releases `fare-api`
  (33% → analysis → 66% → 100%), and an HPA scales it from 3 to 6 pods.
- **Self-healing loop**: Prometheus fires `FareModelDrift` (PSI > 0.2) →
  loop-controller → trainer Job → MLflow registry → `model:` commit → canary → promote,
  or a `revert:` commit.
- **Observability**: Prometheus + Grafana for metrics and alerts. ELK (Filebeat →
  Logstash → Elasticsearch → Kibana) for application logs.
- **Configuration management**: Ansible roles with Ansible Vault secrets (`make up`).

## Quick start

One command: `make demo` (see [DEMO.md](DEMO.md) for URLs, credentials and a walkthrough script).
The individual steps:

```bash
make vault            # once: encrypt GITOPS_TOKEN, GRAFANA_ADMIN_PASSWORD, ELASTIC_PASSWORD
make up               # Ansible: Colima, k3d, Flux, Secrets, GitOps sync
make data             # NYC TLC datasets (baseline + replay files)
make train-initial    # first model -> MLflow -> fare-api Healthy
make elk-up           # ELK stack + Kibana dashboard (http://localhost:5601)
make replay-normal    # 15 req/s of labelled traffic
make replay-airport   # drift: watch the loop retrain and canary a new model
make train-bad        # chaos: a bad model is rolled back in Git automatically
```

Without Kubernetes: `make data && make compose-up` starts mlflow, trains v1 and serves
fare-api on `localhost:8000`.

## Layout

| Path | Contents |
|---|---|
| `services/` | `fare-api`, `trainer`, `loop-controller`, `mlflow` images and `common` library; tests per service |
| `Jenkinsfile`, `.github/workflows/ci.yml` | CI/CD pipelines ([Jenkins setup](docs/jenkins.md)) |
| `infra/ansible/` | `site.yml` + roles, Vault-encrypted `group_vars/all/vault.yml` (not committed) |
| `infra/elk/` | ELK Docker Compose stack, Logstash pipeline, Kibana dashboard |
| `docker-compose.yml` | Local cluster-free stack |
| `scripts/` | data preparation, traffic replay, GitOps marker tool, dashboard generator |
| `docs/` | demo runbook, deviations log, Jenkins setup, report sources |

Team: Nikunj Mahajan (IMT2023068), Akshat Tyagi (IMT2023551).
