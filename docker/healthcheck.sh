#!/bin/sh
# Only the web role runs Caddy. queue and scheduler run a single foreground
# process, so the container stops (and restarts) if that process dies.
role="$(cat /tmp/tastyigniter-role 2>/dev/null || echo web)"

case "$role" in
    web)
        php -r 'exit(@file_get_contents("http://127.0.0.1:2019/config/") === false ? 1 : 0);'
        ;;
    *)
        exit 0
        ;;
esac
