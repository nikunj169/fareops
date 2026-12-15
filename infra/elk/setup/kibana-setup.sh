#!/usr/bin/env bash
# One-shot: import the FareOps data views, saved searches, visualizations and dashboard.
set -euo pipefail
curl -fsS -u "elastic:${ELASTIC_PASSWORD}" -H 'kbn-xsrf: true' \
  -X POST "http://kibana:5601/api/saved_objects/_import?overwrite=true" \
  --form file=@/kibana/fareops-dashboard.ndjson
echo
