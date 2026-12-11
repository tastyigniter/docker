#!/bin/sh
# TastyIgniter Docker setup.
#
#   curl -fsSL https://raw.githubusercontent.com/tastyigniter/docker/main/install.sh | sh
#
# Downloads compose.yaml, writes a .env with generated secrets, and starts the
# stack. Answers can be given up front, which also skips the prompts:
#
#   TI_DIR        install folder (default: ./tastyigniter)
#   TI_DOMAIN     domain for automatic HTTPS; empty serves http://localhost
#   TI_SITE_NAME  restaurant name (default: My Restaurant)
#   TI_SITE_EMAIL site and sender email (default: hello@example.com)
#   HTTP_PORT     host port for HTTP (default: 80); HTTPS_PORT likewise (443)
#   TI_START      0 to write the files without starting the stack
#   TI_REF        branch or tag of this repo to download from (default: main)
#
# Whole script is inside main() so a partial download never runs.

set -eu

main() {
    ref="${TI_REF:-main}"
    base_url="${TI_BASE_URL:-https://raw.githubusercontent.com/tastyigniter/docker/${ref}}"
    dir="${TI_DIR:-tastyigniter}"

    say "TastyIgniter Docker setup"

    need docker
    docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is required (the 'docker compose' command)."
    docker info >/dev/null 2>&1 || die "Docker is not running, or this user can't reach it."
    if command -v curl >/dev/null 2>&1; then
        fetch() { curl -fsSL "$1" -o "$2"; }
    elif command -v wget >/dev/null 2>&1; then
        fetch() { wget -qO "$2" "$1"; }
    else
        die "curl or wget is required."
    fi

    [ -e "$dir/.env" ] && die "$dir/.env already exists. To start that install: cd $dir && docker compose up -d"

    domain="$(ask TI_DOMAIN "Domain for automatic HTTPS (leave empty to run on http://localhost)" "")"
    site_name="$(ask TI_SITE_NAME "Restaurant name" "My Restaurant")"
    site_email="$(ask TI_SITE_EMAIL "Site email" "hello@example.com")"

    check_value "Domain" "$domain"
    check_value "Restaurant name" "$site_name"
    check_value "Site email" "$site_email"
    case "$domain" in
        *://* | */* | *" "*) die "Domain must be a bare host name, like shop.example.com." ;;
    esac
    case "$site_email" in
        *" "* | @* | *@ | *@*@*) die "Site email doesn't look like an email address." ;;
        *@*) ;;
        *) die "Site email doesn't look like an email address." ;;
    esac

    mkdir -p "$dir"
    say "Downloading compose.yaml and .env.example into $dir/"
    fetch "$base_url/compose.yaml" "$dir/compose.yaml"
    fetch "$base_url/.env.example" "$dir/.env.tmp"

    if [ -n "$domain" ]; then
        app_url="https://$domain"
        server_name="$domain"
    elif [ -n "${HTTP_PORT:-}" ] && [ "$HTTP_PORT" != "80" ]; then
        app_url="http://localhost:$HTTP_PORT"
        server_name=":80"
    else
        app_url="http://localhost"
        server_name=":80"
    fi

    set_env "$dir/.env.tmp" APP_URL "$app_url"
    set_env "$dir/.env.tmp" SERVER_NAME "$server_name"
    [ -n "${HTTP_PORT:-}" ] && set_env "$dir/.env.tmp" HTTP_PORT "$HTTP_PORT"
    [ -n "${HTTPS_PORT:-}" ] && set_env "$dir/.env.tmp" HTTPS_PORT "$HTTPS_PORT"
    set_env "$dir/.env.tmp" APP_KEY "base64:$(random_base64 32)"
    set_env "$dir/.env.tmp" DB_PASSWORD "$(random_hex 24)"
    set_env "$dir/.env.tmp" DB_ROOT_PASSWORD "$(random_hex 24)"
    set_env "$dir/.env.tmp" TI_SITE_NAME "\"$site_name\""
    set_env "$dir/.env.tmp" MAIL_FROM_NAME "\"$site_name\""
    set_env "$dir/.env.tmp" TI_SITE_EMAIL "$site_email"
    set_env "$dir/.env.tmp" MAIL_FROM_ADDRESS "$site_email"

    (umask 077 && cp "$dir/.env.tmp" "$dir/.env")
    rm -f "$dir/.env.tmp"
    say "Wrote $dir/.env with generated passwords and app key. Back it up: the app key encrypts stored data."

    if [ "${TI_START:-1}" = "0" ]; then
        say "Not starting (TI_START=0). To start: cd $dir && docker compose up -d"
        return 0
    fi

    say "Starting TastyIgniter. The first start installs it, which takes a few minutes."
    if (cd "$dir" && docker compose up -d --wait --wait-timeout 600); then
        say ""
        say "TastyIgniter is running at $app_url"
        say "Create your admin account at $app_url/admin"
        [ -n "$domain" ] && say "HTTPS needs DNS for $domain pointing at this server, with ports 80 and 443 open."
        say "Settings live in $dir/.env. Manage the stack from $dir with docker compose."
    else
        say ""
        say "The stack didn't become healthy. See what happened with:"
        say "  cd $dir && docker compose logs web"
        exit 1
    fi
}

say() { printf '%s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required."; }

# ask VAR prompt default: use $VAR if set, else prompt on the terminal, else the default.
ask() {
    eval "preset=\${$1+x}"
    if [ -n "$preset" ]; then
        eval "printf '%s' \"\$$1\""
        return
    fi
    if [ -z "${TI_NONINTERACTIVE:-}" ] && (: </dev/tty) 2>/dev/null; then
        if [ -n "$3" ]; then
            printf '%s [%s]: ' "$2" "$3" >/dev/tty
        else
            printf '%s: ' "$2" >/dev/tty
        fi
        IFS= read -r answer </dev/tty || answer=""
        printf '%s' "${answer:-$3}"
    else
        printf '%s' "$3"
    fi
}

# Quotes, backslashes and $ would need escaping for both Compose and Laravel.
check_value() {
    case "$2" in
        *\"* | *\\* | *\$* | *\`*) die "$1 can't contain quotes, backslashes, \$ or backticks." ;;
    esac
}

# set_env FILE KEY VALUE: replace the KEY= line, uncommented or not.
set_env() {
    awk -v key="$2" -v value="$3" '
        !done && ($0 ~ "^" key "=" || $0 ~ "^# *" key "=") { print key "=" value; done = 1; next }
        { print }
        END { if (!done) print key "=" value }
    ' "$1" >"$1.new" && mv "$1.new" "$1"
}

random_hex() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -hex "$1"
    else
        head -c "$1" /dev/urandom | od -An -tx1 | tr -d ' \n'
    fi
}

random_base64() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -base64 "$1"
    else
        head -c "$1" /dev/urandom | base64 | tr -d '\n'
    fi
}

main "$@"
