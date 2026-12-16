#!/usr/bin/env bash
# One-shot: import the FareOps data views, saved searches, visualizations and dashboard.
set -euo pipefail
for _ in $(seq 60); do
    curl -fs -o /dev/null -u "elastic:${ELASTIC_PASSWORD}" http://kibana:5601/api/status && break
    sleep 3
done
curl -fsS -u "elastic:${ELASTIC_PASSWORD}" -H 'kbn-xsrf: true' \
  -X POST "http://kibana:5601/api/saved_objects/_import?overwrite=true" \
  --form file=@/kibana/fareops-dashboard.ndjson
echo
