# DEPLOY.md — DigitalOcean droplet runbook

From a fresh droplet to a live, SSL-terminated site. Everything below the
Compose boot has been validated end-to-end (31-check smoke test, full
browser flow through Nginx); the Compose boot itself is the one step that
has only ever run on a machine with Docker — i.e. this one.

## 0. Prerequisites

- Droplet: Ubuntu 24.04, 4GB RAM / 2 vCPU / 80GB (the ML deps and
  LanguageTool's JVM want the RAM), SSH key added at creation.
- A domain with an A record pointing at the droplet IP (needed for SSL).
- This repo on `main` with patch_v4 applied.

## 1. Bootstrap the droplet (once)

```bash
ssh root@<droplet-ip>
bash <(curl -fsSL https://raw.githubusercontent.com/meenakshiAngel/englishteaching/main/deploy/setup-droplet.sh)
```

Installs UFW (22/80/443 only), key-only SSH, Docker + Compose plugin,
Nginx, Certbot. Idempotent.

## 2. Clone + configure

```bash
git clone https://github.com/meenakshiAngel/englishteaching /opt/englishteaching
cd /opt/englishteaching
bash deploy/make-env.sh     # writes .env with strong random secrets, chmod 600
```

The script generates `SECRET_KEY`, `POSTGRES_PASSWORD`, `REDIS_PASSWORD`
and keeps `LLM_PROVIDER=mock` / `SPEECH_PROVIDER=mock` (no API keys needed;
switching to a real provider without its key fails loudly at startup).
It refuses to overwrite an existing `.env` — Postgres keeps the first
password it booted with inside its data volume.

## 3. Boot the stack

```bash
docker compose up --build -d
docker compose ps                      # wait until backend is "healthy"
curl http://127.0.0.1:8000/health      # {"status":"ok"}
curl http://127.0.0.1:8000/ready       # {"ready":true, checks all ok}
docker compose exec backend python scripts/smoke_test.py   # 31 checks
```

First boot notes:
- `schema.sql` is applied automatically to the empty Postgres volume.
- The 5 Qdrant collections are created by the backend at startup.
- The first grammar check downloads LanguageTool (~250MB) inside the
  backend container; the first vocabulary lookup downloads the embedding
  model (~90MB). Both are one-time per container filesystem.

## 4. Nginx + SSL

```bash
cp deploy/nginx/englishteaching.conf /etc/nginx/sites-available/englishteaching
# edit server_name to your real domain
ln -sf /etc/nginx/sites-available/englishteaching /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
certbot --nginx -d yourdomain.com      # rewrites the config for 443 + renewal
```

Routing (validated — this differs from the original Phase 2 sketch):

| Path | Goes to | Why |
|---|---|---|
| `/api/v1/*` | backend:8000 | FastAPI routes; accepts the session cookie directly |
| `/health`, `/ready` | backend:8000 | uptime monitoring |
| everything else (incl. `/api/auth/*`) | frontend:3000 | pages, assets, and the Next.js route handlers that set the httpOnly login cookie |

Sending all of `/api/` to the backend (the original sketch) would 404
`/api/auth/login` and make login impossible.

## 5. Verify from outside

```bash
curl -s https://yourdomain.com/health            # {"status":"ok"}
# then in a browser: register -> login -> /practice/chat -> send a message
```

### Testing before you have a domain (plain http://<droplet-ip>)

The login cookie is `Secure` by default, and browsers refuse Secure
cookies over plain HTTP — login would silently fail. For IP-only testing:

```bash
echo "COOKIE_SECURE=false" >> .env
docker compose up -d frontend        # recreate frontend with the flag
```

Then browse to `http://<droplet-ip>/register`. **Remove the line and
recreate the frontend once HTTPS is live** — don't ship real users on an
insecure cookie.

## 6. Baseline operations

- **Backups**: `crontab -e` →
  `15 3 * * * /opt/englishteaching/deploy/backup.sh >> /var/log/englishteaching-backup.log 2>&1`
  (nightly pg_dump, 7-day retention; see script for the DO Spaces copy).
- **Monitoring**: point any uptime checker at `https://yourdomain.com/ready`
  — it returns 503 whenever Postgres/Redis/Qdrant are unreachable.
- **Logs**: `docker compose logs -f backend` (agent calls are also logged
  to the `agent_logs` table with latency/status).

## 7. Updating

```bash
cd /opt/englishteaching
git pull
docker compose up --build -d           # rebuilds changed images, restarts
docker compose exec backend python scripts/smoke_test.py
```

`docker compose down` keeps the data volumes; only `down -v` destroys them.

## Troubleshooting

- `backend` unhealthy → `docker compose logs backend`. A missing required
  env var (SECRET_KEY, passwords, or a real provider without its key)
  fails at startup with a specific message, by design.
- `/ready` 503 → the `checks` object names exactly which dependency is down.
- 502 from Nginx → the compose ports bind to 127.0.0.1 only; confirm
  `docker compose ps` shows `127.0.0.1:3000->3000` and `127.0.0.1:8000->8000`.
