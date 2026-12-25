#!/bin/bash

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault auth list | grep -q '^kubernetes/' \
  || kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault auth enable kubernetes

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root sh -c \
  'vault write auth/kubernetes/config kubernetes_host="https://$KUBERNETES_PORT_443_TCP_ADDR:443"'

kubectl exec -i -n vault vault-0 -- env VAULT_TOKEN=root sh -c 'vault policy write db-ro -' <<'POL'
path "database/creds/ro" {
  capabilities = ["read"]
}
POL

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault write auth/kubernetes/role/todolist-app \
  bound_service_account_names=todolist-app \
  bound_service_account_namespaces=todolist \
  policies=db-ro ttl=15m
