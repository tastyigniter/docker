#!/bin/sh
set -eu

APP_DIR=/app
LIB_DIR=/usr/local/lib/tastyigniter

log() { echo "[tastyigniter] $*" >&2; }

# Support Docker secrets: FOO_FILE=/run/secrets/foo sets FOO from the file.
file_env() {
    var="$1"
    file_var="${var}_FILE"
    eval "val=\${$var:-}"
    eval "file_val=\${$file_var:-}"
    if [ -n "$val" ] && [ -n "$file_val" ]; then
        log "Both $var and $file_var are set; use only one."
        exit 1
    fi
    if [ -n "$file_val" ]; then
        export "$var"="$(cat "$file_val")"
    fi
    unset "$file_var"
}

for v in APP_KEY DB_PASSWORD REDIS_PASSWORD MAIL_PASSWORD TI_ADMIN_PASSWORD IGNITER_CARTE_KEY; do
    file_env "$v"
done

# An empty APP_KEY from env_file would shadow the key persisted in /app/.env
# (Laravel never overwrites variables already in the environment).
if [ -z "${APP_KEY:-}" ]; then
    unset APP_KEY
fi

role="${1:-web}"

case "$role" in
    web|queue|scheduler) echo "$role" > /tmp/tastyigniter-role ;;
    *) exec "$@" ;;  # e.g. `docker compose run web php artisan ...`
esac

seed_app_dir() {
    if [ -f "$APP_DIR/artisan" ]; then
        return
    fi
    if [ -n "$(ls -A "$APP_DIR" 2>/dev/null)" ]; then
        log "$APP_DIR is not empty but has no artisan file; refusing to seed over it."
        exit 1
    fi
    log "Seeding $APP_DIR with TastyIgniter $TASTYIGNITER_VERSION"
    cp -a "$TASTYIGNITER_DIST/." "$APP_DIR/"
    cp "$APP_DIR/.env.example" "$APP_DIR/.env"
}

ensure_app_key() {
    # A key from the environment wins; otherwise keep one in the persisted .env.
    if [ -n "${APP_KEY:-}" ]; then
        return
    fi
    if ! grep -Eq '^APP_KEY=.+' "$APP_DIR/.env" 2>/dev/null; then
        log "Generating APP_KEY into $APP_DIR/.env"
        php artisan key:generate --force --no-interaction >/dev/null
    fi
}

log_versions() {
    installed="$(php -r '$i = @include "/app/vendor/composer/installed.php"; echo $i["versions"]["tastyigniter/core"]["pretty_version"] ?? "unknown";')"
    log "Image release: $TASTYIGNITER_VERSION · installed core: $installed"
}

wait_until_installed() {
    log "Waiting for the web container to finish installing..."
    until php "$LIB_DIR/install.php" --check >/dev/null 2>&1; do
        sleep 5
    done
}

cd "$APP_DIR"

if [ "$role" = "web" ]; then
    seed_app_dir
    ensure_app_key
fi

php "$LIB_DIR/wait-for-db.php"

if [ "$role" = "web" ]; then
    php "$LIB_DIR/install.php"
else
    wait_until_installed
fi

log_versions

case "$role" in
    web)
        exec frankenphp run --config /etc/frankenphp/Caddyfile --adapter caddyfile
        ;;
    queue)
        exec php artisan queue:work --sleep=3 --tries=3 --max-time=3600
        ;;
    scheduler)
        exec php artisan schedule:work
        ;;
esac
