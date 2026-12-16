#!/usr/bin/env bash
# One-shot: give kibana_system its password and install the FareOps index template.
set -euo pipefail
ES=http://elasticsearch:9200
AUTH=(-u "elastic:${ELASTIC_PASSWORD}")

for _ in $(seq 60); do  # the health check can pass just before a recreated node accepts connections
    curl -fs -o /dev/null "${AUTH[@]}" "$ES" && break
    sleep 3
done

curl -fsS "${AUTH[@]}" -X POST "$ES/_security/user/kibana_system/_password" \
  -H 'Content-Type: application/json' -d "{\"password\":\"${ELASTIC_PASSWORD}\"}"
echo " kibana_system password set"

curl -fsS "${AUTH[@]}" -X PUT "$ES/_index_template/fareops" -H 'Content-Type: application/json' -d '{
  "index_patterns": ["fareops-*"],
  "template": {
    "settings": {"number_of_shards": 1, "number_of_replicas": 0},
    "mappings": {
      "dynamic_templates": [
        {"strings_as_keyword": {"match_mapping_type": "string", "unmatch": "message",
                                "mapping": {"type": "keyword", "ignore_above": 1024}}}
      ],
      "properties": {
        "@timestamp": {"type": "date"},
        "message": {"type": "text"},
        "abs_error": {"type": "float"},
        "fare_amount": {"type": "float"},
        "prediction": {"type": "float"},
        "trip_distance": {"type": "float"},
        "model_version": {"type": "keyword"},
        "pod": {"type": "keyword"},
        "http_status": {"type": "integer"},
        "fareops": {"properties": {
          "candidate_mae": {"type": "float"},
          "champion_mae": {"type": "float"},
          "version": {"type": "keyword"}
        }}
      }
    }
  }
}'
echo " index template fareops installed"
