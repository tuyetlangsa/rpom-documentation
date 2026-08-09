# Rpom Backend — CI/CD & Public Deployment Design Spec

**Status:** ✅ Approved design — ready for implementation planning
**Date:** 2026-07-16
**Feature area:** Infrastructure / Delivery pipeline (Rpom-backend only)

> Brainstormed and agreed with Dương Hoàng Long on 2026-07-16. Covers the backend only. The frontend (`Operations-Management-System-FE`) pipeline and the demo seed-data overhaul are **separate specs** — see §9.

---

## 1. Scope & Key Decisions

**Goal:** merging to `main` on `RPOM-Backend` automatically builds and deploys the API to a self-hosted Ubuntu server, reachable publicly over a Cloudflare domain.

**In scope:**
- Production Docker Compose stack (API + Postgres + Seq + Cloudflare Tunnel).
- GitHub Actions workflow triggered on push to `main`, running on a self-hosted runner.
- Public exposure via Cloudflare Tunnel (no public IP available).
- Secret handling via a server-side `.env` file.
- Three code changes required to make the app safe/able to run in production (§5).

**Explicitly out of scope:**
- ❌ **Automated tests in CI** — decided by the dev on 2026-07-16. The pipeline compiles and deploys; it does not run tests. Tests exist (390, all passing on the merged branch) and can be run locally with `dotnet test`. Accepted risk recorded in §8.
- ✅ **Whole-solution compile gate is in scope** — added 2026-07-16 after `origin/main` was found uncompilable (§6.1). Cheap (~10 s, no database, no Testcontainers) and catches the exact failure mode already present in the repo.
- ❌ **Rpom.Worker deployment** — still marked TBD in `compose.yaml`. Not containerized in this scope.
- ❌ **Frontend pipeline** — separate spec.
- ❌ **Demo seed-data overhaul** (ingredients, BOM lines, choice-category semantics) — separate spec.
- ❌ Staging environment, blue/green, rollback automation. Single environment, redeploy-to-fix.

**Key decisions:**

| Decision | Choice | Rationale |
|---|---|---|
| Where builds run | Self-hosted runner on the Ubuntu box | 32 GB RAM available; avoids GHCR, registry auth, image push/pull. Fewest moving parts. |
| Public exposure | Cloudflare Tunnel | Server has no public IP and sits behind NAT. Tunnel is outbound-only — no router changes, no open ports. |
| Deploy trigger | `on: push: branches: [main]` | `main` is the repo's default branch. |
| Migrations | Automatic on startup | `Program.cs:32` calls `ApplyMigrations()`, which runs all 32 migrations. No separate pipeline step needed. |
| Demo data | Kept | This is a demo build; report screenshots for documentation need populated data. |
| Demo account password | Hardcoded | Dev's explicit decision. Accepted risk — see §8. |
| JWT secret | Server-side `.env`, never in git | Repo history is permanent and the repo may be flipped public later. See §8. |
| Repo visibility | **Must be changed to Private** | Prerequisite — see §2. |

---

## 2. Prerequisite: repository must be private

`tuyetlangsa/RPOM-Backend` is currently **public** (verified 2026-07-16: unauthenticated `api.github.com` returns HTTP 200).

This blocks the design for a reason independent of secrets: **GitHub advises against self-hosted runners on public repositories.** The runner executes on the same host as the production database. The workflow here triggers only on `push` to `main`, so fork PRs cannot invoke it today — but adding a `pull_request` or `workflow_dispatch` trigger later would let a stranger execute arbitrary code on the server. Making the repo private removes this class of risk permanently.

Cost check: self-hosted runner minutes are free and unlimited on private repos, so going private does not consume the free plan's 2000 GitHub-hosted minutes.

**Action (manual, dev):** Settings → General → Danger Zone → Change repository visibility → Private. Team members must be added as collaborators afterwards.

The frontend repo `Thinhhaaus/Operations-Management-System-FE` is already private (verified: HTTP 404 unauthenticated).

---

## 3. Runtime Architecture

A new `compose.prod.yaml` at the repo root. The existing `compose.yaml` stays untouched as the dev stack.

