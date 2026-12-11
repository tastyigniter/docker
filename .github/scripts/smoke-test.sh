#!/usr/bin/env bash
# Start the compose stack with a locally built image, install from env vars,
# and check the storefront, the admin login page and the install state.
#
#   IMAGE_TAG=local .github/scripts/smoke-test.sh
set -euo pipefail

cd "$(dirname "$0")/../.."

export TASTYIGNITER_IMAGE="${TASTYIGNITER_IMAGE:-tastyigniter/tastyigniter}"
export TASTYIGNITER_TAG="${IMAGE_TAG:-local}"
export HTTP_PORT="${HTTP_PORT:-8080}"
export HTTPS_PORT="${HTTPS_PORT:-8443}"
PROJECT="ti-smoke-$$"

cp .env.example .env.smoke
cat >> .env.smoke <<EOF
APP_URL=http://localhost:${HTTP_PORT}
TI_ADMIN_NAME=Smoke Test
TI_ADMIN_EMAIL=smoke@example.com
TI_ADMIN_PASSWORD=Smoke-Test-123!
TI_LOCATION_ADDRESS=1 Test Street
TI_LOCATION_POSTCODE=AB1 2CD
TI_LOCATION_COUNTRY=GB
EOF

compose() {
    docker compose -p "$PROJECT" --env-file .env.smoke -f compose.yaml "$@"
}

cleanup() {
    status=$?
    if [ $status -ne 0 ]; then
        compose logs --no-color web queue scheduler || true
    fi
    compose down -v --remove-orphans >/dev/null 2>&1 || true
    rm -f .env.smoke
    exit $status
}
trap cleanup EXIT

export TASTYIGNITER_ENV_FILE=.env.smoke

compose up -d

echo "Waiting for web to become healthy..."
for _ in $(seq 1 90); do
    state="$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q web)" 2>/dev/null || echo starting)"
    [ "$state" = "healthy" ] && break
    [ "$state" = "unhealthy" ] && { echo "web is unhealthy"; exit 1; }
    sleep 5
done
[ "$state" = "healthy" ] || { echo "web never became healthy"; exit 1; }

check() {
    local path="$1" code
    for _ in $(seq 1 30); do
        code="$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${HTTP_PORT}${path}" || true)"
        [ "$code" = "200" ] && { echo "OK  ${path}"; return 0; }
        sleep 2
    done
    echo "FAIL ${path} returned ${code}"
    return 1
}

check /
check /admin/login

status="$(compose exec -T web php /usr/local/lib/tastyigniter/install.php --status)"
echo "Install status: $status"
echo "$status" | grep -q '"installed":true'
echo "$status" | grep -q '"admin_exists":true'

link="$(compose exec -T web readlink public/storage)"
echo "public/storage -> $link"
[ "$link" = "/app/storage/app/public" ] || { echo "unexpected storage link target"; exit 1; }

# Restarting must not reinstall.
compose restart web
restarted=false
for _ in $(seq 1 30); do
    # Capture first: `logs | grep -q` trips pipefail with SIGPIPE.
    logs="$(compose logs --no-color web)"
    if grep -q 'Already installed' <<<"$logs"; then
        restarted=true
        break
    fi
    sleep 2
done
[ "$restarted" = "true" ] || { echo "restart did not detect the install"; exit 1; }
echo "OK  restart keeps the existing install"

for svc in queue scheduler; do
    health=""
    for _ in $(seq 1 30); do
        health="$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q "$svc")")"
        [ "$health" = "healthy" ] && break
        sleep 2
    done
    [ "$health" = "healthy" ] || { echo "$svc is $health"; exit 1; }
    echo "OK  $svc is healthy"
done

echo "Smoke test passed."
