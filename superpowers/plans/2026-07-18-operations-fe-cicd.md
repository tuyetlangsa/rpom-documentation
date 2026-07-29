# Operations FE CI/CD (Cloudflare Workers) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Auto-build and deploy the `Operations-Management-System-FE` Vite SPA to Cloudflare Workers Static Assets on every push to `main`, served at `https://operation.tuyetlangsa.com`.

**Architecture:** Cloudflare Workers Builds clones the repo, runs `npm run build`, then `npx wrangler deploy` uploads `dist/` as the Worker's static assets, served from Cloudflare's edge. No GitHub Actions, no self-hosted runner, no Docker, no origin server. The only cross-system dependency is runtime: the SPA calls `https://rpomapi.tuyetlangsa.com`.

**Tech Stack:** Vite 8, React 19, TypeScript 6, Cloudflare Workers Static Assets, `wrangler`.

**Design spec:** `docs/06-design-history/specs/2026-07-18-frontend-cicd-workers-design.md`

**Repo under change:** `Operations-Management-System-FE` (owner `Thinhhaaus`). All file paths below are relative to that repo's root unless noted. Plan document lives in the `CapstoneProject` docs repo.

---

## File Structure

All changes are in `Operations-Management-System-FE`. No application code changes.

- **Create `wrangler.jsonc`** — Worker config `wrangler deploy` reads (assets dir + SPA fallback).
- **Create `.env.production`** — production API base URL, baked into the bundle at build time.
- **Create `.node-version`** — pins Node 22 for reproducible builds.
- **Modify `CLAUDE.md:26`** — make the env-commit convention explicit (`.env.production` is committed public config).

---

## Task 1: Create a feature branch off `main`

**Files:** none (branch setup)

- [ ] **Step 1: Move to the FE repo and sync `main`**

Run:
```bash
cd ~/CapstoneProject/Operations-Management-System-FE
git fetch origin
git checkout main
git pull --ff-only origin main
```
Expected: on `main`, up to date with `origin/main`.

- [ ] **Step 2: Create the feature branch**

Run:
```bash
git checkout -b feature/cloudflare-workers-cicd
git branch --show-current
```
Expected output: `feature/cloudflare-workers-cicd`

---

## Task 2: Pin the Node version

**Files:**
- Create: `.node-version`

- [ ] **Step 1: Create `.node-version`**

File content (exactly one line, no trailing blank line):
```
22
```

- [ ] **Step 2: Commit**

Run:
```bash
git add .node-version
git commit -m "chore: pin Node 22 for reproducible builds"
```
Expected: one file committed.

---

## Task 3: Add the production API base URL

**Files:**
- Create: `.env.production`

- [ ] **Step 1: Create `.env.production`**

File content:
```
VITE_API_BASE_URL=https://rpomapi.tuyetlangsa.com
```

Rationale: `vite build` runs in production mode and loads `.env.production`, which takes precedence over the committed `.env` (`http://localhost:5080`) and over `.env.local`. The value is read at `src/config/env.ts:2`. It is a public URL, not a secret.

- [ ] **Step 2: Confirm `.env.production` is NOT git-ignored**

Run:
```bash
git check-ignore -v .env.production; echo "exit=$?"
```
Expected: no path printed, `exit=1` (meaning the file is not ignored and can be committed).

- [ ] **Step 3: Commit**

Run:
```bash
git add .env.production
git commit -m "chore: add production API base URL for Cloudflare build"
```
Expected: one file committed.

---

## Task 4: Add the Worker configuration

**Files:**
- Create: `wrangler.jsonc`

- [ ] **Step 1: Create `wrangler.jsonc`**

File content:
```jsonc
{
  "name": "operations-management-system-fe",
  "compatibility_date": "2026-07-18",
  "assets": {
    "directory": "./dist",
    "not_found_handling": "single-page-application"
  }
}
```

Notes:
- `name` MUST match the Worker name chosen in the Cloudflare wizard (Task 8). Both are `operations-management-system-fe`.
- No `main` script: this is an assets-only Worker. `wrangler` serves `dist/` directly.
- `not_found_handling: "single-page-application"` returns `index.html` (HTTP 200) for any unmatched path so react-router deep links survive a refresh.

- [ ] **Step 2: Validate the JSON parses**

Run:
```bash
node -e "const fs=require('fs');const s=fs.readFileSync('wrangler.jsonc','utf8').replace(/\/\/.*$/gm,'');JSON.parse(s);console.log('valid')"
```
Expected output: `valid`

- [ ] **Step 3: Commit**

