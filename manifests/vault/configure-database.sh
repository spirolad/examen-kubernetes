#!/bin/bash

DB_NAME=$(kubectl get secret postgres-secret -n db -o jsonpath='{.data.POSTGRES_DB}' | base64 -d)
DB_USER=$(kubectl get secret postgres-secret -n db -o jsonpath='{.data.POSTGRES_USER}' | base64 -d)
DB_PASS=$(kubectl get secret postgres-secret -n db -o jsonpath='{.data.POSTGRES_PASSWORD}' | base64 -d)

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault secrets list | grep -q '^database/' \
  || kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault secrets enable database

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault write database/config/postgres \
  plugin_name=postgresql-database-plugin \
  allowed_roles=ro \
  connection_url="postgresql://{{username}}:{{password}}@postgres.db.svc.cluster.local:5432/${DB_NAME}" \
  username="$DB_USER" password="$DB_PASS"

kubectl exec -i -n vault vault-0 -- sh -c 'cat > /tmp/creation.sql' <<SQL
CREATE ROLE "{{name}}" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';
GRANT CONNECT ON DATABASE ${DB_NAME} TO "{{name}}";
GRANT USAGE ON SCHEMA public TO "{{name}}";
GRANT SELECT ON ALL TABLES IN SCHEMA public TO "{{name}}";
ALTER DEFAULT PRIVILEGES IN SCHEMA public
GRANT SELECT ON TABLES TO "{{name}}";
SQL

kubectl exec -i -n vault vault-0 -- sh -c 'cat > /tmp/revocation.sql' <<SQL
-- Ajout par rapport au sujet : sans cette ligne, DROP ROLE échoue (le rôle reste référencé
-- par les default privileges créés à la création) et les rôles temporaires s'accumulent.
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE SELECT ON TABLES FROM "{{name}}";
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM "{{name}}";
REVOKE USAGE ON SCHEMA public FROM "{{name}}";
REVOKE CONNECT ON DATABASE ${DB_NAME} FROM "{{name}}";
DROP ROLE IF EXISTS "{{name}}";
SQL

kubectl exec -i -n vault vault-0 -- sh -c 'cat > /tmp/rollback.sql' <<SQL
DROP ROLE IF EXISTS "{{name}}";
SQL

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault write database/roles/ro \
  db_name=postgres \
  creation_statements=@/tmp/creation.sql \
  revocation_statements=@/tmp/revocation.sql \
  rollback_statements=@/tmp/rollback.sql \
  default_ttl=1h max_ttl=24h

kubectl exec -n vault vault-0 -- env VAULT_TOKEN=root vault read database/roles/ro
