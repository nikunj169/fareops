# FareOps demo

## Start it (one command)

```bash
cd ~/fareops
make demo                 # 8 GB Mac: platform + model, ELK started later (see below)
WITH_ELK=1 make demo      # 16 GB+: also starts ELK and imports the Kibana dashboard
```

`make demo` (`scripts/demo.sh`) is safe to re-run. It:

1. builds the platform with the Ansible roles (`make up`): Colima VM (6 vCPU, 5 GiB,
   2 GiB in-VM swap), k3d cluster, Flux, and Secrets from the Ansible Vault;
2. downloads the NYC taxi datasets if they are missing;
3. waits for Flux to apply `fareops-gitops`: Argo Rollouts, Prometheus, Grafana,
   Filebeat, MLflow, loop-controller and fare-api with its HPA;
4. trains model v1 if no model is being served yet;
5. prints the URLs below.

**First run on a new machine:** about 2.5 GB of images. That is 15 minutes on a fast
connection and over an hour at 0.5 MB/s. Re-runs take about 1 minute.

**First time only**, before `make demo`:

```bash
export GH_USER=nikunj169 GITOPS_TOKEN=<fine-grained PAT> GRAFANA_ADMIN_PASSWORD=<choose> \
       ELASTIC_PASSWORD=<choose>
make vault        # encrypts the secrets into infra/ansible/group_vars/all/vault.yml
```

## URLs and credentials

| What | Where | Login |
|---|---|---|
| fare-api (via ingress) | `$(scripts/ingress_url.sh)/info` | none |
| Grafana: **"FareOps - self-healing model"** | `make ui-grafana` → http://localhost:3000 | `admin` / `$GRAFANA_ADMIN_PASSWORD` |
| Kibana: **"FareOps - application logs"** | `make elk-up` → http://localhost:5601 | `elastic` / `make elk-password` |
| MLflow registry | `make ui-mlflow` → http://localhost:5000 | none |
| Argo Rollouts canary | `kubectl argo rollouts get rollout fare-api -n fareops --watch` | none |

`scripts/ingress_url.sh` prints `http://localhost:8080`. On the project Mac, a local
Jenkins owns `127.0.0.1:8080`, so it prints the LAN address (`http://<ip>:8080`)
instead. The `make replay-*` targets use it automatically.

## Walkthrough script

Open four terminals: **T1** replay, **T2** Argo watch, **T3** Grafana port-forward,
**T4** commands.

1. **Serving (20 s).** In T4:
   ```bash
   URL=$(scripts/ingress_url.sh)
   curl -s $URL/info
   curl -s -X POST $URL/predict -H 'content-type: application/json' \
     -d '{"pickup_datetime":"2024-02-03T08:15:00","trip_distance":2.4,"passenger_count":1,"PULocationID":161,"DOLocationID":237}'
   ```
   Expected: `{"fare_prediction":14.39,"model_version":"1"}`. Say: "A LightGBM fare
   model served by an Argo Rollout; v1 came from MLflow."
2. **Traffic and metrics (40 s).** T1: `make replay-normal`. Grafana shows about
   15 req/s, live MAE about 1.8 USD, and PSI near 0.
3. **Autoscaling (2–3 min).** In a spare terminal, `make replay-burst` (60 req/s).
   Then `kubectl -n fareops get hpa fare-api --watch`: CPU goes above 70% and the HPA
   scales the Rollout from 3 to 4 pods (measured: rescale after about 90 s). Stop the
   burst; it scales back after 5 min.
4. **Drift → self-healing (about 10 min; start it, then talk over it).** Stop T1 and
   run `make replay-airport`. Airport trips are 5.5× longer than the baseline.
   - PSI jumps above 0.2 and MAE rises to about 6 USD.
   - About 3 min later `FareModelDrift` fires. The loop-controller starts a trainer
     Job, MLflow registers v2, and a `model:` commit appears in fareops-gitops.
   - T2 shows the canary at 33%, then the AnalysisRun (canary vs stable MAE), then 100%.
5. **Chaos: automatic rollback (about 5 min).** `make train-bad` registers a model
   trained on shuffled labels.
   - The canary MAE ratio is about 10×, so the analysis fails and the Rollout aborts.
   - The loop-controller commits `revert: model v3 failed canary analysis, back to v2`.
   - Show the audit trail:
     `git -C ~/fareops-gitops log --format='%h | %an | %s' -6`
6. **Logs in Kibana (start right after step 5).** Stop the replay (Ctrl-C in T1), then
   `make elk-up` (about 5–12 min on the 8 GB Mac). Filebeat backfills everything it
   had not shipped yet: the prediction CSVs and the pod logs still on the node, including
   trainer Jobs from the last 30 min. Open **"FareOps - application logs"**:
   - predictions and mean absolute error per model version: v1 under drift, then v2;
   - requests by pod, showing the canary split;
   - **Self-healing loop events**: the trainer's `evaluated / registered / gitops`
     events and the watcher's promotion and rollback.
7. **Code change → production (CI/CD).** Edit something visible (for example the `/info`
   payload), open a PR and merge it. GitHub Actions (or Jenkins, see
   `docs/jenkins.md`) tests, builds, scans and pushes the images, then commits
   `deploy:` to fareops-gitops. Flux and Argo canary it out. Refresh `/info`.

## Hardware notes (8 GB Apple-Silicon Mac, measured)

- **The cluster alone runs comfortably:** load about 2 on 6 vCPUs, about 2 GB free in the VM.
- **ELK at the same time as replay traffic** pushed the VM into swap. With 4 vCPUs and
  6 GiB it also pushed the Mac into heavy swapping. The fare-api pods then failed
  readiness (1 of 4 Ready), and Kibana took minutes to render. Hence ELK is started
  after the live scenarios, and the replay is stopped while it runs.
- **Close other heavy apps before a demo** (browsers with many tabs, IDEs, Docker
  Desktop). The VM's memory competes with them.
- **The `make up` roles apply three VM fixes on every run:**
  - a 2 GiB swap file;
  - no proactive memory compaction and no THP defrag (`kcompactd` had looped at about
    40% CPU);
  - `host.k3d.internal` pinned in CoreDNS, so Filebeat can reach Logstash after any
    restart.

## Without Kubernetes

```bash
make data && docker compose up --build    # mlflow -> trainer (v1) -> fare-api
curl -s localhost:8000/info
```

## Reset and teardown

- **Back to model v1:** see `docs/demo-runbook.md` §4, "Reset between rehearsals".
- **Stop everything:** `make elk-down && make down`. The VM and its data are kept;
  `make demo` resumes.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Pods stuck in `ContainerCreating` for many minutes | Slow or interrupted registry downloads. `docker restart k3d-fareops-server-0` resets the node's containerd, then run `make up` (it re-pins CoreDNS). |
| `curl localhost:8080` answers with a Jenkins page | Expected on the project Mac; use `scripts/ingress_url.sh`. |
| fare-api pods not Ready, API timeouts | Memory pressure: `make elk-down`, stop replay, close other apps. |
| Kibana shows no data | Check that Filebeat is up (`kubectl -n logging logs ds/filebeat`) and that ELK is running; it ships to Logstash on `host.k3d.internal:5044`. |
| Low disk | Needs about 15 GB free. Prune unused images: `docker image prune -a -f && docker builder prune -f`. |
