# Operations Web — Authorization Integration Guide (for the Frontend Developer)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-21
**Audience:** Frontend developer of `Operations-Management-System-FE` (React 19 + react-router-dom v7 + zustand).
**Goal:** Implement the two-layer authorization concept on the Operations web (Cashier / Order / Kitchen modules) so users only see/enter the modules+pages they're allowed into, and only see the action buttons they're permitted to use.

**Backend status:** All endpoints below are **built and live** (see `Rpom-backend`). This guide is FE-only.

**Related backend specs (background, optional reading):**
- `2026-06-20-module-page-ui-authorization-design.md` (the page-access layer; §7 is the original terse FE contract this guide expands).
- `2026-06-20-account-management-authorization-admin-design.md` (the NextERP admin screen that grants these — already built).

---

## 1. The Mental Model — two independent layers

There are **two separate authorization layers**. Do not conflate them.

| Layer | Question it answers | Granularity | Where enforced | FE source |
|---|---|---|---|---|
| **Page access** (navigation) | "Can this user **open** this screen?" | Module → Page | **FE route guard only** (server does NOT block data APIs on page access) | `GET /api/access/my-menu` |
| **Permission** (action) | "Can this user **do** this action on the screen?" | Flat permission code (`ticket:open`, `payment:cash`, …) | **Server** (every API call is `RequireAuthorization`) **and** FE (hide/disable buttons) | `permissions[]` from `GET /api/auth/me` |

**Why two layers?**
- Page access = a *navigation/menu* convenience. It decides which modules appear on the module-selection screen and which routes a user may enter. It is **not** a security boundary — the server doesn't check it.
- Permission = the *real* security gate. Even if a user somehow reaches a screen, every data/action API is still protected server-side by a permission. The FE additionally hides/disables buttons the user lacks, so they never attempt a 403.

**Rule of thumb:** route guard → page access; button visibility/enabled → permission.

```
login ──> /api/auth/login (token)
      └─> /api/auth/me        ──> permissions[]              (ACTION layer — already wired)
      └─> /api/access/my-menu ──> accessible modules+pages   (NAVIGATION layer — TO BUILD)

navigate to /so-do-ban ──> guard: is its pageCode in accessiblePages? ──> yes: render / no: /403
render "Thanh toán" button ──> can('payment:cash') ? show : hide
```

---

## 2. What already exists in Operations FE (do not rebuild)

Grounded in the current repo:

- **`src/store/authStore.ts`** — zustand store, persisted. On `login()` it already calls `authService.getMe()` and stores `user.permissions: string[]`. ✅ The **action layer is already loaded.**
- **`src/components/ProtectedRoute/ProtectedRoute.tsx`** — gates routes on `isAuthenticated` only (redirects to module-selection if no token). ✅ Keep as-is; the page-access guard sits *inside* it.
- **`src/components/PermissionRoute/`** — **empty folder** (placeholder). This is where a guard belongs.
- **`src/config/router.tsx`** — `createBrowserRouter([...])`, routes wrapped in `<ProtectedRoute>`. Routes: `MODULE_SELECTION`, `LOGIN`, `TABLE_MAP` (+ `goi-mon` child), `KITCHEN`, `CLOCK_IN`.
- **`src/constants/routes.ts`** — `ROUTES` map.
- **`src/services/api.ts`** — `api.get/post/put<T>(url, options?)` → `Promise<BaseResponse<T>>`; `BaseResponse` has `isSuccess`, `data`, error fields. Query params via `options.params`.
- **`src/services/syncVersionService.ts`** — version polling. `SyncScope = 'FLOOR_PLAN' | 'MENU' | 'PRICING' | 'KITCHEN'` and `registerSyncReloader(scope, fn)` / `syncFromVersions(scopes)`. ⚠️ **`ACCESS` is not yet in `SyncScope`** — you'll add it.
- **`src/types/login.types.ts`** — `MeResponse { …, permissions: string[] }`.

**Missing (what this guide adds):** the page-access (navigation) layer end-to-end.