| Service | Image / build | Published ports | Notes |
|---|---|---|---|
| `postgres` | `pgvector/pgvector:pg17` | **none** | Own named volume, separate from dev. Password from `.env`. |
| `api` | built from `src/Rpom.Api/Dockerfile` | **none** | Listens on `8080` inside the Docker network only. |
| `seq` | `datalust/seq:latest` | bound to the **Tailscale IP only** | Logs viewable over the tailnet, never over the internet. Admin password from `.env`. |
| `cloudflared` | `cloudflare/cloudflared:latest` | **none** | Outbound-only tunnel. Token from `.env`. |

**Key property: no container publishes a port to the host's public interface.** Cloudflare Tunnel reaches `http://api:8080` across the internal Docker network. Postgres is unreachable from outside the compose network. Seq is reachable only from the tailnet. This keeps the public attack surface limited to the single hostname below.

**Cloudflare configuration (manual, once):** create a Tunnel, then map public hostname `api.<domain>` → service `http://api:8080`. Cloudflare terminates TLS.

**Traffic path:** `client → Cloudflare edge (TLS) → tunnel (outbound) → cloudflared container → api:8080`

---

## 4. Secrets

A single `.env` file on the server, `chmod 600`, never committed — `.gitignore:7` already excludes `.env` (verified with `git check-ignore`).

| Variable | Purpose | How to generate |
|---|---|---|
| `POSTGRES_PASSWORD` | Postgres superuser password | `openssl rand -base64 32` |
| `Jwt__Secret` | JWT signing key — overrides `appsettings.json` | `openssl rand -base64 48` |
| `Bootstrap__OwnerPassword` | Bootstrap Owner account | Chosen by dev |
| `TUNNEL_TOKEN` | Cloudflare Tunnel credential | From the Cloudflare dashboard |
| `SEQ_FIRSTRUN_ADMINPASSWORD` | Seq admin | `openssl rand -base64 24` |

ASP.NET Core's `__` env-var convention overrides the matching `appsettings.json` keys, so no config file needs to be edited on the server.

A one-time `scripts/setup-env.sh` generates the random values and writes `.env`, so the dev never manages a secret by hand.

---

## 5. Required Code Changes

Three changes, all prerequisites for the first production deploy.

**5.1 CORS must read from config** — `src/Rpom.Api/DependencyInjection.cs:19-23` hardcodes four `localhost` dev origins. A frontend on a real domain would be blocked. Move the origin list to configuration (`Cors:AllowedOrigins`), so it can be extended via `.env` without a rebuild.

**5.2 JWT secret must come from the environment** — `src/Rpom.Api/appsettings.json:9` holds the placeholder `REPLACE_ME_WITH_A_LONG_RANDOM_SECRET_AT_LEAST_32_CHARS_LONG`. The placeholder itself is not a leak, and it must stay a placeholder: the real value is supplied at runtime via `Jwt__Secret`. The app should **fail fast on startup** if the secret is still the placeholder while `ASPNETCORE_ENVIRONMENT=Production`, so a misconfigured deploy cannot silently run with a publicly-known signing key.

**5.3 Demo password stays hardcoded** — `src/Rpom.Infrastructure/Database/Seeding/CashierDemoSeeder.cs:56` seeds every demo account with password `"123"`. Per the dev's decision this is kept as-is; no code change. Recorded as an accepted risk in §8.

**Not needed:** a migration step. `Program.cs:32` (`ApplyMigrations()`) applies migrations on startup, and both `CashierDemoSeeder` and `ReportDemoSeeder` are idempotent (they no-op unless the database is empty).

---

## 6. Pipeline

`.github/workflows/deploy.yml`:

```
on: push → branches: [main]
runs-on: self-hosted
steps:
  1. actions/checkout
  2. compile gate — build the WHOLE solution (see §6.1); fail the job on any error
  3. docker compose -f compose.prod.yaml up -d --build
  4. wait for http://localhost:8080/health to return 200 (retry with timeout)
  5. docker image prune -f
```

The health endpoint already exists at `Program.cs:63` (`app.MapHealthChecks("/health")`), so step 4 is a real verification that the new container is live and the database is reachable — not just that compose exited 0. If the health check never passes, the job fails red in Actions.

Step 4 is polled from inside the server (the runner is on the same host), so it does not depend on Cloudflare being healthy.

### 6.1 Why a compile gate, and why it is not redundant with the Docker build

