#!/usr/bin/env bash
# One command from nothing to a running FareOps demo: `make demo`. Safe to re-run.
#   cluster (Ansible roles + Vault) -> datasets -> GitOps sync -> model v1 [-> ELK + Kibana]
# ELK starts here only with WITH_ELK=1 (16 GB+ machines). On an 8 GB Mac it starves the
# cluster under traffic, so run it after the scenarios: `make elk-up` (Filebeat backfills).
set -euo pipefail
cd "$(dirname "$0")/.."
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

step "Platform: Colima, k3d, Flux, Secrets (make up)"
make up

if [[ ! -f "$HOME/fareops-data/datasets/baseline.parquet" ]]; then
    step "Datasets (make data)"
    make data
fi
[[ -x .venv/bin/python ]] || make venv

step "Waiting for Flux to apply fareops-gitops"
flux reconcile source git fareops-gitops >/dev/null
for ks in infrastructure apps; do  # created by the root `cluster` Kustomization on its first sync
    until kubectl -n flux-system get "kustomization/$ks" >/dev/null 2>&1; do sleep 5; done
done
kubectl -n flux-system wait kustomization/infrastructure --for=condition=Ready --timeout=30m
kubectl -n flux-system wait kustomization/apps --for=condition=Ready --timeout=30m
# `wait Available` rather than `rollout status`: a slow first image pull can outlast the
# Deployment's 10-minute progress deadline without anything being wrong.
kubectl -n fareops wait deploy/mlflow deploy/loop-controller --for=condition=Available --timeout=60m

if [[ "$(kubectl -n fareops get rollout fare-api -o jsonpath='{.status.availableReplicas}')" -gt 0 ]] 2>/dev/null; then
    step "A model is already being served; skipping initial training"
else
    step "Training model v1 (make train-initial)"
    make train-initial
    kubectl -n fareops wait --for=condition=complete job -l app=trainer,mode=initial --timeout=45m
    kubectl argo rollouts status fare-api -n fareops --timeout 45m
fi

if [[ "${WITH_ELK:-0}" == 1 ]]; then
    step "ELK stack + Kibana dashboard (make elk-up)"
    make elk-up
fi

URL=$(scripts/ingress_url.sh)
step "Ready"
cat <<MSG
  fare-api     $URL/info          (POST $URL/predict)
  Kibana       make elk-up, then http://localhost:5601   user elastic, password: make elk-password
  Grafana      make ui-grafana   -> http://localhost:3000 (admin / \$GRAFANA_ADMIN_PASSWORD)
  Argo canary  kubectl argo rollouts get rollout fare-api -n fareops --watch
  Traffic      make replay-normal   then   make replay-airport   (drift)   |   make train-bad (chaos)
MSG
