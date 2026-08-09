# Rpom Backend CI/CD Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Merging to `main` on `RPOM-Backend` compiles the solution, then builds and deploys the API to the self-hosted Ubuntu box, served publicly at `api.<domain>` through a Cloudflare Tunnel.

**Architecture:** A GitHub Actions self-hosted runner on the Ubuntu box reacts to pushes on `main`. It compiles the whole solution inside the .NET SDK container (the Dockerfile only compiles `Rpom.Api`, so tests breaking would otherwise go unnoticed), then runs `docker compose -f compose.prod.yaml up -d --build`, then polls `/health`. Four containers run on the box: `api`, `postgres`, `seq`, `cloudflared`. Only `cloudflared` talks to the outside world, and it does so outbound-only — the box has no public IP.

**Tech Stack:** .NET 10, Docker Compose, GitHub Actions (self-hosted runner), Cloudflare Tunnel, Postgres 17 (pgvector), Seq.

**Spec:** `docs/06-design-history/specs/2026-07-16-rpom-backend-cicd-design.md`

**Note on TDD:** This plan is infrastructure work — YAML, compose files, and two small config changes. The dev decided on 2026-07-16 that CI runs no tests. Tasks 1 and 2 touch C# and are verified by running the app and keeping the existing 390-test suite green; the rest are verified by executing them against the real server. Where a step says "expected", that output is the pass condition.

---

## File Structure

| File | Responsibility | Task |
|---|---|---|
| `src/Rpom.Api/DependencyInjection.cs` (modify) | CORS origins read from configuration instead of hardcoded localhost | 1 |
| `src/Rpom.Api/appsettings.json` (modify) | Declares the default `Cors:AllowedOrigins` dev list | 1 |
| `src/Rpom.Api/Program.cs` (modify) | Fails startup in Production if the JWT secret is still the placeholder | 2 |
| `compose.prod.yaml` (create) | Production stack: api + postgres + seq + cloudflared | 3 |
| `scripts/setup-env.sh` (create) | One-time generation of `/etc/rpom/prod.env` | 4 |
| `.github/workflows/deploy.yml` (create) | Compile gate → deploy → health check | 5 |

`compose.yaml` is **not** touched — it stays the dev stack.

---

## Task 0: Prerequisite — make the repository private

**This is a manual step for the dev. Nothing else in this plan may run until it is done.**

`tuyetlangsa/RPOM-Backend` is public (verified 2026-07-16: unauthenticated `api.github.com` returns HTTP 200). A self-hosted runner on a public repo lets anyone who can trigger a workflow run code on the box that also hosts the production database. Spec §2.

- [ ] **Step 1: Change visibility**

On GitHub: `Settings` → `General` → `Danger Zone` → `Change repository visibility` → `Private`.
Re-add teammates as collaborators afterwards.

- [ ] **Step 2: Verify it is private**

Run:
```bash
curl -s -o /dev/null -w "%{http_code}\n" https://api.github.com/repos/tuyetlangsa/RPOM-Backend
```
Expected: `404` (a public repo returns `200`).

---

## Task 1: CORS origins from configuration

**Files:**
- Modify: `src/Rpom.Api/DependencyInjection.cs:8-31`
- Modify: `src/Rpom.Api/appsettings.json`
- Modify: `src/Rpom.Api/Program.cs:19` (call site gains a `configuration` argument)

The four dev origins are hardcoded, so a frontend on a real domain is blocked with no way to fix it short of a rebuild.

- [ ] **Step 1: Add the `Cors` section to `appsettings.json`**

Insert after the `"AllowedHosts": "*",` line:

```json
  "Cors": {
    "AllowedOrigins": [
      "http://localhost:3000",
      "http://localhost:5173",
      "http://localhost:5174",
      "http://localhost:5175"
    ]
  },
```

- [ ] **Step 2: Read the origins from configuration**

In `src/Rpom.Api/DependencyInjection.cs`, replace the whole file with:

