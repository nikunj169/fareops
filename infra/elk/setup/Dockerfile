# One-shot setup jobs (kibana_system password, index template, Kibana saved objects).
# Build context: infra/elk. Files are baked in for the same reason as logstash/Dockerfile.
FROM docker.elastic.co/elasticsearch/elasticsearch:8.19.26
COPY setup/es-setup.sh setup/kibana-setup.sh /setup/
COPY kibana/fareops-dashboard.ndjson /kibana/fareops-dashboard.ndjson
