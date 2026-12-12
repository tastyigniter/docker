# syntax=docker/dockerfile:1

ARG PHP_VERSION=8.5

# ---------------------------------------------------------------------------
# base: FrankenPHP + PHP extensions + Composer
# ---------------------------------------------------------------------------
FROM dunglas/frankenphp:1-php${PHP_VERSION} AS base

RUN apt-get update \
    && apt-get install -y --no-install-recommends git unzip libcap2-bin \
    && rm -rf /var/lib/apt/lists/*

RUN install-php-extensions \
        bcmath \
        exif \
        gd \
        intl \
        pcntl \
        pdo_mysql \
        redis \
        zip

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

COPY docker/php.ini "$PHP_INI_DIR/conf.d/zz-tastyigniter.ini"

# ---------------------------------------------------------------------------
# dist: a pristine TastyIgniter app, built once per release
# ---------------------------------------------------------------------------
FROM base AS dist

# A Packagist version constraint, e.g. 4.6.1 or 4.x-dev for the edge build.
ARG TASTYIGNITER_VERSION=4.6.1

ENV COMPOSER_ALLOW_SUPERUSER=1

# --no-scripts skips key:generate so no two installs share an APP_KEY.
RUN composer create-project "tastyigniter/tastyigniter:${TASTYIGNITER_VERSION}" /opt/tastyigniter-dist \
        --prefer-dist --no-interaction --no-scripts --no-progress \
    && cd /opt/tastyigniter-dist \
    && rm -f .env

# TRUSTED_PROXIES support, unless the skeleton ships its own trustedproxy config.
# Then publish the core and theme assets, which --no-scripts above skipped.
COPY docker/trustedproxy.php /tmp/trustedproxy.php
RUN cd /opt/tastyigniter-dist \
    && { [ -e config/trustedproxy.php ] \
        && echo "Skeleton has config/trustedproxy.php; keeping it" \
        || cp /tmp/trustedproxy.php config/trustedproxy.php; } \
    && rm /tmp/trustedproxy.php \
    && composer dump-autoload --optimize --no-interaction \
    && php artisan vendor:publish --tag=laravel-assets --force --no-interaction \
    && composer clear-cache

# ---------------------------------------------------------------------------
# final image
# ---------------------------------------------------------------------------
FROM base

ARG TASTYIGNITER_VERSION=4.6.1
ENV TASTYIGNITER_VERSION=${TASTYIGNITER_VERSION} \
    TASTYIGNITER_DIST=/opt/tastyigniter-dist \
    COMPOSER_HOME=/app/storage/composer \
    SERVER_NAME=:80 \
    APP_ENV=production \
    APP_DEBUG=false \
    LOG_CHANNEL=stderr

COPY --from=dist --chown=www-data:www-data /opt/tastyigniter-dist /opt/tastyigniter-dist
COPY docker/Caddyfile /etc/frankenphp/Caddyfile
COPY docker/entrypoint.sh /usr/local/bin/tastyigniter-entrypoint
COPY docker/healthcheck.sh /usr/local/bin/tastyigniter-healthcheck
COPY docker/install.php docker/wait-for-db.php /usr/local/lib/tastyigniter/

# Run as www-data: allow binding 80/443, own the Caddy state dirs and /app.
# /app is emptied (the base image ships a placeholder) so a fresh volume
# is seeded from the dist copy on first boot.
RUN chmod +x /usr/local/bin/tastyigniter-entrypoint /usr/local/bin/tastyigniter-healthcheck \
    && setcap CAP_NET_BIND_SERVICE=+eip /usr/local/bin/frankenphp \
    && rm -rf /app && mkdir -p /app /data/caddy /config/caddy \
    && chown -R www-data:www-data /app /data /config

USER www-data
WORKDIR /app

VOLUME ["/app"]
EXPOSE 80 443 443/udp

HEALTHCHECK --interval=10s --timeout=5s --start-period=120s --retries=5 \
    CMD ["tastyigniter-healthcheck"]

STOPSIGNAL SIGTERM

ENTRYPOINT ["tastyigniter-entrypoint"]
CMD ["web"]