```csharp
using Rpom.Api.Endpoints;
using Rpom.Api.Middleware;

namespace Rpom.Api;

public static class DependencyInjection
{
    public static IServiceCollection AddPresentation(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        services.AddEndpointsApiExplorer();
        services.AddExceptionHandler<GlobalExceptionHandler>();
        services.AddProblemDetails();

        // Origins come from Cors:AllowedOrigins so a deployed frontend can be allowed
        // via Cors__AllowedOrigins__0 in the server env, with no rebuild.
        string[] allowedOrigins = configuration
            .GetSection("Cors:AllowedOrigins")
            .Get<string[]>() ?? [];

        services.AddCors(options =>
        {
            options.AddDefaultPolicy(policy =>
                policy
                    .WithOrigins(allowedOrigins)
                    .AllowAnyHeader()
                    .AllowAnyMethod()
                    .AllowCredentials());
        });

        services.AddEndpoints(typeof(DependencyInjection).Assembly);
        return services;
    }
}
```

- [ ] **Step 3: Update the call site**

In `src/Rpom.Api/Program.cs`, change:

```csharp
    .AddPresentation()
```

to:

```csharp
    .AddPresentation(builder.Configuration)
```

- [ ] **Step 4: Build**

Run: `dotnet build`
Expected: `0 Error(s)`.

- [ ] **Step 5: Verify the origins are actually loaded**

Run:
The dev port is **5080** (`src/Rpom.Api/Properties/launchSettings.json`), not 5000. (Was 5130 until 2026-07-31; aligned with the Docker host port.)

```bash
dotnet run --project src/Rpom.Api &
sleep 8
curl -s -i -X OPTIONS http://localhost:5080/api/auth/login \
  -H "Origin: http://localhost:5173" \
  -H "Access-Control-Request-Method: POST" | head -12
kill %1
```
Expected: the response contains `Access-Control-Allow-Origin: http://localhost:5173`.
If it does not, the section name or the array binding is wrong — do not proceed.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Api/DependencyInjection.cs src/Rpom.Api/appsettings.json src/Rpom.Api/Program.cs
git commit -m "Read CORS origins from configuration

- Hardcoded localhost origins blocked any deployed frontend
- Cors__AllowedOrigins__N can now add an origin without a rebuild"
```

---

## Task 2: Fail fast when the JWT secret is still the placeholder

**Files:**
- Modify: `src/Rpom.Api/Program.cs` (right after the builder is created)

`appsettings.json:17` ships `REPLACE_ME_WITH_A_LONG_RANDOM_SECRET_AT_LEAST_32_CHARS_LONG` (line 9 before Task 1 inserted the `Cors` section), and it must stay a placeholder — the real key arrives via `Jwt__Secret`. Without this guard, a missing or misspelled env var means the API silently runs on a signing key that is committed to the repo, and anyone who reads it can mint a token for any account. `src/Rpom.Infrastructure/DependencyInjection.cs:207` reads the secret eagerly at startup, so the guard belongs before service registration.

- [ ] **Step 1: Add the guard**

In `src/Rpom.Api/Program.cs`, immediately after:

```csharp
WebApplicationBuilder builder = WebApplication.CreateBuilder(args);
```

insert:

```csharp
// Production must never sign tokens with the placeholder key committed to the repo:
// anyone who can read appsettings.json could otherwise mint a valid token for any account.
if (builder.Environment.IsProduction())
{
    const string placeholderSecret =
        "REPLACE_ME_WITH_A_LONG_RANDOM_SECRET_AT_LEAST_32_CHARS_LONG";
    string? jwtSecret = builder.Configuration["Jwt:Secret"];

    if (string.IsNullOrWhiteSpace(jwtSecret) || jwtSecret == placeholderSecret)
    {
        throw new InvalidOperationException(
            "Jwt:Secret is unset or still the placeholder. Set Jwt__Secret in /etc/rpom/prod.env "
            + "before starting the API in Production.");
    }
}
```

- [ ] **Step 2: Build**

Run: `dotnet build`
Expected: `0 Error(s)`.

- [ ] **Step 3: Verify it refuses to start in Production with the placeholder**

`--no-launch-profile` is mandatory. `src/Rpom.Api/Properties/launchSettings.json:9-10` hardcodes `"ASPNETCORE_ENVIRONMENT": "Development"`, and a launch profile's `environmentVariables` **override the ambient env var** — so without the flag this command runs in Development, the guard is skipped, and the step passes even when the guard is completely broken. It would be a false negative that verifies nothing.

Run:
```bash
ASPNETCORE_ENVIRONMENT=Production dotnet run --project src/Rpom.Api --no-launch-profile 2>&1 | head -5
```
Expected: the process exits with `InvalidOperationException: Jwt:Secret is unset or still the placeholder`.

- [ ] **Step 4: Verify a real secret lets it past the guard**

Run:
```bash
ASPNETCORE_ENVIRONMENT=Production Jwt__Secret="$(openssl rand -base64 48)" \
  dotnet run --project src/Rpom.Api --no-launch-profile 2>&1 | head -8