`src/Rpom.Api/Dockerfile` publishes **only** `src/Rpom.Api/Rpom.Api.csproj`. It never compiles `tests/`. So a repository whose test projects do not compile still produces a working image and a green deploy.

This is not hypothetical. On 2026-07-16, `origin/main` (commit `75ada8b`, "Merge pull request #39") **did not build** — 9 `CS7036` errors, because PR #39 added an `IStockAvailabilityService` parameter to `SendOrder.Handler` without updating the 9 test call sites. Verified by building `origin/main` in a clean detached worktree. Running the Dockerfile's exact publish command against that same broken tree **succeeded**. `CHANGES.md` on `main` also claimed a test file `SendOrderStockCheckTests` that does not exist in the repository. The breakage was repaired as part of merging `main` into `feature/cashier-pricing` (commit `7a2983b`).

The gate must therefore build the **solution**, not the API project:

```
docker run --rm -v "$PWD":/src -w /src \
  -v "$HOME/.nuget/packages":/root/.nuget/packages \
  mcr.microsoft.com/dotnet/sdk:10.0 dotnet build
```

Running it inside the SDK container keeps the design's premise intact — **the server needs Docker and nothing else**, no host-installed .NET SDK to version-manage. The `sdk:10.0` image is already pulled by the Dockerfile's restore stage, and mounting the host NuGet cache keeps repeat runs fast.

This gate does **not** run tests. It only proves everything compiles.

---

## 7. One-Time Manual Setup

Ordered checklist for the dev, performed on the Ubuntu box unless noted:

1. Make the repo private (§2) — on GitHub.
2. Create the Cloudflare Tunnel and note the token; map `api.<domain>` → `http://api:8080` — on Cloudflare.
3. Install the GitHub Actions self-hosted runner (Settings → Actions → Runners → New self-hosted runner), register it as a **systemd service** so it survives reboots.
4. Add the runner's user to the `docker` group.
5. Clone the repo to the deploy directory and run `scripts/setup-env.sh` to generate `.env`.
6. Push to `main` and confirm the workflow goes green.

---

## 8. Security Posture & Accepted Risks

**Mitigated by this design:**
- No inbound ports open; no public IP required.
- Postgres and Seq unreachable from the internet.
- JWT signing key never enters git history.
- Self-hosted runner only runs on a private repo.
- A tree that does not compile cannot deploy (§6.1).

**Accepted risks (explicit dev decisions, recorded so they are not mistaken for oversights):**

| Risk | Impact | Why accepted |
|---|---|---|
| **No tests in CI** | Code that compiles but is behaviourally wrong merges to `main` and deploys straight to production; discovered only by using the app. | Dev's decision. This is a demo build. Partially mitigated by the compile gate (§6.1), which catches non-compiling merges — the failure mode that actually occurred on `main`. Behavioural regressions remain uncaught; run `dotnet test` locally before merging. |
| **Demo accounts use password `123`** | Anyone who learns a demo username can sign in as cashier/kitchen/order staff over the public internet and mutate demo data. | Dev's decision. Data is demo-only. Note this is materially safer than it would be with a leaked JWT secret, since an attacker still needs a valid username and only gets that account's permissions — not Owner. |

**Revisit triggers** — if any of these become true, the two accepted risks above should be re-examined: the deployment starts holding real (non-demo) restaurant data; the app is handed to real users; or the repo is flipped back to public.

---

## 9. Related Work (separate specs)

- **Demo seed-data overhaul** — verify semantic correctness of all seeded data, seed ingredients (`Item` with `IsStockable=true`) and `BomLine` recipe rows (currently seeded nowhere), and correct the choice-category modelling (`CashierDemoSeeder.cs:615` seeds a category named "Đổi nước" whose *swap* semantics conflict with the *add-on* semantics of its siblings). Required before report screenshots go into documentation. Blocked on reading `docs/RPOM_Glossary.md` and the set-menu specs first.
- **Frontend CI/CD** — `Operations-Management-System-FE` is a Vite build; `VITE_API_BASE_URL` is baked at **build time**, so the API hostname must be decided before the frontend pipeline is designed. It will point at `api.<domain>` from §3, and that origin must be added to `Cors:AllowedOrigins` from §5.1.
