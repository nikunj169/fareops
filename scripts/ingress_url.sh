#!/usr/bin/env bash
# Prints the URL of the k3d ingress (Traefik on port 8080). localhost:8080 is used when it
# answers as fare-api; otherwise (e.g. a local Jenkins owns 127.0.0.1:8080) the Mac's LAN
# address, where Colima's wildcard port forward still reaches Traefik.
for url in http://localhost:8080 "http://$(ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}'):8080"; do
    if curl -fs -m 3 "$url/health" 2>/dev/null | grep -q '"status"'; then echo "$url"; exit 0; fi
done
echo http://localhost:8080
