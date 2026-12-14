# TastyIgniter Docker image

The official Docker image and Compose stack for [TastyIgniter](https://tastyigniter.com), for production self-hosting.

- FrankenPHP (Caddy built in, automatic HTTPS) on PHP 8.5
- `linux/amd64` and `linux/arm64`
- Published to Docker Hub (`tastyigniter/tastyigniter`) and GHCR (`ghcr.io/tastyigniter/tastyigniter`)
- One image runs three roles: `web`, `queue` and `scheduler`

## Quick start

Run the setup script:

```bash
curl -fsSL https://raw.githubusercontent.com/tastyigniter/docker/main/install.sh | sh
```

It asks for your domain (or whether your own reverse proxy handles HTTPS), restaurant name and email, then creates a `tastyigniter/` folder holding `compose.yaml` and a `.env` with generated passwords and app key, and starts the stack. Open the printed URL and add `/admin` to create your admin account. Back up `tastyigniter/.env`.

To skip the questions, set the answers first, for example `curl … | TI_DOMAIN=shop.example.com TI_SITE_NAME="My Restaurant" sh`. The top of [`install.sh`](install.sh) lists every option.

### Manual setup

1. Download the files:

```bash
curl -fsSL --remote-name-all "https://raw.githubusercontent.com/tastyigniter/docker/main/{compose.yaml,.env.example}" && mv .env.example .env
```

2. In `.env`, set `APP_URL`, `DB_PASSWORD` and `DB_ROOT_PASSWORD`.

3. Start it, then open `APP_URL/admin` to create your admin account:

```bash
docker compose up -d
```

To skip the browser step, also set the `TI_ADMIN_*` values in `.env` before the first start.

## Services

| Service | What it runs |
| --- | --- |
| `web` | FrankenPHP serving the site; installs on first boot |
| `queue` | `php artisan queue:work` |
| `scheduler` | `php artisan schedule:work` (no cron needed) |
| `db` | MySQL 8.4 |
| `redis` | Redis for cache, sessions and queue |

## HTTPS

- **Automatic**: set `SERVER_NAME=shop.example.com` and `APP_URL=https://shop.example.com`, and point DNS at the host. Caddy gets and renews the certificate; ports 80 and 443 must be reachable.
- **Behind your own proxy** (Nginx Proxy Manager, Traefik, Nginx and so on): the proxy handles HTTPS and the container serves plain HTTP. See [Behind your own reverse proxy](#behind-your-own-reverse-proxy).

### Behind your own reverse proxy

The setup script does this for you: answer `y` to the reverse proxy question, or run it with `TI_PROXY=y TI_URL=https://shop.example.com`. Add `TI_PROXY_NETWORK=<network>` to join the proxy's Docker network.

To set it up by hand, set these in `.env`:

```dotenv
SERVER_NAME=:80
APP_URL=https://shop.example.com
TRUSTED_PROXIES=PRIVATE_SUBNETS
SESSION_SECURE_COOKIE=true
```

- `SERVER_NAME=:80` serves plain HTTP: no certificates and no redirect to HTTPS.
- `APP_URL` is the public `https://` address, so links and redirects use HTTPS.
- `TRUSTED_PROXIES` lets TastyIgniter read the proxy's `X-Forwarded-*` headers, so it sees each visitor's real IP (for login rate limits and logs) and knows the request was HTTPS. `PRIVATE_SUBNETS` trusts proxies on private addresses, such as a proxy container on the same host. You can also list the proxy's IPs or CIDR ranges, comma-separated, or use `*` when the container's port is reachable through the proxy alone.
- `SESSION_SECURE_COOKIE` sends the session cookie over HTTPS only.

`compose.yaml` publishes ports 80 and 443, which your proxy probably uses already. Add a `compose.override.yaml` next to it; Docker Compose (2.24.4 or newer) reads it automatically. Pick one:

**Join the proxy's Docker network** (recommended when the proxy runs in Docker). No ports are published, and the proxy forwards to `http://tastyigniter-web:80`. Replace `npm_default` with your proxy's network, from `docker network ls`:

```yaml
services:
  web:
    ports: !reset []
    networks:
      default:
      proxy:
        aliases: [tastyigniter-web]

networks:
  proxy:
    name: npm_default
    external: true
```

**Publish plain HTTP on a host port.** Set `HTTP_PORT=8080` in `.env`, and forward the proxy to `http://<server IP>:8080`. If the proxy runs in Docker, `127.0.0.1` is the proxy's own container, so use the server's IP.

```yaml
services:
  web:
    ports: !override
      - "${HTTP_PORT:-8080}:80"
```

`TRUSTED_PROXIES` is read by `config/trustedproxy.php`, which the image adds to new installs. An install first started from an older image doesn't have that file; copy it in from this repo's `docker/trustedproxy.php` to use the setting.

## Configuration

All configuration is in `.env`; see [`.env.example`](.env.example) for every option. The `TI_SITE_*`, `TI_ADMIN_*`, `TI_LOCATION_*` and `TI_DEMO_DATA` values are read only on first boot.

Secrets can be read from files instead: `APP_KEY_FILE`, `DB_PASSWORD_FILE`, `REDIS_PASSWORD_FILE`, `MAIL_PASSWORD_FILE`, `TI_ADMIN_PASSWORD_FILE`, `IGNITER_CARTE_KEY_FILE`.

## Data and volumes

| Volume | Holds |
| --- | --- |
| `app` | The whole TastyIgniter app: code, `vendor/`, `.env`, `storage/`, installed extensions and themes |
| `db` | MySQL data |
| `redis` | Redis data |
| `caddy_data`, `caddy_config` | TLS certificates and Caddy state |

## Updating

- **TastyIgniter core and extensions**: use the updater in the admin, as on any install. Then restart the background workers:

```bash
docker compose restart queue scheduler
```

- **Runtime (PHP, FrankenPHP, system libraries)**: pull a newer image. This does **not** change the TastyIgniter version already installed in the `app` volume; the image version only decides what a fresh install gets.

```bash
docker compose pull && docker compose up -d
```

The `web` logs show the image release and the installed core version at every start.

## Backups

Back up both the `app` volume and the database before updating:

```bash
docker compose exec db sh -c 'mysqldump -u root -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"' > tastyigniter.sql
docker run --rm -v tastyigniter_app:/app -v "$PWD":/backup alpine tar czf /backup/app.tgz -C /app .
```

## Running artisan

```bash
docker compose exec web php artisan list
```

## Tags

| Tag | Meaning |
| --- | --- |
| `4.6.1` | An exact TastyIgniter release |
| `4.6`, `4` | Newest release in that line |
| `latest` | Newest stable release |
| `edge` | Nightly build of the 4.x branch; not for production |

## Development

Build and run the image locally:

```bash
docker compose -f compose.yaml -f compose.dev.yaml up -d --build
```

Run the smoke test against a local image:

```bash
docker build -t tastyigniter/tastyigniter:local .
IMAGE_TAG=local .github/scripts/smoke-test.sh
```

CI (`.github/workflows/build.yml`) checks Packagist daily for new releases, builds and smoke-tests each one, and pushes it to Docker Hub and GHCR. It needs a `DOCKERHUB_USERNAME` repository variable and a `DOCKERHUB_TOKEN` secret.
