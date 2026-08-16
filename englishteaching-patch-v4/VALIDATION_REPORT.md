# VALIDATION_REPORT.md — first real end-to-end run

This pass was executed in an environment with **network access, PyPI/npm,
Java, PostgreSQL 16, Redis 7, and a real Qdrant 1.11 server** (no Docker
daemon — Compose itself remains untested; everything else previously
marked BLOCKED has now actually run).

## Repo state found (before this pass)

- `patch_v2/` had been committed **as a folder but never applied** — the
  live `backend/` tree was missing `/ready`, the speech provider, and all
  grammar/vocabulary/learning-plan/progress/speech routes.
- **patch_v3 was never merged**: no `docker-compose.yml` existed anywhere.
- The four "validated" dependency-free modules (`intent_router`,
  `vocabulary_extraction`, `learning_scoring`, `MockLLMProvider`) existed
  but **nothing in the app imported any of them** — the app still used the
  untested `IntentAgent` rules, the `text.split()[-1]` bug, sklearn, and a
  hard `anthropic` import.

## Bugs found by actually running it (fixed in this branch)

| # | Bug | Symptom | Fix |
|---|-----|---------|-----|
| 1 | `llm_client.py` imported `anthropic` at module load; package not in requirements; `LLM_PROVIDER=mock` ignored | app cannot even import — `ModuleNotFoundError` | provider-aware `complete()`: mock by default, anthropic lazily imported |
| 2 | `email-validator` missing from requirements (`EmailStr` needs it) | `ImportError` on boot | added |
| 3 | unpinned `bcrypt` 5.x breaks passlib 1.7.4 | **every** register/login 500s: "password cannot be longer than 72 bytes" | pinned `bcrypt==4.0.1` |
| 4 | backend reads only `Authorization: Bearer`; frontend sends httpOnly `session_token` cookie | every authenticated call from the UI → 401 | `get_current_user` accepts header or cookie; added `GET /auth/me` |
| 5 | Next middleware matcher didn't exclude `/api` | login/register API calls redirected to `/login` — impossible to ever log in | matcher excludes `/api` |
| 6 | `LanguageTool` constructed at import time (needs Java + 250MB download) | boot hang/crash in any env without Java | lazy init + small rule-based fallback; JRE added to Dockerfile |
| 7 | `SentenceTransformer` loaded at import time | slow/fragile boot | lazy load; Qdrant search failure no longer 500s the lookup |
| 8 | orchestrator still used `text.split()[-1]` | "What does ubiquitous mean?" looked up "mean" | wired `extract_target_word` |
| 9 | `learning_agent` still used sklearn `MinMaxScaler` | heavyweight dep for a ranking a sort can do | wired `learning_scoring` |
| 10 | `IntentAgent` didn't use tested `IntentRouter` | tests validated code the app never ran | delegates to `IntentRouter`; orchestrator handles `progress` intent |
| 11 | `/speech/pronunciation` took `reference_text` as query param, unused Pydantic model | works only accidentally | proper `Form(...)` field |
| 12 | `app/learning-plan` + `app/progress` pages declared custom page props and passed `"current"` as user id | `next build` fails; pages could never load data | `useCurrentUser()` hook backed by `/auth/me` |
| 13 | `/login` used `useSearchParams()` without Suspense | `next build` fails | wrapped in `<Suspense>` |
| 14 | Next rewrites are baked at build time | `BACKEND_URL` at runtime silently ignored for `/api/v1/*` proxying | documented + `ARG BACKEND_URL` in frontend Dockerfile |
| 15 | frontend Dockerfile ignored `package-lock.json` | non-reproducible builds | `npm ci` |
| 16 | Qdrant collections never created anywhere | first vocabulary lookup 500s | idempotent startup bootstrap creates the 5 Phase-3 collections |
| 17 | requirements carried `spacy`, `nltk`, `scikit-learn`, `azure-cognitiveservices-speech` — none imported anywhere; Dockerfile downloaded a spaCy model that is never used | ~2GB of dead image weight | removed (documented for re-adding when needed) |

## What was executed and verified in this pass

| What | Result |
|---|---|
| `pip install -r requirements.txt` (cleaned) | works |
| 20 dependency-free unit tests (`unittest`) | 20/20 pass |
| `schema.sql` against real PostgreSQL 16 | all 8 tables + triggers + indexes, zero errors |
| FastAPI boot (uvicorn) with mock providers | boots; `/health` 200 |
| `/ready` with real Postgres + Redis + Qdrant | `{"ready":true, checks: all ok}` |
| Qdrant collection bootstrap | 5 collections created on startup, idempotent |
| **Full API smoke test** (`backend/scripts/smoke_test.py`) | **31/31 checks pass** — register, duplicate→409, login, wrong-password→401, cookie auth, no-creds→401, conversation turns through all 4 intents, grammar check (real LanguageTool 6.4 via Java 21), vocabulary lookup/learn, learning plan (+cross-user→403), progress, all 3 speech endpoints |
| `npm ci` + `next build` | builds clean, 12 routes |
| Full stack through Next.js production server | register → cookie login → `/auth/me` → conversation turn → middleware gating, all through the `/api/v1` rewrite proxy |

## Still open (unchanged priorities)

1. `docker compose up --build -d` on a machine with Docker — compose file
   now exists and everything it launches has been run individually, but
   Compose itself hasn't executed.
2. Alembic migrations (still raw `schema.sql`; compose applies it via
   `/docker-entrypoint-initdb.d` on first boot only).
3. `learner_events` table (`progress.recent_sessions` still `null`).
4. Seeding `vocabulary_knowledge` (definitions come back `null` until then).
5. Formal `AgentContext`/`AgentResult` dataclasses.
6. Auth edge-case tests (expired token etc.) — smoke test covers invalid
   creds and cross-user access, not expiry.
