#!/bin/sh
# First-time setup of Metabase on a cluster: creates the first administrator, an administrator API key, the
# Trino connection and the groups, then stores the key in the metabase-api-key Secret and restarts the pods that
# read it. Run it once after the first deploy. It is safe to run again: it skips what already exists.
#
# It adapts metabase/setup.sh, which does the same for Docker Compose, to a cluster. Needs kubectl, curl and jq.
#
#   NAMESPACE        the namespace Metrino is in (default metrino)
#   RELEASE          the Helm release name (default metrino)
#   CATALOG          the Trino catalog Metabase's "trino" connection reads (required: one connection reads one catalog)
#   ADMIN_EMAIL      the first administrator's email (required)
#   ADMIN_PASS       the administrator's password. If unset you are asked for it; it is never echoed or stored
#   GROUPS_TO_CREATE comma-separated Metabase groups to create (default: Analysts,Teachers). Names must match
#                    your rules file exactly
#
# The first administrator signs in with a password. Once Google sign-in is set up (Admin > Settings >
# Authentication) people sign in with Google and this account is only for emergencies, so keep its password in a
# password manager.
set -eu

NAMESPACE=${NAMESPACE:-metrino}
RELEASE=${RELEASE:-metrino}
GROUPS_TO_CREATE=${GROUPS_TO_CREATE:-Analysts,Teachers}
: "${CATALOG:?Set CATALOG to the Trino catalog to connect, for example CATALOG=example_jdbc}"
: "${ADMIN_EMAIL:?Set ADMIN_EMAIL}"

for tool in kubectl curl jq; do
    command -v "$tool" > /dev/null || { echo "bootstrap: $tool is required" >&2; exit 1; }
done

if [ -z "${ADMIN_PASS:-}" ]; then
    [ -t 0 ] || { echo "bootstrap: set ADMIN_PASS, or run this in a terminal" >&2; exit 1; }
    printf 'Metabase administrator password: ' >&2
    stty -echo
    trap 'stty echo' EXIT
    read -r ADMIN_PASS
    stty echo
    printf '\n' >&2
fi

# Metabase is only reachable inside the cluster, so use a temporary port-forward.
LOCAL_PORT=${LOCAL_PORT:-3000}
kubectl port-forward -n "$NAMESPACE" "svc/${RELEASE}-metabase-service" "$LOCAL_PORT:80" > /dev/null &
FORWARD_PID=$!
trap 'kill "$FORWARD_PID" 2> /dev/null || true' EXIT INT TERM
BASE="http://127.0.0.1:$LOCAL_PORT"

echo "bootstrap: waiting for Metabase"
tries=0
until curl -fsS "$BASE/api/health" > /dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -ge 60 ] && { echo "bootstrap: Metabase did not become healthy" >&2; exit 1; }
    sleep 5
done

# First run only: create the administrator.
SETUP_TOKEN=$(curl -fsS "$BASE/api/session/properties" | jq -r '.["setup-token"]')
if [ "$SETUP_TOKEN" != "null" ]; then
    echo "bootstrap: creating the first administrator"
    jq -n --arg token "$SETUP_TOKEN" --arg email "$ADMIN_EMAIL" --arg pass "$ADMIN_PASS" '{
        token: $token,
        user: {email: $email, first_name: "admin", last_name: "admin", password: $pass},
        prefs: {allow_tracking: false, site_name: "Metrino"}
    }' | curl -fsS "$BASE/api/setup" -H 'Content-Type: application/json' --data @- > /dev/null
else
    echo "bootstrap: Metabase is already set up"
fi

# Sign in to get a session, then create the API key with it.
SESSION=$(jq -n --arg u "$ADMIN_EMAIL" --arg p "$ADMIN_PASS" '{username: $u, password: $p, remember: false}' |
    curl -fsS "$BASE/api/session" -H 'Content-Type: application/json' --data @- | jq -r .id)
[ -n "$SESSION" ] && [ "$SESSION" != "null" ] || { echo "bootstrap: could not sign in as $ADMIN_EMAIL" >&2; exit 1; }

# group_id 2 is Administrators, which Metabase always creates.
KEY_NAME="metrino-$(date +%Y%m%d%H%M%S)"
API_KEY=$(curl -fsS "$BASE/api/api-key" -H 'Content-Type: application/json' -b "metabase.SESSION=$SESSION" \
    --data "{\"name\":\"$KEY_NAME\",\"group_id\":2}" | jq -r .unmasked_key)
[ -n "$API_KEY" ] && [ "$API_KEY" != "null" ] || { echo "bootstrap: could not create an API key" >&2; exit 1; }

api() { # api METHOD PATH [JSON_BODY]
    if [ $# -ge 3 ]; then
        curl -fsS -X "$1" "$BASE$2" -H 'Content-Type: application/json' -H "X-API-Key: $API_KEY" --data "$3"
    else
        curl -fsS -X "$1" "$BASE$2" -H "X-API-Key: $API_KEY"
    fi
}

# Store the key. Replacing the Secret's content keeps the placeholder Terraform created in place.
kubectl create secret generic metabase-api-key -n "$NAMESPACE" --from-literal=api-key="$API_KEY" \
    --dry-run=client -o yaml | kubectl apply -f - > /dev/null
echo "bootstrap: stored the API key in the metabase-api-key Secret"

# The Trino connection goes through the reverse proxy in Metabase's own pod (127.0.0.1:9090), so each query
# reaches Trino as the person who ran it. "Optimized prepared statements" must be on.
if api GET /api/database | jq -e '.data[] | select(.name == "trino")' > /dev/null; then
    echo "bootstrap: the trino connection already exists"
else
    BODY=$(jq -n --arg catalog "$CATALOG" '{
        name: "trino", engine: "starburst",
        details: {host: "127.0.0.1", port: 9090, catalog: $catalog, schema: null, user: "trino", ssl: false,
                  "prepared-optimized": true}
    }')
    api POST /api/database "$BODY" > /dev/null
    echo "bootstrap: created the trino connection to catalog $CATALOG"
fi

# Metabase's sample database holds unrelated data.
SAMPLE_ID=$(api GET /api/database | jq -r '.data[] | select(.is_sample == true) | .id')
[ -n "$SAMPLE_ID" ] && api DELETE "/api/database/$SAMPLE_ID" > /dev/null

# Groups. Administrators is built in.
EXISTING=$(api GET /api/permissions/group)
OLD_IFS=$IFS
IFS=,
for name in $GROUPS_TO_CREATE; do
    if echo "$EXISTING" | jq -e --arg n "$name" '.[] | select(.name == $n)' > /dev/null; then
        echo "bootstrap: group $name already exists"
    else
        api POST /api/permissions/group "$(jq -nc --arg n "$name" '{name: $n}')" > /dev/null
        echo "bootstrap: created group $name"
    fi
done
IFS=$OLD_IFS

# The proxy and the group syncs read the key when they start.
kubectl rollout restart deployment/metabase-deployment -n "$NAMESPACE"
kubectl rollout restart "deployment/${RELEASE}-trino-coordinator" -n "$NAMESPACE"
kubectl rollout restart deployment/web -n "$NAMESPACE" 2> /dev/null || true

cat << EOF

bootstrap: done. Still to do by hand:
  1. Metabase > Admin > Settings > Authentication: set up Google sign-in, then add people under Admin > People
     with the email they sign in with, and put each in a group.
  2. Create the web site's Google OAuth client (see docs/cloud/) if you did not pass it to Terraform.
  3. Load the dashboards if you use them (metabase/deploy-dashboards.sh).
EOF
