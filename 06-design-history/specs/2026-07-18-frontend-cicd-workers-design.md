# Operations FE — CI/CD & Public Deployment Design Spec

**Status:** ✅ Approved design — ready for implementation planning
**Date:** 2026-07-18
**Feature area:** Infrastructure / Delivery pipeline (`Operations-Management-System-FE` only)

> Brainstormed and agreed with Dương Hoàng Long on 2026-07-18. Covers the frontend only. The backend pipeline is a separate spec — see `2026-07-16-rpom-backend-cicd-design.md`. This is the FE half anticipated by that spec's §9.

---

## 1. Scope & Key Decisions

**Goal:** merging to `main` on `Operations-Management-System-FE` automatically builds the Vite SPA and deploys it to Cloudflare, reachable publicly at `https://operation.tuyetlangsa.com`.

**In scope:**
- A Cloudflare **Workers Static Assets** project connected to the FE repo via Git (Workers Builds).
- Build on every push to `main`; preview builds for non-production branches.
- Public exposure via a Cloudflare custom domain with automatic TLS.
- Three files committed to the repo to make the build deterministic and route the SPA correctly (§5).
- The production API base URL, baked into the bundle at build time.

**Explicitly out of scope:**
- ❌ **Automated tests in CI** — consistent with the backend decision. `npm run build` runs `tsc -b` first, so a type error fails the build (a compile gate, §6). No unit/integration tests run.
- ❌ **Preview builds calling the production API** — preview origins (`*.workers.dev`) are not in the backend CORS allow-list, so the browser blocks their API calls. Accepted: previews are for visual review only (§7).
- ❌ **Classic Cloudflare Pages** — evaluated and rejected in favour of Workers Static Assets (§3).
- ❌ GitHub Actions, a self-hosted runner, Docker. Cloudflare builds on its own infrastructure; the home server is not involved.
- ❌ Staging environment, blue/green, rollback automation beyond Cloudflare's built-in deployment history.

**Key decisions:**

| Decision | Choice | Rationale |
|---|---|---|
| Hosting platform | **Cloudflare Workers Static Assets** | Cloudflare's recommended path for new projects; Pages is in maintenance mode. Strictly a superset (edge logic / bindings available later). The dev landed on this wizard and chose it after a side-by-side comparison. |
| Deploy trigger | Push to `main` (Workers Builds) | `main` is the repo's default branch. |
| API base URL | `.env.production` committed, `VITE_API_BASE_URL=https://rpomapi.tuyetlangsa.com` | Vite bakes `VITE_*` at build time. `.env.production` wins over `.env` in production mode — deterministic, no dashboard ambiguity. The URL is not a secret. |
| SPA routing | `not_found_handling: "single-page-application"` in `wrangler.jsonc` | Native Workers static-assets SPA fallback — no `_redirects` file needed. |
| Node version | Pinned to `22` via `.node-version` | Reproducible builds; Vite 8 + TS 6 need a recent Node. Node 22 is current LTS. |
| Public exposure | Cloudflare custom domain | Domain already on Cloudflare — add domain, TLS is automatic. |

---

## 2. Prerequisites

1. **GitHub app authorization (owner: `Thinhhaaus`)** — the repo is `Thinhhaaus/Operations-Management-System-FE`, owned by a different account than the backend. The Cloudflare GitHub app must have access to this repo. Verified present: the repo already appears selectable in the Workers wizard, so the app is authorized. If it were not, only the repo owner (Thinh) — or an admin collaborator — could grant it.
2. **Repo is private** — verified 2026-07-16 (HTTP 404 unauthenticated). No change needed.
3. **Backend must be live** at `https://rpomapi.tuyetlangsa.com` for the deployed FE to function. The FE deploy itself does not depend on the backend, but the running app does.

---

## 3. Why Workers Static Assets over classic Pages

Both host a static SPA and both give Git-driven auto-deploy with per-branch previews, a custom domain, and TLS. The comparison came down to one axis:

- **Pages** is more mature with more troubleshooting resources, and needs zero config (build command + output dir). But it is in **maintenance mode** — no new features.
- **Workers Static Assets** is the path Cloudflare now recommends for new projects and is a strict superset (edge functions, KV/D1/R2 bindings available later). It costs one extra config file (`wrangler.jsonc`, ~8 lines).

The extra file is negligible; the future-proofing and the fact that the dev was already in the Workers wizard tipped the decision to Workers. Recorded so the choice is not mistaken for an accident.

---

## 4. Runtime Architecture

```
git push main
   → Cloudflare Workers Builds: clone repo
   → npm install (incl. devDependencies)
   → npm run build   (tsc -b && vite build → dist/)
   → npx wrangler deploy   (uploads dist/ as the Worker's static assets)
   → served from Cloudflare's global edge at operation.tuyetlangsa.com
```

