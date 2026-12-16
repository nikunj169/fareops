SHELL := /bin/bash
.PHONY: demo up down venv data test vault replay-burst elk-up elk-down elk-password compose-up compose-down replay-normal replay-airport ui-grafana ui-mlflow ui-prometheus

VAULT_PASS ?= $(HOME)/.fareops-vault-pass
VAULT_ARGS := $(if $(wildcard $(VAULT_PASS)),--vault-password-file $(VAULT_PASS),)
INGRESS_URL = $(shell scripts/ingress_url.sh)

demo:
	scripts/demo.sh

up:
	cd infra/ansible && ansible-playbook $(VAULT_ARGS) site.yml

down:
	cd infra/ansible && ansible-playbook $(VAULT_ARGS) teardown.yml

vault:
	VAULT_PASS=$(VAULT_PASS) scripts/vault_init.sh

elk-up:
	cd infra/ansible && ansible-playbook $(VAULT_ARGS) site.yml --tags elk

elk-password:
	@ansible-vault view $(VAULT_ARGS) infra/ansible/group_vars/all/vault.yml | sed -n 's/^vault_elastic_password: "\(.*\)"/\1/p'

elk-down:
	ELASTIC_PASSWORD=unused docker compose -f infra/elk/docker-compose.yml down  # the password is only needed to start

compose-up:
	docker compose up -d --build

compose-down:
	docker compose down

venv:
	python3.11 -m venv .venv && .venv/bin/pip install -r scripts/requirements-host.txt

data: venv
	.venv/bin/python scripts/prepare_data.py --out $(HOME)/fareops-data

ui-grafana:
	kubectl -n monitoring port-forward svc/grafana 3000:3000
ui-mlflow:
	kubectl -n fareops port-forward svc/mlflow 5000:5000
ui-prometheus:
	kubectl -n monitoring port-forward svc/prometheus 9090:9090
replay-normal:
	.venv/bin/python scripts/replay.py --file $(HOME)/fareops-data/datasets/replay_normal.parquet --rps 15 --url $(INGRESS_URL)
replay-airport:
	.venv/bin/python scripts/replay.py --file $(HOME)/fareops-data/datasets/replay_airport.parquet --rps 15 --url $(INGRESS_URL)
replay-burst:
	.venv/bin/python scripts/replay.py --file $(HOME)/fareops-data/datasets/replay_normal.parquet --rps 60 --url $(INGRESS_URL)

train-%:
	@kubectl -n fareops port-forward svc/loop-controller 18000:8000 >/dev/null 2>&1 & PF=$$!; sleep 3; \
	  curl -fsS -X POST "localhost:18000/train?mode=$*"; echo; kill $$PF
