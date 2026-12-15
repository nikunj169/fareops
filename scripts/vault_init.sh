#!/usr/bin/env bash
# Writes infra/ansible/group_vars/all/vault.yml from exported secrets and encrypts it with
# Ansible Vault. Plaintext only ever exists in this pipe; the file on disk is ciphertext.
set -euo pipefail
PASS_FILE="${VAULT_PASS:-$HOME/.fareops-vault-pass}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/infra/ansible/group_vars/all/vault.yml"

: "${GITOPS_TOKEN:?export GITOPS_TOKEN first}"
: "${GRAFANA_ADMIN_PASSWORD:?export GRAFANA_ADMIN_PASSWORD first}"
: "${ELASTIC_PASSWORD:?export ELASTIC_PASSWORD first}"

if [[ ! -f "$PASS_FILE" ]]; then
    (umask 077 && openssl rand -base64 32 > "$PASS_FILE")
    echo "created vault password file $PASS_FILE (keep it out of Git; back it up)"
fi

python3 -c 'import json, os
for k in ("GITOPS_TOKEN", "GRAFANA_ADMIN_PASSWORD", "ELASTIC_PASSWORD"):
    print(f"vault_{k.lower()}: {json.dumps(os.environ[k])}")' \
  | ansible-vault encrypt --vault-password-file "$PASS_FILE" --output "$OUT" -
chmod 600 "$OUT"
echo "wrote encrypted $OUT"