**Traffic path:** `client → Cloudflare edge (TLS + static asset serving) → dist/`

No origin server, no container, no tunnel. The home server (`home-server`, the backend host) is not in this path at all. The only cross-system dependency is runtime: the SPA's XHR/fetch calls go to `https://rpomapi.tuyetlangsa.com`.

---

## 5. Files Committed to the Repo

Three additive files, all prerequisites for the first deploy. None changes application behaviour.

**5.1 `wrangler.jsonc`** — the Worker configuration `wrangler deploy` reads:

```jsonc
{
  "name": "thinhhaaus-operations-management-system-fe",
  "compatibility_date": "2026-07-18",
  "assets": {
    "directory": "./dist",
    "not_found_handling": "single-page-application"
  }
}
```

- `name` **must match** the Worker name created by the wizard (lowercase). A mismatch would deploy to the wrong / a new Worker.
- `assets.directory` is Vite's output dir.
- `not_found_handling: "single-page-application"` serves `index.html` (HTTP 200) for any unmatched path, so react-router deep links survive a page refresh.

**5.2 `.env.production`** — the production API base URL:

```
VITE_API_BASE_URL=https://rpomapi.tuyetlangsa.com
```

Read at `src/config/env.ts:2`. `vite build` runs in production mode and loads `.env.production`, which takes precedence over the committed `.env` (currently `http://localhost:5080`). `.env.local` (git-ignored) keeps localhost for local dev. Clean separation, no ambiguity.

**5.3 `.node-version`** — pins the Node major version to `22` so Cloudflare's build image cannot silently change Node under the build.

---

## 6. Pipeline

Configured in the Workers "Set up your application" wizard:

- **Build command:** `npm run build` (the field is empty by default — it must be filled).
- **Deploy command:** `npx wrangler deploy` (wizard default).
- **Builds for non-production branches:** enabled → feature branches get preview URLs.

**Do not click Deploy until the three §5 files are on `main`.** With an empty build command and no `wrangler.jsonc`, `wrangler deploy` has nothing to build or upload.

### 6.1 The compile gate is free here

`npm run build` = `tsc -b && vite build`. `tsc -b` type-checks the whole project first; a TypeScript error fails the build, and Cloudflare keeps serving the previous good deployment. This is the same failure mode the backend spec had to add a dedicated gate for (§6.1 there) — here it comes for free. It does **not** run tests.

---

## 7. Security & Accepted Risks

**Mitigated by this design:**
- No origin server exposed; static assets served entirely from Cloudflare's edge.
- TLS automatic; the API base URL is public, not a secret, so committing it is safe.
- A tree that does not type-check cannot deploy (§6.1).

**Accepted risks (explicit dev decisions):**

| Risk | Impact | Why accepted |
|---|---|---|
| **No tests in CI** | Behaviourally-wrong-but-compiling code deploys straight to production. | Consistent with the backend decision; demo build. Partially mitigated by the `tsc` compile gate. Run tests locally before merging. |
| **Preview builds cannot call the production API** | `*.workers.dev` preview origins are blocked by backend CORS. | Accepted: previews are for UI review only. Adding preview origins to backend CORS was rejected to keep the allow-list tight. |

**Revisit trigger** — if preview builds must exercise the real API (e.g. for QA), add the preview origin(s) to the backend `Cors:AllowedOrigins` (`CORS_ORIGIN_n` in `/etc/rpom/prod.env`) and redeploy the backend.

---

## 8. Post-Deploy Verification

1. `curl -sS -o /dev/null -w '%{http_code}' https://operation.tuyetlangsa.com/` returns `200`.
2. `grep -r rpomapi.tuyetlangsa.com dist/assets` finds the production API URL in the built bundle — and `grep -r localhost:5080 dist/assets` finds nothing (proves the build did not pick up the dev `.env`).
3. Deep-link refresh: loading `https://operation.tuyetlangsa.com/kitchen` directly returns the app, not a 404 (proves SPA fallback works).
4. In the browser, log in end-to-end — confirms the FE reaches the API and CORS is satisfied.

---

## 9. Related Work

- **Backend CI/CD** — `2026-07-16-rpom-backend-cicd-design.md`. Supplies `rpomapi.tuyetlangsa.com` (this spec's API target) and already allows `operation.tuyetlangsa.com` in CORS (verified 2026-07-18 via a preflight probe).
- **Server resilience (backend host)** — an unrelated WiFi-reconnect outage of the backend host was diagnosed on 2026-07-18 (headless box on WiFi, NetworkManager `no-secrets` reconnect failure). Not part of this spec; recommended fix is a wired ethernet uplink. Noted so the two are not conflated.