Run:
```bash
git add wrangler.jsonc
git commit -m "chore: add wrangler config for Workers static assets"
```
Expected: one file committed.

---

## Task 5: Make the env-commit convention explicit in CLAUDE.md

**Files:**
- Modify: `CLAUDE.md:26`

Reason: the repo rule currently reads "không commit `.env`", but this plan intentionally commits `.env.production`. Update the rule so the repo is not self-contradictory. Tell teammate Thinh about this convention change.

- [ ] **Step 1: Replace the env line**

Find this line (line 26):
```
**Env:** `.env` → `VITE_API_BASE_URL=https://...` (bắt buộc cho luồng thật; không commit `.env`).
```

Replace with:
```
**Env:** `VITE_API_BASE_URL` is baked at build time. `.env.production` (production API URL, public config) IS committed for the Cloudflare build. `.env` / `.env.local` are dev overrides — `.env.local` stays out of git; local dev points at `http://localhost:5080`.
```

- [ ] **Step 2: Commit**

Run:
```bash
git add CLAUDE.md
git commit -m "docs: clarify env-commit convention (.env.production is committed)"
```
Expected: one file committed.

---

## Task 6: Verify a clean production build locally (the gate)

**Files:** none (verification)

This is the gate that must pass before touching Cloudflare. It proves the build compiles and bakes the correct API URL.

- [ ] **Step 1: Clean build**

Run:
```bash
rm -rf dist
npm ci
npm run build
```
Expected: `tsc -b` passes (no type errors), `vite build` writes `dist/`. A type error here means STOP and fix before continuing.

- [ ] **Step 2: Assert the production URL is baked in and localhost is absent**

Run:
```bash
echo "--- expect a match (prod URL present) ---"
grep -rl "rpomapi.tuyetlangsa.com" dist/assets && echo "OK: prod URL present"
echo "--- expect NO match (localhost absent) ---"
if grep -rq "localhost:5080" dist/assets; then echo "FAIL: localhost leaked into bundle"; else echo "OK: no localhost"; fi
```
Expected: `OK: prod URL present` and `OK: no localhost`. If localhost leaked, STOP — `.env.production` precedence did not apply; do not proceed.

- [ ] **Step 3: Confirm the SPA entry exists**

Run:
```bash
test -f dist/index.html && echo "OK: index.html present"
```
Expected: `OK: index.html present`

---

## Task 7: Merge the branch to `main`

**Files:** none (integration)

The Cloudflare wizard (Task 8) builds the `main` branch, so all four files must be on `main` before the first deploy.

- [ ] **Step 1: Push the branch**

Run:
```bash
git push -u origin feature/cloudflare-workers-cicd
```
Expected: branch pushed.

- [ ] **Step 2: Open a PR into `main` and merge it**

Run:
```bash
gh pr create --base main --head feature/cloudflare-workers-cicd \
  --title "CI/CD: Cloudflare Workers static-assets deploy" \
  --body "Adds wrangler.jsonc, .env.production, .node-version. See CapstoneProject spec 2026-07-18-frontend-cicd-workers-design.md."