```
Expected: no `Jwt:Secret` exception, and the log line `Hosting environment: Production` — that line is what proves the environment really was Production and this is not another false negative. What happens next does not matter: if no local Postgres is running it dies on the connection, and if one is running it starts fully. Both are a pass, because both are failures *after* the guard rather than at it. Stop it with Ctrl-C.

- [ ] **Step 5: Verify Development is unaffected**

Run: `dotnet test`
Expected: `Failed: 0`, 390 passing. The guard is Production-only, so nothing should change.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Api/Program.cs
git commit -m "Refuse to start in Production with the placeholder JWT secret

- A missing Jwt__Secret would silently sign tokens with the repo's committed
  placeholder, letting anyone forge a token for any account
- Turns a silent auth hole into a failed deploy"
```

---

## Task 3: Production compose stack

**Files:**
- Create: `compose.prod.yaml`

Note two deliberate choices. First, `api` publishes to `127.0.0.1:8080` — loopback only, so the runner's health check can reach it while nothing on the network can. This is the single published port in the stack. Second, every secret uses `${VAR:?message}`, so compose refuses to start rather than silently defaulting.

- [ ] **Step 1: Create `compose.prod.yaml`**

```yaml
name: rpom-prod

services:
  postgres:
    image: pgvector/pgvector:pg17
    container_name: rpom-prod-postgres
    restart: unless-stopped
    environment:
      POSTGRES_DB: rpom
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}
    volumes:
      - rpom-prod-postgres-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres -d rpom"]
      interval: 5s
      timeout: 5s
      retries: 5

  seq:
    image: datalust/seq:latest
    container_name: rpom-prod-seq
    restart: unless-stopped
    environment:
      ACCEPT_EULA: "Y"
      SEQ_FIRSTRUN_ADMINPASSWORD: ${SEQ_FIRSTRUN_ADMINPASSWORD:?SEQ_FIRSTRUN_ADMINPASSWORD is required}
    volumes:
      - rpom-prod-seq-data:/data
    ports:
      # Tailscale IP only — logs are reachable from the tailnet, never from the internet.
      - "${SEQ_BIND_IP:?SEQ_BIND_IP is required}:8081:80"

  api:
    container_name: rpom-prod-api
    restart: unless-stopped
    build:
      context: .
      dockerfile: src/Rpom.Api/Dockerfile
    depends_on:
      postgres:
        condition: service_healthy
      seq:
        condition: service_started
    environment:
      ASPNETCORE_ENVIRONMENT: Production
      ASPNETCORE_URLS: http://+:8080
      ConnectionStrings__Database: Host=postgres;Database=rpom;Username=postgres;Password=${POSTGRES_PASSWORD}
      Jwt__Secret: ${Jwt__Secret:?Jwt__Secret is required}
      Bootstrap__OwnerPassword: ${Bootstrap__OwnerPassword:?Bootstrap__OwnerPassword is required}
      Cors__AllowedOrigins__0: ${CORS_ORIGIN_0:?CORS_ORIGIN_0 is required}
      Serilog__WriteTo__1__Args__serverUrl: http://seq:5341
    ports:
      # Loopback only — for the runner's health check. Not reachable off-box.
      - "127.0.0.1:8080:8080"

  cloudflared:
    image: cloudflare/cloudflared:latest
    container_name: rpom-prod-cloudflared
    restart: unless-stopped
    command: tunnel --no-autoupdate run --token ${TUNNEL_TOKEN:?TUNNEL_TOKEN is required}
    depends_on:
      - api

volumes:
  rpom-prod-postgres-data:
  rpom-prod-seq-data:
```

- [ ] **Step 2: Verify the file parses and demands its secrets**

Run: `docker compose -f compose.prod.yaml config; echo "exit=$?"`
Expected: a **non-zero exit** with `error while interpolating ... required variable ... is missing`. That failure is the pass condition — it proves no secret silently defaults to empty.

Do not assert on *which* variable is named. Compose reports only the first missing one it encounters, and that order does not follow the file's declaration order (in practice it reports `TUNNEL_TOKEN`, not `POSTGRES_PASSWORD`). The non-zero exit is the contract; the variable name is not.

- [ ] **Step 3: Verify it parses when the variables exist**

