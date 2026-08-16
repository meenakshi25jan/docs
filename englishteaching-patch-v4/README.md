# englishteaching patch_v4 — first real end-to-end validation, all fixes

This is the follow-up to the `meenakshiAngel/englishteaching` build summary
(patch_v2 / patch_v3 era). It was produced in an environment with real
network access, PyPI/npm, Java, PostgreSQL 16, Redis 7, and a real Qdrant
server — so everything previously marked BLOCKED has now actually been run,
except `docker compose up` itself (no Docker daemon here either; that run
stays on your droplet, but the compose file now exists and every service it
launches has been exercised individually).

**Delivered as a git patch series** because this agent's credentials can
only push to `meenakshi25jan/docs`, not to `meenakshiAngel/englishteaching`.

## What's in here

- `VALIDATION_REPORT.md` — what was found (patch_v2 was committed as a
  folder but never applied; patch_v3 never landed at all), the 17 bugs
  found by actually running the stack, and the full list of what now
  passes: 20/20 unit tests, schema applied cleanly to Postgres 16,
  backend boot, `/ready` all-ok against live Postgres/Redis/Qdrant,
  **31/31 end-to-end smoke checks**, clean `next build` (12 routes), and
  the full register → cookie login → chat flow through the Next.js
  production server.
- `englishteaching-complete.zip` — the whole final project, ready to
  extract over your clone and push (see "Easiest path" below).
- `patches/` — 15 commits, `git am`-ready, on top of current `main`
  (`fd9093f`). 0011 adds the deployment kit, 0012 removes the applied
  `patch_v2/` folder, 0013 adds the project README, 0014 adds deploy/make-env.sh (one-command .env generation).
- `deploy/` — a copy of that kit for easy reading before you apply:
  - `DEPLOY.md` — the full droplet runbook (bootstrap → compose →
    Nginx/SSL → backups/monitoring → update procedure)
  - `nginx/englishteaching.conf` — reverse proxy config, **validated by
    running the real flow and the 31-check smoke test through an actual
    nginx instance**. Note it intentionally differs from the Phase 2
    sketch: `/api/auth/*` must go to Next.js (it sets the login cookie),
    only `/api/v1/*` goes to FastAPI — "all of /api/ → backend" would
    404 the login.
  - `setup-droplet.sh` — idempotent Ubuntu 24.04 bootstrap (UFW 22/80/443,
    key-only SSH, Docker + Compose, Nginx, Certbot)
  - `backup.sh` — nightly `pg_dump` with 7-day retention, cron-ready

## Easiest path: the complete zip

`englishteaching-complete.zip` in this folder is the **entire final
project** (127 source files — everything applied and validated, plus the
deploy kit and a new project README). To put it on
`github.com/meenakshiAngel/englishteaching`:

```bash
git clone https://github.com/meenakshiAngel/englishteaching
cd englishteaching
git rm -rq .                       # clear old tracked content, keeps .git/
unzip /path/to/englishteaching-complete.zip -d .
git add -A
git commit -m "patch_v4: validated end-to-end build + deployment kit"
git push origin main
```

(Extract-then-push is required — GitHub's web upload cannot unpack a zip.)
This keeps your repo history. If you prefer commit-by-commit history
instead, use the patch series below.

## Alternative: apply the patch series (keeps 15 individual commits)

```bash
git clone https://github.com/meenakshiAngel/englishteaching
cd englishteaching                    # on main, at fd9093f
git am path/to/englishteaching-patch-v4/patches/*.patch
git push origin main
```

If `git am` complains about whitespace/line endings on Windows, use
`git am --keep-cr` or apply with `git apply patches/*.patch` and commit
manually.

## Then, on the droplet

```bash
git clone https://github.com/meenakshiAngel/englishteaching
cd englishteaching
cp backend/.env.example .env          # set real SECRET_KEY + passwords
docker compose up --build -d
docker compose ps
curl http://127.0.0.1:8000/health     # {"status":"ok"}
curl http://127.0.0.1:8000/ready     # {"ready":true,...}

# full 31-check smoke test against the running stack:
docker compose exec backend python scripts/smoke_test.py
```

Backend and frontend bind to `127.0.0.1` only — Nginx from Phase 2 remains
the sole public entry point. Postgres/Redis/Qdrant are not exposed on the
host at all. `schema.sql` is applied automatically on the first boot of an
empty Postgres volume.