---

## 3. API contract you consume

All return the repo's `BaseResponse<T>` (`{ isSuccess, data, … }`). All require the bearer token (already attached by `api`).

### 3.1 `GET /api/access/my-menu` — accessible navigation tree (NEW integration)
Returns only the modules/pages the **current** account may access (modules with ≥1 granted page; only granted pages listed).
```jsonc
{
  "modules": [
    {
      "code": "cashier", "name": "Cashier", "displayOrder": 20,
      "pages": [
        { "code": "cashier.floor_plan", "name": "Sơ đồ bàn", "displayOrder": 1 },
        { "code": "cashier.tickets",    "name": "Danh sách phiếu", "displayOrder": 2 }
      ]
    }
  ]
}
```
Auth: any authenticated staff (no special permission).

### 3.2 `GET /api/auth/me` — profile + permissions (ALREADY wired)
```jsonc
{ "staffAccountId": 5, "username": "...", "fullName": "...", "roleCode": "CASHIER",
  "permissions": ["ticket:open", "payment:cash", "order:add_items", ...] }
```

### 3.3 `GET /api/sync/versions?scopes=ACCESS,...` — change polling (EXTEND)
The app already polls this for `FLOOR_PLAN/MENU/PRICING/KITCHEN`. Add `ACCESS`; when its version changes, refetch `my-menu` **and** `me` (an admin may have changed this user's grants live).

---

## 4. The full Operations module/page catalog

The Operations web hosts **three modules** (NextERP module is a different app). Source of truth = backend `Pages.cs`. These are the page codes you map your routes to:

| Module (`code`) | Page codes |
|---|---|
| `cashier` | `cashier.floor_plan`, `cashier.tickets`, `cashier.payment`, `cashier.cash_drawer` |
| `order` | `order.floor_plan`, `order.tickets`, `order.menu` |
| `kitchen` | `kitchen.kds`, `kitchen.stations`, `kitchen.ingredients` |

> **You own the `pageCode → route` mapping.** Pages map 1:1 to *screens*, not to the backend's coarse routes. If your real screen list differs from the catalog, the catalog is adjustable (add a const + seed row on the backend — no migration). Coordinate the final list with the backend dev; the codes above are the current catalog.

**Representative mapping to the current routes** (adjust to your real screens):

| Route (`ROUTES`) | Suggested `pageCode` |
|---|---|
| `/so-do-ban` (TABLE_MAP) | `cashier.floor_plan` (or `order.floor_plan` depending on the module the session entered) |
| `/so-do-ban/goi-mon` (MENU_ORDER) | `order.menu` |
| `/kitchen` (KITCHEN) | `kitchen.kds` |
| `/vao-ca` (CLOCK_IN) | `cashier.cash_drawer` |
| `/chon-phan-he`, `/login` | *(no pageCode — public/auth-only)* |

Because one physical route (e.g. `/so-do-ban`) is reused by both Cashier and Order personas, prefer attaching the pageCode that matches the **module the user selected** at `/chon-phan-he`. If that's awkward, attach the most-permissive page for the route and rely on module-level filtering at the selection screen (see §6.3).

---

## 5. Implementation steps

### 5.1 Types — `src/types/access.types.ts`
```typescript
export interface MyMenuPage { code: string; name: string; displayOrder: number }
export interface MyMenuModule { code: string; name: string; displayOrder: number; pages: MyMenuPage[] }
export interface MyMenuResponse { modules: MyMenuModule[] }
```

### 5.2 Service — `src/services/accessService.ts`
```typescript
import { api } from './api'
import type { BaseResponse } from './httpTypes'
import type { MyMenuResponse } from '@/types/access.types'

export function getMyMenu(): Promise<BaseResponse<MyMenuResponse>> {
  return api.get<MyMenuResponse>('/api/access/my-menu')
}
```

### 5.3 Extend `authStore` — load page access at login, store as Sets
In `src/store/authStore.ts`, after the existing `getMe()` call inside `login()`:
```typescript
// ...after permissions are fetched from getMe()...
let accessiblePages = new Set<string>()
let accessibleModules = new Set<string>()
const menuRes = await accessService.getMyMenu()
if (menuRes.isSuccess && menuRes.data) {
  for (const m of menuRes.data.modules) {
    accessibleModules.add(m.code)
    for (const p of m.pages) accessiblePages.add(p.code)
  }
}
```
Add to the store state + the `set(...)` on success:
```typescript
// state shape additions
accessibleModules: string[]   // persisted as array; expose as Set via selector
accessiblePages: string[]
// on success:
set({ token, user, isLoading: false,
      accessibleModules: [...accessibleModules],
      accessiblePages: [...accessiblePages] })
// logout(): also clear accessibleModules: [], accessiblePages: []
```
> Store arrays (zustand `persist` can't serialize `Set`). Convert to `Set` in selectors/hooks where you need O(1) lookups.

Add a refresh action (used by polling, §5.7):
```typescript
refreshAccess: async () => {
  const [meRes, menuRes] = await Promise.all([authService.getMe(), accessService.getMyMenu()])
  // rebuild permissions (from meRes) + accessibleModules/Pages (from menuRes); set(...)
}
```

### 5.4 Hooks — `src/hooks/useAccess.ts`
```typescript
import { useAuthStore } from '@/store/authStore'

export function useCan() {
  const perms = useAuthStore((s) => s.user?.permissions ?? [])
  const set = new Set(perms)
  return (code: string) => set.has(code)
}

export function useAccessiblePages() {
  return new Set(useAuthStore((s) => s.accessiblePages))
}
export function useAccessibleModules() {
  return new Set(useAuthStore((s) => s.accessibleModules))
}
```

### 5.5 Route guard — fill `src/components/PermissionRoute/`
react-router-dom v7 attaches arbitrary route metadata via the route object's **`handle`** property, read with **`useMatches()`**. Declare `handle: { pageCode }` on guarded routes and check the deepest match.

`src/components/PermissionRoute/PageAccessRoute.tsx`:
```tsx
import type { ReactNode } from 'react'
import { Navigate, useMatches } from 'react-router-dom'
import { ROUTES } from '@/constants/routes'
import { useAccessiblePages } from '@/hooks/useAccess'

type Handle = { pageCode?: string }

export function PageAccessRoute({ children }: { children: ReactNode }) {
  const matches = useMatches()
  const pages = useAccessiblePages()

  // deepest matched route that declares a pageCode
  const required = [...matches].reverse()
    .map((m) => (m.handle as Handle | undefined)?.pageCode)
    .find(Boolean)

  // No pageCode on the route → treat as auth-only (already inside <ProtectedRoute>)
  if (!required) return children
  if (!pages.has(required)) return <Navigate to={ROUTES.FORBIDDEN} replace />

  return children
}
```

### 5.6 Wire routes — `src/config/router.tsx` + `routes.ts`
Add a `FORBIDDEN: '/403'` to `ROUTES`, a `ForbiddenPage`, and attach `handle.pageCode` + wrap layouts with `PageAccessRoute` (inside `ProtectedRoute`):
```tsx
{
  path: ROUTES.TABLE_MAP,
  handle: { pageCode: 'cashier.floor_plan' },          // ← page access for this screen
  element: (
    <ProtectedRoute>
      <PageAccessRoute>
        <SharedTableLayout />
      </PageAccessRoute>
    </ProtectedRoute>
  ),
  children: [
    { index: true, element: <TableMapPage /> },
    { path: 'goi-mon', handle: { pageCode: 'order.menu' }, element: <MenuOrderPage /> },
  ],
},
// ROUTES.KITCHEN → handle: { pageCode: 'kitchen.kds' }
// ROUTES.CLOCK_IN → handle: { pageCode: 'cashier.cash_drawer' }
// add: { path: ROUTES.FORBIDDEN, element: <ForbiddenPage /> }
```
`ForbiddenPage`: a simple "Bạn không có quyền truy cập trang này" screen with a back button to `/chon-phan-he`.

### 5.7 Invalidation — add `ACCESS` to the version poll
In `src/services/syncVersionService.ts`:
```typescript
export type SyncScope = 'FLOOR_PLAN' | 'MENU' | 'PRICING' | 'KITCHEN' | 'ACCESS'
```
Wherever the app polls (`syncFromVersions([...])`), include `'ACCESS'`, and register a reloader that calls the store's `refreshAccess()`:
```typescript
registerSyncReloader('ACCESS', () => useAuthStore.getState().refreshAccess())
```
Effect: when an admin changes this account's grants in NextERP, the next poll detects the `ACCESS` bump and the user's menu/permissions refresh without re-login.

### 5.8 Gate action buttons by permission
Use `useCan()` to hide/disable buttons (server still enforces — this is UX, not security):
```tsx
const can = useCan()
{can('payment:cash') && <button onClick={pay}>Thanh toán tiền mặt</button>}
```
Optionally a `<Can permission="payment:cash">…</Can>` wrapper component for readability.

---

## 6. Module-selection screen (`/chon-phan-he`)

This is where the page-access layer is most visible to users.

### 6.1 Filter modules by access
After login, the selection screen lists Cashier / Order / Kitchen. Show only modules in `accessibleModules` (Set from §5.4). A user granted only `kitchen.*` pages sees only the Kitchen module.

### 6.2 Empty access
If `accessibleModules` is empty (account has no page grants yet), show a clear message ("Tài khoản chưa được cấp quyền truy cập module nào — liên hệ quản lý") rather than an empty screen.

### 6.3 Persona-shared routes
`/so-do-ban` is used by both Cashier and Order. When the user picks a module at `/chon-phan-he`, remember the chosen module (e.g. in a small store slice) and attach the matching pageCode dynamically, OR keep the static `handle.pageCode` and just ensure both `cashier.floor_plan` and `order.floor_plan` map sensibly. Simplest v1: static pageCode per route + module filtering at the selection screen (most users only have one persona's pages anyway).

---

## 7. Edge cases & rules

- **Deep-link to a forbidden route** (user types `/kitchen` but lacks `kitchen.kds`): `PageAccessRoute` redirects to `/403`. Works because the guard runs on every navigation, not just menu clicks.
- **Token expiry / 401 from any API**: existing `api`/`authStore` handling applies; on logout, clear `accessibleModules`/`accessiblePages` too (§5.3).
- **Page access is NOT security**: never rely on hiding a route to protect data. The server's permission checks are the real gate. If you forget to hide a button, the API still returns 403.
- **Don't call `my-menu` on every navigation** — fetch once at login, refresh only on `ACCESS` version change (§5.7) or manual refresh. The guard reads from the store (synchronous Set lookup).
- **`pageCode` is owned by the FE router** — the backend stores only the code string; it never sees your URLs.

---

## 8. Checklist for the FE dev

- [ ] `types/access.types.ts` + `services/accessService.ts` (`getMyMenu`).
- [ ] `authStore`: fetch `my-menu` at login; store `accessibleModules`/`accessiblePages` (arrays); clear on logout; add `refreshAccess()`.
- [ ] `hooks/useAccess.ts`: `useCan`, `useAccessiblePages`, `useAccessibleModules`.
- [ ] `PageAccessRoute` in `components/PermissionRoute/`; `ForbiddenPage`; `ROUTES.FORBIDDEN`.
- [ ] `router.tsx`: `handle.pageCode` on guarded routes + wrap layouts with `PageAccessRoute`.
- [ ] `syncVersionService`: add `'ACCESS'` scope + register `refreshAccess` reloader; include `ACCESS` in poll.
- [ ] Module-selection screen filters by `accessibleModules`; empty-state message.
- [ ] Replace ad-hoc button rendering with `useCan()` gating on action buttons.
- [ ] Manual test: a Cashier-only account sees only Cashier module, cannot deep-link `/kitchen`, sees only permitted buttons; an admin grant change in NextERP refreshes within one poll cycle.
```