Run:
```bash
POSTGRES_PASSWORD=x SEQ_FIRSTRUN_ADMINPASSWORD=x SEQ_BIND_IP=127.0.0.1 \
Jwt__Secret=x Bootstrap__OwnerPassword=x CORS_ORIGIN_0=http://localhost:5173 TUNNEL_TOKEN=x \
docker compose -f compose.prod.yaml config > /dev/null && echo OK
```
Expected: `OK`.

- [ ] **Step 4: Commit**

```bash
git add compose.prod.yaml
git commit -m "Add production compose stack

- api/postgres/seq/cloudflared; only cloudflared reaches the internet, outbound only
- Seq binds to the Tailscale IP, api to loopback for the runner health check
- Every secret is \${VAR:?} so a missing value fails the deploy loudly"
```

---

## Task 4: One-time environment setup script

**Files:**
- Create: `scripts/setup-env.sh`

`/etc/rpom/prod.env` lives **outside** the runner workspace on purpose. `actions/checkout` defaults to `clean: true`, which runs `git clean -ffdx` and deletes ignored files — an `.env` inside the workspace would be wiped on the second deploy.

- [ ] **Step 1: Create `scripts/setup-env.sh`**

```bash
#!/usr/bin/env bash
# One-time generation of the production env file. Run on the server.
#   sudo ./scripts/setup-env.sh
# Lives outside the runner workspace: actions/checkout runs `git clean -ffdx`,
# which would delete an ignored .env inside the checkout on every deploy.
set -euo pipefail

ENV_DIR=/etc/rpom
ENV_FILE="$ENV_DIR/prod.env"

if [ -f "$ENV_FILE" ]; then
    echo "$ENV_FILE already exists. Refusing to overwrite — rotating secrets invalidates"
    echo "every issued JWT and the existing Postgres volume's password."
    exit 1
fi

read -rp "Cloudflare Tunnel token: " TUNNEL_TOKEN
read -rp "Tailscale IP of this server (for Seq, e.g. 100.x.y.z): " SEQ_BIND_IP
read -rp "Frontend origin to allow via CORS (e.g. https://app.example.com): " CORS_ORIGIN_0
read -rsp "Bootstrap Owner password: " BOOTSTRAP_OWNER_PASSWORD; echo

mkdir -p "$ENV_DIR"
umask 077
cat > "$ENV_FILE" <<EOF
POSTGRES_PASSWORD=$(openssl rand -base64 32)
Jwt__Secret=$(openssl rand -base64 48)
SEQ_FIRSTRUN_ADMINPASSWORD=$(openssl rand -base64 24)
Bootstrap__OwnerPassword=${BOOTSTRAP_OWNER_PASSWORD}
TUNNEL_TOKEN=${TUNNEL_TOKEN}
SEQ_BIND_IP=${SEQ_BIND_IP}
CORS_ORIGIN_0=${CORS_ORIGIN_0}
EOF
chmod 600 "$ENV_FILE"

echo "Wrote $ENV_FILE (chmod 600)."
echo "Secrets are generated once and never rotate automatically."
```

- [ ] **Step 2: Make it executable**

Run: `chmod +x scripts/setup-env.sh`

- [ ] **Step 3: Verify it is valid bash**

Run: `bash -n scripts/setup-env.sh && echo "syntax OK"`
Expected: `syntax OK`.

- [ ] **Step 4: Commit**

```bash
git add scripts/setup-env.sh
git commit -m "Add one-time production env setup script

- Generates Postgres/JWT/Seq secrets, prompts for tunnel token and origins
- Writes /etc/rpom/prod.env outside the workspace, which checkout would wipe
- Refuses to overwrite: rotating would invalidate every JWT and the DB password"
```

---

## Task 5: Deploy workflow

**Files:**
- Create: `.github/workflows/deploy.yml`

- [ ] **Step 1: Create `.github/workflows/deploy.yml`**

