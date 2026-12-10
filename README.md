# TastyIgniter Docker image

The official Docker image and Compose stack for [TastyIgniter](https://tastyigniter.com), for production self-hosting.

- FrankenPHP (Caddy built in, automatic HTTPS) on PHP 8.5
- `linux/amd64` and `linux/arm64`
- Published to Docker Hub (`tastyigniter/tastyigniter`) and GHCR (`ghcr.io/tastyigniter/tastyigniter`)
- One image runs three roles: `web`, `queue` and `scheduler`

## Quick start

```bash
curl -O https://raw.githubusercontent.com/tastyigniter/docker/main/compose.yaml
curl -o .env https://raw.githubusercontent.com/tastyigniter/docker/main/.env.example
```

Edit `.env`: set `APP_URL`, the database passwords, and optionally the `TI_ADMIN_*` values. Then start it:

```bash
docker compose up -d
```

On first start the `web` container installs TastyIgniter. With `TI_ADMIN_*` set, you can log in at `APP_URL/admin` straight away. Without them, open `APP_URL/admin` to create the admin account in the browser.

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
- **Behind your own proxy**: keep `SERVER_NAME=:80`, change `HTTP_PORT` if needed, and terminate TLS at the proxy.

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