gh pr merge --merge --delete-branch
```
Expected: PR merged into `main`. (If the team prefers reviewing in the GitHub UI, merge there instead — the requirement is only that the four files land on `main`.)

- [ ] **Step 3: Confirm the files are on `main`**

Run:
```bash
git checkout main && git pull --ff-only origin main
ls wrangler.jsonc .env.production .node-version
```
Expected: all three listed, no error.

---

## Task 8: Configure the Workers project and first deploy (Cloudflare dashboard)

**Files:** none (manual, Cloudflare dashboard)

This is manual because it is one-time account setup. Prerequisite: the Cloudflare GitHub app has access to `Thinhhaaus/Operations-Management-System-FE` (verified — the repo appears in the wizard).

- [ ] **Step 1: On the "Set up your application" wizard, set the fields**

- Repository: `Thinhhaaus/Operations-Management-System-FE`
- **Project name:** `operations-management-system-fe` (rename the prefilled value; it MUST equal the `name` in `wrangler.jsonc`)
- **Build command:** `npm run build`
- **Deploy command:** `npx wrangler deploy` (leave the default)
- **Builds for non-production branches:** checked (preview builds for feature branches)

- [ ] **Step 2: Confirm the production branch is `main`**

Under Advanced settings (or the project's Builds settings after creation), verify the production branch is `main`.

- [ ] **Step 3: Click Deploy and watch the build**

Expected: the build log shows `npm install`, `npm run build` (with `tsc -b && vite build`), then `wrangler deploy` uploading assets. The build finishes green and the Worker gets a `*.workers.dev` URL.

- [ ] **Step 4: Smoke-test the workers.dev URL**

Run (replace `<subdomain>` with the assigned URL):
```bash
curl -sS -o /dev/null -w "%{http_code}\n" https://<subdomain>.workers.dev/
```
Expected: `200`

---

## Task 9: Attach the custom domain

**Files:** none (manual, Cloudflare dashboard)

- [ ] **Step 1: Add the custom domain**

In the Worker → Settings → Domains & Routes → Add → Custom domain → enter `operation.tuyetlangsa.com`. Because the domain is already on Cloudflare, DNS and TLS are provisioned automatically.

- [ ] **Step 2: Wait for the certificate, then verify**

Run:
```bash
for i in $(seq 1 20); do
  code=$(curl -sS -m 10 -o /dev/null -w "%{http_code}" https://operation.tuyetlangsa.com/ || echo 000)
  echo "attempt $i: $code"; [ "$code" = "200" ] && break; sleep 15
done
```
Expected: reaches `200` (TLS issuance can take a minute or two).

---

## Task 10: End-to-end verification

**Files:** none (verification)

- [ ] **Step 1: Deep-link refresh (SPA fallback)**

Run:
```bash
curl -sS -o /dev/null -w "%{http_code}\n" https://operation.tuyetlangsa.com/kitchen
```
Expected: `200` (not 404) — proves `not_found_handling` serves the SPA on a deep link.

- [ ] **Step 2: Browser login end-to-end**

In a browser, open `https://operation.tuyetlangsa.com`, log in with a demo account, and confirm data loads. This exercises the full path: SPA → `https://rpomapi.tuyetlangsa.com` → CORS allowed. Check the Network tab shows requests to `rpomapi.tuyetlangsa.com` returning 200 with no CORS error in the console.

Expected: login succeeds, no CORS error.

---

## Task 11: Verify the CI/CD loop (auto-deploy on push)

**Files:** none (verification of the actual continuous-deployment behavior)

The first deploy was triggered from the wizard. This task proves a plain `git push` to `main` redeploys automatically.

- [ ] **Step 1: Make a trivial visible change on a branch and merge to main**

Run:
```bash
cd ~/CapstoneProject/Operations-Management-System-FE
git checkout main && git pull --ff-only origin main
git checkout -b chore/cicd-smoke
# Bump a harmless marker, e.g. add a comment line to index.html's <title> or a version file.
printf "deployed: %s\n" "$(date -u +%FT%TZ)" > public/DEPLOY_MARKER.txt
git add public/DEPLOY_MARKER.txt
git commit -m "chore: cicd smoke marker"
git push -u origin chore/cicd-smoke
gh pr create --base main --head chore/cicd-smoke --title "chore: cicd smoke" --body "verify auto-deploy"
gh pr merge --merge --delete-branch
```

- [ ] **Step 2: Confirm Cloudflare auto-builds and the marker is live**

In the Cloudflare dashboard, confirm a new build started on the merge to `main`. Then:
```bash
for i in $(seq 1 20); do
  code=$(curl -sS -m 10 -o /dev/null -w "%{http_code}" https://operation.tuyetlangsa.com/DEPLOY_MARKER.txt || echo 000)
  echo "attempt $i: $code"; [ "$code" = "200" ] && curl -sS https://operation.tuyetlangsa.com/DEPLOY_MARKER.txt && break; sleep 15
done
```
Expected: the marker file is served (HTTP 200) — proving push-to-main auto-deploys.

- [ ] **Step 3: Remove the marker**

Run:
```bash
git checkout main && git pull --ff-only origin main
git checkout -b chore/cicd-smoke-cleanup
git rm public/DEPLOY_MARKER.txt
git commit -m "chore: remove cicd smoke marker"
git push -u origin chore/cicd-smoke-cleanup
gh pr create --base main --head chore/cicd-smoke-cleanup --title "chore: remove cicd smoke marker" --body "cleanup"
gh pr merge --merge --delete-branch
```
Expected: cleanup deployed; `curl https://operation.tuyetlangsa.com/DEPLOY_MARKER.txt` eventually returns 404.

---

## Done criteria

- Pushing to `main` triggers a Cloudflare build that runs `npm run build` and deploys `dist/` (Task 11).
- `https://operation.tuyetlangsa.com/` returns 200; deep links return 200 (Tasks 9–10).
- The served bundle calls `https://rpomapi.tuyetlangsa.com` and login works with no CORS error (Task 10).
- A type error in the FE fails the build and preserves the previous deployment (compile gate — inherent in `npm run build`, spec §6.1).