```yaml
name: Deploy

on:
  push:
    branches: [main]

# Never let two deploys touch the stack at once.
concurrency:
  group: deploy-production
  cancel-in-progress: false

jobs:
  deploy:
    runs-on: self-hosted
    env:
      ENV_FILE: /etc/rpom/prod.env
      COMPOSE: compose.prod.yaml

    steps:
      - uses: actions/checkout@v4

      # The Dockerfile publishes only Rpom.Api, so tests that stop compiling would
      # still yield a green deploy. origin/main was broken exactly this way on
      # 2026-07-16. This gate builds everything; it does not run tests.
      - name: Compile the whole solution
        run: |
          docker run --rm \
            -v "$PWD":/src -w /src \
            -v "$HOME/.nuget/packages":/root/.nuget/packages \
            mcr.microsoft.com/dotnet/sdk:10.0 \
            dotnet build --configuration Release

      - name: Deploy
        run: docker compose --env-file "$ENV_FILE" -f "$COMPOSE" up -d --build

      - name: Wait for health
        run: |
          for i in $(seq 1 45); do
            if curl -fsS http://127.0.0.1:8080/health > /dev/null; then
              echo "healthy after ${i} attempt(s)"
              exit 0
            fi
            sleep 2
          done
          echo "::error::/health did not return 200 within 90s"
          docker compose --env-file "$ENV_FILE" -f "$COMPOSE" logs --tail=80 api
          exit 1

      - name: Prune old images
        if: always()
        run: docker image prune -f
```

- [ ] **Step 2: Verify the YAML parses**

Run: `python3 -c "import yaml,sys; yaml.safe_load(open('.github/workflows/deploy.yml')); print('YAML OK')"`
Expected: `YAML OK`.

- [ ] **Step 3: Commit — but do not push yet**

The runner does not exist until Task 6. Pushing this to `main` now would queue a job with nothing to run it.

```bash
git add .github/workflows/deploy.yml
git commit -m "Add deploy workflow

- Compile gate first: the Dockerfile builds only Rpom.Api, so a non-compiling
  test project would otherwise deploy green
- Health check polls /health on loopback, dumps api logs and fails on timeout
- Serialised by a concurrency group so two pushes cannot race the stack"
```

---

## Task 6: Server setup

**Manual steps on the Ubuntu box and in the Cloudflare/GitHub dashboards.** Task 0 must be done first.

- [ ] **Step 1: Create the Cloudflare Tunnel**

Cloudflare dashboard → Zero Trust → Networks → Tunnels → Create a tunnel → Cloudflared.
Name it (e.g. `rpom-prod`). Copy the token — this is `TUNNEL_TOKEN`.
Under Public Hostnames, add: hostname `api.<your-domain>`, service `HTTP`, URL `api:8080`.

The URL uses the compose service name, not an IP: `cloudflared` resolves it over the compose network.

- [ ] **Step 2: Find the server's Tailscale IP**

Run on the server: `tailscale ip -4`
Expected: a `100.x.y.z` address. This is `SEQ_BIND_IP`.

- [ ] **Step 3: Install the self-hosted runner**

GitHub → repo → Settings → Actions → Runners → New self-hosted runner → Linux.
Follow the shown commands, then install it as a service so it survives reboots:

```bash
sudo ./svc.sh install
sudo ./svc.sh start
sudo ./svc.sh status
```
Expected: `active (running)`.

- [ ] **Step 4: Give the runner access to Docker**

```bash
sudo usermod -aG docker "$(whoami)"
sudo ./svc.sh stop && sudo ./svc.sh start
```

Verify the runner's user can reach the daemon: `docker ps`
Expected: a table, not `permission denied`.

- [ ] **Step 5: Copy the setup script to the server and create the env file**

Do **not** clone the repo onto the server. The runner checks the code out itself, using the `GITHUB_TOKEN` GitHub mints per job, into `~/actions-runner/_work/RPOM-Backend/RPOM-Backend` — that checkout is what gets deployed. A second clone at `~/rpom` would never update, and anyone later running `docker compose` from it would be acting on stale config. It would also mean parking a long-lived PAT on the server (the repo is private now, so `git clone` over HTTPS needs one) purely to fetch one 30-line script.

`scripts/setup-env.sh` is self-contained — it reads nothing from the repo and only writes `/etc/rpom/prod.env`. Copy just that file.

From the dev laptop:
```bash
scp scripts/setup-env.sh <user>@<tailscale-ip>:~/
```

Then on the server:
```bash
chmod +x ~/setup-env.sh
sudo ~/setup-env.sh
```
Answer the prompts with the token from Step 1, the IP from Step 2, the frontend origin, and a Bootstrap Owner password.

For later troubleshooting, address the stack by project name rather than by file — this works from any directory and always targets what is actually running:
```bash
docker compose -p rpom-prod ps
docker compose -p rpom-prod logs -f api
```

