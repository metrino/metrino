gofmt_then_test := 'unformatted=$(gofmt -l .); [ -z "$unformatted" ] || { echo "Not gofmt-formatted:"; echo "$unformatted"; exit 1; }; go test ./...'

default:
	just --list

compose-up:
	docker compose up --build

compose-down:
	docker compose down

reset:
	docker compose down -v
	just compose-up

test:
	postman collection run "./postman/collections/Integration Tests" \
		-e postman/environments/Testing\ Environment.environment.yaml

# The reverse proxy's tests and the shared Metabase client's (trino/identity), then the web server's (web).
# Each first fails on Go that gofmt would change, as CI does. Needs docker.
test-go:
	docker run --rm -v "{{justfile_directory()}}/trino/identity:/src" -w /src golang:1.27.3 sh -c '{{gofmt_then_test}}'
	docker run --rm -v "{{justfile_directory()}}/web:/src" -w /src golang:1.27.3 sh -c '{{gofmt_then_test}}'

# The OPA policy tests, with the sample rules compose uses. The second run is the web OPA's authorization
# policy, which keeps its API read-only. Needs docker.
test-opa:
	docker run --rm -v "{{justfile_directory()}}/helm/opa:/policy:ro" -v "{{justfile_directory()}}/opa:/rules:ro" openpolicyagent/opa:1.21.2-static test /policy /rules -v
	docker run --rm -v "{{justfile_directory()}}/helm/opa-web:/authz:ro" openpolicyagent/opa:1.21.2-static test /authz -v

web-dev:
	cd web/frontend && npm run dev

helm-template image_tag:
	helm template my-amazing-chart ./helm -n abcd \
		--set trino.identityImage.tag="{{image_tag}}" \
		-f example-values.yaml

# Renders the chart with its defaults, example-values.yaml and each helm/ci/*-values.yaml, as CI does, and fails if
# any doesn't render (helm/ci/render.sh). Needs helm, and the chart's dependencies from `helm dependency build ./helm`.
test-helm:
	helm/ci/render.sh

# Asks for the client secret and passes it to kubectl on stdin, so it stays out of your shell history and kubectl's
# command line. client_id is the Google OAuth client's ID, which isn't a secret. Only needed with
# trino.directAccess.enabled, and Trino doesn't start without it then. Trino reads it at startup, so restart Trino
# after changing it.
# Creates the trino-oauth2-secret Secret: the Google OAuth client for signing in to Trino directly.
create-trino-oauth-secret namespace client_id:
	#!/usr/bin/env bash
	set -euo pipefail
	read -rsp "Google OAuth client secret: " CLIENT_SECRET; echo
	printf '%s' "$CLIENT_SECRET" | kubectl create secret generic trino-oauth2-secret -n "{{namespace}}" \
		--from-literal=CLIENT_ID="{{client_id}}" \
		--from-file=CLIENT_SECRET=/dev/stdin

# Asks for the client secret, as above, and makes a new cookie secret. Needed with web.enabled; the web pod
# doesn't start without it.
# Creates the web-oauth2-proxy Secret: the web panel's Google OAuth client, for oauth2-proxy.
create-web-oauth-secret namespace client_id:
	#!/usr/bin/env bash
	set -euo pipefail
	read -rsp "Google OAuth client secret: " CLIENT_SECRET; echo
	TEMP_DIR=$(mktemp -d)
	trap 'rm -rf "$TEMP_DIR"' EXIT
	(umask 077; openssl rand -base64 32 | tr -d '\n' | tr -- '+/' '-_' > "$TEMP_DIR/cookie-secret")
	printf '%s' "$CLIENT_SECRET" | kubectl create secret generic web-oauth2-proxy -n "{{namespace}}" \
		--from-literal=client-id="{{client_id}}" \
		--from-file=client-secret=/dev/stdin \
		--from-file=cookie-secret="$TEMP_DIR/cookie-secret"

create-login-secrets namespace:
	#!/usr/bin/env bash
	set -euo pipefail
	METABASE_PASSWORD=$(openssl rand -base64 24)
	PROMETHEUS_PASSWORD=$(openssl rand -base64 24)
	TEMP_FILE=$(mktemp)
	trap 'rm -f "$TEMP_FILE"' EXIT
	echo $METABASE_PASSWORD   | htpasswd -i -B -C 10 $TEMP_FILE metabase
	echo $PROMETHEUS_PASSWORD | htpasswd -i -B -C 10 $TEMP_FILE prometheus
	kubectl create secret generic trino-password -n "{{namespace}}" \
		--from-literal=metabase=$METABASE_PASSWORD \
		--from-literal=prometheus=$PROMETHEUS_PASSWORD \
		--from-file=password.db=$TEMP_FILE

create-shared-secret namespace:
	#!/usr/bin/env bash
	set -euo pipefail
	SECRET=$(openssl rand -base64 24)
	kubectl create secret generic trino-internal-secret -n "{{namespace}}" \
		--from-literal=INTERNAL_SHARED_SECRET=$SECRET

# A self-signed certificate for Trino's HTTPS, in two keys: trino.pem (the key and the certificate, which Trino
# serves) and trino.crt (the certificate alone, which the reverse proxy and Prometheus trust). release is the Helm
# release name, which names Trino's Service. Valid for 825 days: to renew, delete the Secret, rerun this, and
# restart Trino, Metabase and Prometheus.
# Creates the trino-tls Secret: Trino's self-signed certificate for HTTPS.
create-tls-secret namespace release:
	#!/usr/bin/env bash
	set -euo pipefail
	# The Trino chart's Service name (trino.fullname, assuming no nameOverride or fullnameOverride).
	HOST="{{release}}-trino"
	[ "{{release}}" = trino ] && HOST=trino
	TEMP_DIR=$(mktemp -d)
	trap 'rm -rf "$TEMP_DIR"' EXIT
	just trino-cert "$TEMP_DIR" 825 "$HOST" "$HOST.{{namespace}}" \
		"$HOST.{{namespace}}.svc" "$HOST.{{namespace}}.svc.cluster.local" localhost
	kubectl create secret generic trino-tls -n "{{namespace}}" \
		--from-file=trino.pem="$TEMP_DIR/trino.pem" \
		--from-file=trino.crt="$TEMP_DIR/trino.crt"

# Committed, so compose works without running this; rerun it to replace the certificate. Local dev only: the key
# is not a secret.
# Writes compose's self-signed certificate for Trino's HTTPS to trino/tls.
dev-cert:
	#!/usr/bin/env bash
	set -euo pipefail
	mkdir -p trino/tls
	just trino-cert trino/tls 3650 trino localhost
	# Readable by the Trino container's user, whatever user owns the file.
	chmod 644 trino/tls/trino.pem

# Writes a self-signed certificate for the given DNS names to dir: trino.pem, Trino's keystore (the key and the
# certificate in one file), and trino.crt, the certificate for clients to trust. Clients such as Go and
# Prometheus check only the names (subject alternative names), not the CN.
[private]
trino-cert dir days +names:
	#!/usr/bin/env bash
	set -euo pipefail
	cd "{{dir}}"
	SAN=$(printf 'DNS:%s,' {{names}})
	openssl req -x509 -newkey rsa:2048 -nodes -days {{days}} -subj "/CN=trino" \
		-addext "subjectAltName=${SAN%,}" -keyout trino.key -out trino.crt
	cat trino.key trino.crt > trino.pem
	rm trino.key

dev-docs:
	npm run docs:dev