- [ ] **Step 6: Verify the env file**

```bash
sudo test -f /etc/rpom/prod.env && sudo stat -c '%a' /etc/rpom/prod.env
```
Expected: `600`.

---

## Task 7: First deploy

- [ ] **Step 1: Merge the pipeline branch to `main`**

Open a PR with Tasks 1–5 and merge it. This push is what triggers the first run.

- [ ] **Step 2: Watch the run**

GitHub → Actions → the `Deploy` run.
Expected: all four steps green. If "Compile the whole solution" fails, `main` does not compile — fix that first; nothing was deployed.

- [ ] **Step 3: Verify the containers are up**

On the server:
```bash
docker compose -p rpom-prod ps
```
Expected: `rpom-prod-api`, `rpom-prod-postgres`, `rpom-prod-seq`, `rpom-prod-cloudflared` all `Up`, postgres `(healthy)`.

- [ ] **Step 4: Verify the API is live locally**

```bash
curl -fsS http://127.0.0.1:8080/health && echo " <- healthy"
```
Expected: `Healthy <- healthy`.

- [ ] **Step 5: Verify migrations and seeding ran**

Tables are snake_case (`DependencyInjection.cs:109` calls `UseSnakeCaseNamingConvention()`), and the schema is `public` (`Schemas.cs:5`). The migrations-history table keeps its explicit EF name.

```bash
docker exec rpom-prod-postgres psql -U postgres -d rpom -c "SELECT count(*) FROM \"__EFMigrationsHistory\";"
docker exec rpom-prod-postgres psql -U postgres -d rpom -c "SELECT count(*) FROM ticket_invoices;"
```
Expected: 32 migrations, and a non-zero invoice count (`ReportDemoSeeder` seeds 7 days of data).

- [ ] **Step 6: Verify public access through the tunnel**

From any machine, **not** on the tailnet:
```bash
curl -fsS https://api.<your-domain>/health && echo " <- public OK"
```
Expected: `Healthy <- public OK`, over HTTPS with a valid certificate.

- [ ] **Step 7: Verify nothing else is exposed**

```bash
curl -m 5 https://api.<your-domain>:5432 ; echo "exit=$?"
```
Expected: a non-zero exit (connection refused or timeout). Postgres must not be reachable.

Confirm Seq is tailnet-only — from a tailnet machine `http://<tailscale-ip>:8081` loads, and the port is absent from `sudo ss -tlnp | grep 8081` on any public interface.

- [ ] **Step 8: Verify the JWT guard is actually holding**

```bash
docker exec rpom-prod-api printenv Jwt__Secret | head -c 12; echo "..."
```
Expected: a random string — **not** `REPLACE_ME_WI`. If it shows the placeholder, the API should not have started at all; stop and fix Task 2.

- [ ] **Step 9: Prove redeploy works end to end**

Push a trivial commit to `main` (e.g. a README line). Watch Actions go green, then re-run Step 4.
Expected: healthy again, and `/etc/rpom/prod.env` still exists — proving `git clean -ffdx` did not eat it.

---

## Follow-ups (not in this plan)

- **`Rpom.Worker` is intentionally not deployed, and nothing is lost by that.** Quartz is registered in `src/Rpom.Infrastructure/DependencyInjection.cs:138`, and `src/Rpom.Api/Program.cs:20` calls `AddInfrastructure` — so all three jobs (`ProcessOutboxJob`, `EInvoicePublishJob`, `MarkLateOrderItemsJob`, wired at `DependencyInjection.cs:115-117`) run **inside the API process** and therefore do run in production. `Rpom.Worker` is still the unmodified .NET template: `Worker.cs` only logs `"Worker running at: {time}"` every second and does not reference Infrastructure. Note `CLAUDE.md §16` describes Worker as hosting the Quartz jobs — that is stale; the code disagrees.
- **Quartz uses the in-memory job store** (`DependencyInjection.cs:144`, with a `TODO` about `UsePersistentStore`). Jobs are re-registered from code on every startup, so a redeploy does not lose the schedule. It does mean the stack must never run more than one `api` replica, or every job fires twice. Not a problem for this single-container design — just do not scale `api` without switching to a persistent, clustered store first.
- **Demo seed-data overhaul** — separate spec (spec §9).
- **Frontend pipeline** — separate spec. Its origin must be added to `CORS_ORIGIN_0`, and `VITE_API_BASE_URL` must be `https://api.<domain>` at build time.
