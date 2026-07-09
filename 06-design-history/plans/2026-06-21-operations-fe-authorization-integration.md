# Operations FE — Authorization Integration Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Wire the two-layer authorization model (page access for navigation + permissions for actions) into `Operations-Management-System-FE` so users only see permitted modules/routes and action buttons.

**Architecture:** Fetch `GET /api/access/my-menu` at login alongside existing `GET /api/auth/me`; store `accessibleModules`/`accessiblePages` in zustand. Guard routes with `PageAccessRoute` reading `handle.pageCode` via `useMatches()`. Gate buttons with `useCan()`. Poll `ACCESS` sync scope to refresh grants without re-login.

**Tech Stack:** React 19, react-router-dom v7, zustand (persist), Vite, TypeScript. Repo: `/Users/tuyetlangsa/CapstoneProject/Operations-Management-System-FE`.

**Spec:** `docs/superpowers/specs/2026-06-21-operations-fe-authorization-integration-guide.md`

**Note:** Repo has no test runner — verify with `npm run build`, `npm run lint`, and manual scenarios in §Task 9.

---

## File map (create / modify)

| File | Responsibility |
|---|---|
| `src/types/access.types.ts` | `MyMenuResponse` types |
| `src/constants/pageAccess.ts` | Backend module codes ↔ FE `AppModule`, route → pageCode map |
| `src/services/accessService.ts` | `getMyMenu()` API call |
| `src/store/authStore.ts` | Load/store page access + `refreshAccess()` |
| `src/hooks/useAccess.ts` | `useCan`, `useAccessiblePages`, `useAccessibleModules` |
| `src/components/PermissionRoute/PageAccessRoute.tsx` | Route guard |
| `src/components/PermissionRoute/index.ts` | Barrel export |
| `src/components/Can/Can.tsx` | Optional `<Can permission="…">` wrapper |
| `src/pages/ForbiddenPage/ForbiddenPage.tsx` | 403 screen |
| `src/constants/routes.ts` | Add `FORBIDDEN: '/403'` |
| `src/config/router.tsx` | `handle.pageCode` + wrap layouts |
| `src/services/syncVersionService.ts` | Add `'ACCESS'` scope |
| `src/pages/ModuleSelectionPage/ModuleSelectionPage.tsx` | Filter modules by access |
| `src/pages/FloorMap.tsx`, `OrderDetailTab.tsx`, payment components | Migrate to `useCan()` |

---

### Task 1: Types + access service

**Files:**
- Create: `Operations-Management-System-FE/src/types/access.types.ts`
- Create: `Operations-Management-System-FE/src/services/accessService.ts`
- Modify: `Operations-Management-System-FE/src/types/index.ts` (re-export)
- Modify: `Operations-Management-System-FE/src/services/index.ts` (re-export)

- [ ] **Step 1: Create access types**

```typescript
// src/types/access.types.ts
export interface MyMenuPage {
  code: string
  name: string
  displayOrder: number
}

export interface MyMenuModule {
  code: string
  name: string
  displayOrder: number
  pages: MyMenuPage[]
}

export interface MyMenuResponse {
  modules: MyMenuModule[]
}
```

- [ ] **Step 2: Create access service**

```typescript
// src/services/accessService.ts
import { api } from './api'
import type { BaseResponse } from './httpTypes'
import type { MyMenuResponse } from '@/types/access.types'

export function getMyMenu(): Promise<BaseResponse<MyMenuResponse>> {
  return api.get<MyMenuResponse>('/api/access/my-menu')
}
```

- [ ] **Step 3: Re-export from barrels**

Add to `src/types/index.ts`:
```typescript
export type { MyMenuPage, MyMenuModule, MyMenuResponse } from './access.types'
```

Add to `src/services/index.ts`:
```typescript
export { getMyMenu } from './accessService'
```

- [ ] **Step 4: Verify types compile**

Run (from `Operations-Management-System-FE/`):
```bash
npm run build
```
Expected: PASS (no TS errors)

- [ ] **Step 5: Commit**

```bash
git add src/types/access.types.ts src/services/accessService.ts src/types/index.ts src/services/index.ts
git commit -m "feat(auth): add my-menu types and access service"
```

---

### Task 2: Module / page code mapping constants

**Files:**
- Create: `Operations-Management-System-FE/src/constants/pageAccess.ts`

**Context:** Backend module codes are `cashier` | `order` | `kitchen`. FE `AppModule` values are `NEXT_CASHIER` | `NEXT_ORDER` | `NEXT_KITCHEN` (`src/constants/modules.ts`). Map explicitly — do not assume they match.

- [ ] **Step 1: Create mapping file**

```typescript
// src/constants/pageAccess.ts
import { APP_MODULES, type AppModule } from './modules'
import { ROUTES } from './routes'

/** Backend module code (from GET /api/access/my-menu) → FE AppModule id */
export const BACKEND_MODULE_TO_APP: Record<string, AppModule> = {
  cashier: APP_MODULES.CASHIER,
  order: APP_MODULES.ORDER,
  kitchen: APP_MODULES.KITCHEN,
}

export const APP_MODULE_TO_BACKEND: Record<AppModule, string> = {
  [APP_MODULES.CASHIER]: 'cashier',
  [APP_MODULES.ORDER]: 'order',
  [APP_MODULES.KITCHEN]: 'kitchen',
}

/** Page codes accepted for shared routes (user needs ANY one). */
export const TABLE_MAP_PAGE_CODES = ['cashier.floor_plan', 'order.floor_plan'] as const

export const ROUTE_PAGE_CODES: Partial<Record<string, string | readonly string[]>> = {
  [ROUTES.TABLE_MAP]: TABLE_MAP_PAGE_CODES,
  [ROUTES.MENU_ORDER]: 'order.menu',
  [ROUTES.KITCHEN]: 'kitchen.kds',
  [ROUTES.CLOCK_IN]: 'cashier.cash_drawer',
}

export function pageCodesForRoute(pathname: string): string[] {
  // Exact match first
  const direct = ROUTE_PAGE_CODES[pathname]
  if (direct) return typeof direct === 'string' ? [direct] : [...direct]
  // Child routes: /so-do-ban/goi-mon
  if (pathname.startsWith(`${ROUTES.TABLE_MAP}/goi-mon`)) return ['order.menu']
  return []
}
```

- [ ] **Step 2: Verify build**

```bash
npm run build
```

- [ ] **Step 3: Commit**

```bash
git add src/constants/pageAccess.ts
git commit -m "feat(auth): add backend module and pageCode route mapping"
```

---

### Task 3: Extend authStore — page access + refreshAccess

**Files:**
- Modify: `Operations-Management-System-FE/src/store/authStore.ts`

- [ ] **Step 1: Add helper to flatten my-menu into Sets**

Add above the store definition:

```typescript
import * as accessService from '@/services/accessService'

function flattenMyMenu(modules: accessService.MyMenuResponse['modules'] | undefined) {
  const accessibleModules: string[] = []
  const accessiblePages: string[] = []
  if (!modules) return { accessibleModules, accessiblePages }
  for (const m of modules) {
    accessibleModules.push(m.code)
    for (const p of m.pages) accessiblePages.push(p.code)
  }
  return { accessibleModules, accessiblePages }
}
```

(Import `MyMenuResponse` from `@/types/access.types` instead if you prefer not to infer from service.)

- [ ] **Step 2: Extend AuthState type**

```typescript
type AuthState = {
  user: AuthUser | null
  token: string | null
  accessibleModules: string[]
  accessiblePages: string[]
  isLoading: boolean
  error: string | null
  login: (credentials: LoginRequest) => Promise<void>
  logout: () => void
  refreshAccess: () => Promise<void>
  clearError: () => void
}
```

- [ ] **Step 3: Add initial state + persist partialize**

```typescript
accessibleModules: [],
accessiblePages: [],
```

Update `partialize`:
```typescript
partialize: (state) => ({
  user: state.user,
  token: state.token,
  accessibleModules: state.accessibleModules,
  accessiblePages: state.accessiblePages,
}),
```

- [ ] **Step 4: Fetch my-menu in login() after getMe()**

After permissions are loaded from `getMe()`:

```typescript
const menuRes = await accessService.getMyMenu()
const { accessibleModules, accessiblePages } = menuRes.isSuccess && menuRes.data
  ? flattenMyMenu(menuRes.data.modules)
  : { accessibleModules: [], accessiblePages: [] }
```

Update `set()` on success:
```typescript
set({ token, user, isLoading: false, accessibleModules, accessiblePages })
```

- [ ] **Step 5: Clear on logout**

```typescript
logout: () => {
  localStorage.removeItem(STORAGE_KEYS.AUTH_TOKEN)
  set({
    user: null,
    token: null,
    accessibleModules: [],
    accessiblePages: [],
    isLoading: false,
    error: null,
  })
},
```

- [ ] **Step 6: Add refreshAccess action**

```typescript
refreshAccess: async () => {
  const token = localStorage.getItem(STORAGE_KEYS.AUTH_TOKEN)
  if (!token) return

  const [meRes, menuRes] = await Promise.all([
    authService.getMe(),
    accessService.getMyMenu(),
  ])

  const current = useAuthStore.getState().user
  if (!current) return

  const permissions = meRes.isSuccess ? meRes.data.permissions : current.permissions
  const { accessibleModules, accessiblePages } = menuRes.isSuccess && menuRes.data
    ? flattenMyMenu(menuRes.data.modules)
    : { accessibleModules: [], accessiblePages: [] }

  set({
    user: { ...current, permissions },
    accessibleModules,
    accessiblePages,
  })
},
```

- [ ] **Step 7: Verify build**

```bash
npm run build
```

- [ ] **Step 8: Commit**

```bash
git add src/store/authStore.ts
git commit -m "feat(auth): load my-menu at login and add refreshAccess"
```

---

### Task 4: useAccess hooks + Can component

**Files:**
- Create: `Operations-Management-System-FE/src/hooks/useAccess.ts`
- Create: `Operations-Management-System-FE/src/components/Can/Can.tsx`
- Create: `Operations-Management-System-FE/src/components/Can/index.ts`
- Modify: `Operations-Management-System-FE/src/hooks/index.ts`

- [ ] **Step 1: Create hooks**

```typescript
// src/hooks/useAccess.ts
import { useMemo } from 'react'
import { useAuthStore } from '@/store/authStore'

export function useCan() {
  const perms = useAuthStore((s) => s.user?.permissions ?? [])
  return useMemo(() => {
    const set = new Set(perms)
    return (code: string) => set.has(code)
  }, [perms])
}

export function useAccessiblePages() {
  const pages = useAuthStore((s) => s.accessiblePages)
  return useMemo(() => new Set(pages), [pages])
}

export function useAccessibleModules() {
  const modules = useAuthStore((s) => s.accessibleModules)
  return useMemo(() => new Set(modules), [modules])
}
```

- [ ] **Step 2: Create Can wrapper**

```tsx
// src/components/Can/Can.tsx
import type { ReactNode } from 'react'
import { useCan } from '@/hooks/useAccess'

type Props = {
  permission: string
  children: ReactNode
  fallback?: ReactNode
}

export function Can({ permission, children, fallback = null }: Props) {
  const can = useCan()
  return can(permission) ? children : fallback
}
```

- [ ] **Step 3: Export from barrels**

`src/hooks/index.ts`: `export { useCan, useAccessiblePages, useAccessibleModules } from './useAccess'`

- [ ] **Step 4: Verify build + commit**

```bash
npm run build
git add src/hooks/useAccess.ts src/hooks/index.ts src/components/Can/
git commit -m "feat(auth): add useCan hooks and Can component"
```

---

### Task 5: PageAccessRoute + ForbiddenPage + routes

**Files:**
- Create: `Operations-Management-System-FE/src/components/PermissionRoute/PageAccessRoute.tsx`
- Create: `Operations-Management-System-FE/src/components/PermissionRoute/index.ts`
- Create: `Operations-Management-System-FE/src/pages/ForbiddenPage/ForbiddenPage.tsx`
- Create: `Operations-Management-System-FE/src/pages/ForbiddenPage/index.ts`
- Modify: `Operations-Management-System-FE/src/constants/routes.ts`
- Modify: `Operations-Management-System-FE/src/config/router.tsx`
- Modify: `Operations-Management-System-FE/src/pages/index.ts`

- [ ] **Step 1: Add FORBIDDEN route**

```typescript
// src/constants/routes.ts
FORBIDDEN: '/403',
```

- [ ] **Step 2: PageAccessRoute**

Uses `handle.pageCode` (string) OR `handle.pageCodes` (string[]) from deepest match; falls back to `pageCodesForRoute(location.pathname)` when handle absent:

```tsx
// src/components/PermissionRoute/PageAccessRoute.tsx
import type { ReactNode } from 'react'
import { Navigate, useLocation, useMatches } from 'react-router-dom'
import { ROUTES } from '@/constants/routes'
import { pageCodesForRoute } from '@/constants/pageAccess'
import { useAccessiblePages } from '@/hooks/useAccess'

type Handle = { pageCode?: string; pageCodes?: string[] }

function requiredPageCodes(matches: ReturnType<typeof useMatches>, pathname: string): string[] {
  const handle = [...matches].reverse()
    .map((m) => m.handle as Handle | undefined)
    .find((h) => h?.pageCode || h?.pageCodes?.length)

  if (handle?.pageCodes?.length) return handle.pageCodes
  if (handle?.pageCode) return [handle.pageCode]
  return pageCodesForRoute(pathname)
}

export function PageAccessRoute({ children }: { children: ReactNode }) {
  const matches = useMatches()
  const location = useLocation()
  const pages = useAccessiblePages()

  const required = requiredPageCodes(matches, location.pathname)
  if (required.length === 0) return children

  const allowed = required.some((code) => pages.has(code))
  if (!allowed) return <Navigate to={ROUTES.FORBIDDEN} replace />

  return children
}
```

- [ ] **Step 3: ForbiddenPage**

```tsx
// src/pages/ForbiddenPage/ForbiddenPage.tsx
import { useNavigate } from 'react-router-dom'
import { AppScreen } from '@/components/AppScreen'
import { ROUTES } from '@/constants/routes'

export function ForbiddenPage() {
  const navigate = useNavigate()
  return (
    <AppScreen className="font-sans">
      <div className="flex min-h-svh flex-col items-center justify-center gap-6 px-6 text-center">
        <h1 className="text-2xl font-extrabold text-slate-800">Không có quyền truy cập</h1>
        <p className="max-w-md text-slate-600">
          Bạn không có quyền truy cập trang này. Liên hệ quản lý nếu bạn cần quyền.
        </p>
        <button
          type="button"
          onClick={() => navigate(ROUTES.MODULE_SELECTION)}
          className="rounded-xl bg-[#142588] px-6 py-3 text-sm font-bold text-white"
        >
          Về chọn phân hệ
        </button>
      </div>
    </AppScreen>
  )
}
```

- [ ] **Step 4: Wire router.tsx**

Wrap each protected layout with `PageAccessRoute` inside `ProtectedRoute`. Add `handle` on routes:

```tsx
import { PageAccessRoute } from '@/components/PermissionRoute'
import { ForbiddenPage } from '@/pages/ForbiddenPage'
import { TABLE_MAP_PAGE_CODES } from '@/constants/pageAccess'

// TABLE_MAP route:
{
  path: ROUTES.TABLE_MAP,
  handle: { pageCodes: TABLE_MAP_PAGE_CODES },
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
// KITCHEN:
{ path: ROUTES.KITCHEN, handle: { pageCode: 'kitchen.kds' }, element: ( ... PageAccessRoute ... ) },
// CLOCK_IN:
{ path: ROUTES.CLOCK_IN, handle: { pageCode: 'cashier.cash_drawer' }, element: ( ... PageAccessRoute ... ) },
// Public 403:
{ path: ROUTES.FORBIDDEN, element: <ForbiddenPage /> },
```

- [ ] **Step 5: Verify build + commit**

```bash
npm run build
git add src/components/PermissionRoute/ src/pages/ForbiddenPage/ src/constants/routes.ts src/config/router.tsx src/pages/index.ts
git commit -m "feat(auth): add PageAccessRoute guard and ForbiddenPage"
```

---

### Task 6: ACCESS sync scope + global poll bootstrap

**Files:**
- Modify: `Operations-Management-System-FE/src/services/syncVersionService.ts`
- Modify: `Operations-Management-System-FE/src/App.tsx`

- [ ] **Step 1: Extend SyncScope**

```typescript
export type SyncScope = 'FLOOR_PLAN' | 'MENU' | 'PRICING' | 'KITCHEN' | 'ACCESS'
```

- [ ] **Step 2: Register ACCESS reloader in App.tsx**

```tsx
import { registerSyncReloader, syncFromVersions, primeSyncVersions } from '@/services/syncVersionService'

const ALL_POLL_SCOPES = ['FLOOR_PLAN', 'MENU', 'PRICING', 'KITCHEN', 'ACCESS'] as const

function SyncBootstrap() {
  const token = useAuthStore((s) => s.token)

  useEffect(() => {
    if (!token) return
    const unregister = registerSyncReloader('ACCESS', () =>
      useAuthStore.getState().refreshAccess(),
    )
    void primeSyncVersions([...ALL_POLL_SCOPES])
    const id = setInterval(() => {
      void syncFromVersions([...ALL_POLL_SCOPES])
    }, 30_000)
    return () => {
      unregister()
      clearInterval(id)
    }
  }, [token])

  return null
}
```

Add `<SyncBootstrap />` next to `<LookupBootstrap />` in `App`.

**Note:** Individual pages already poll subsets — global poll ensures `ACCESS` is always checked. Existing page polls can keep their scopes; duplicate polls for FLOOR_PLAN etc. are acceptable for v1.

- [ ] **Step 3: Verify build + commit**

```bash
npm run build
git add src/services/syncVersionService.ts src/App.tsx
git commit -m "feat(auth): poll ACCESS sync scope and refresh grants"
```

---

### Task 7: Module selection screen — filter by access

**Files:**
- Modify: `Operations-Management-System-FE/src/pages/ModuleSelectionPage/ModuleSelectionPage.tsx`

- [ ] **Step 1: Filter MODULES by accessibleModules**

```tsx
import { BACKEND_MODULE_TO_APP } from '@/constants/pageAccess'
import { useAccessibleModules } from '@/hooks/useAccess'

// Inside component:
const accessibleModules = useAccessibleModules()

// Before login, accessibleModules is empty → show all modules (public screen).
// After a previous session's persist, filter only when user is authenticated:
const { isAuthenticated } = useAuth()
const visibleModules = isAuthenticated
  ? MODULES.filter((m) => {
      const backendCode = Object.entries(BACKEND_MODULE_TO_APP).find(([, app]) => app === m.id)?.[0]
      return backendCode ? accessibleModules.has(backendCode) : false
    })
  : MODULES
```

**Important UX fix:** Module selection currently calls `logout()` on every module pick (line 47). That clears `accessibleModules` before login. **Change flow:**

1. On module select: do NOT call `logout()` — only clear counter/kitchen keys and set `SELECTED_MODULE`.
2. Navigate to `ROUTES.LOGIN`.
3. After login, `authStore` loads fresh `my-menu` for the authenticated user.

Remove `logout()` from `handleSelect`; keep clearing `SELECTED_COUNTER`, `SELECTED_KITCHEN`, `oms_counter_name`.

- [ ] **Step 2: Empty state**

When `isAuthenticated && visibleModules.length === 0`:

```tsx
<p className="mt-6 max-w-lg text-center text-slate-600">
  Tài khoản chưa được cấp quyền truy cập module nào — liên hệ quản lý.
</p>
```

- [ ] **Step 3: Verify manually**

1. Login as user with only `kitchen` module grant → only Bếp card visible.
2. Pick module → login → can open `/kitchen`, deep-link `/so-do-ban` → `/403`.

- [ ] **Step 4: Commit**

```bash
git add src/pages/ModuleSelectionPage/ModuleSelectionPage.tsx
git commit -m "feat(auth): filter module selection by page access"
```

---

### Task 8: Gate action buttons with useCan()

**Files:**
- Modify: `Operations-Management-System-FE/src/pages/FloorMap.tsx`
- Modify: `Operations-Management-System-FE/src/components/OrderDetailTab/OrderDetailTab.tsx`
- Audit + modify payment/action components as needed:
  - `src/components/PaymentActionBar/PaymentActionBar.tsx`
  - `src/components/TicketPaymentPanel/TicketPaymentPanel.tsx`
  - `src/components/CashPaymentScreen/CashPaymentScreen.tsx`
  - `src/components/QrPaymentScreen/QrPaymentScreen.tsx`
  - `src/components/TableActionMenu/TableActionMenu.tsx`
  - `src/components/CashierSessionActions/CashierSessionActions.tsx`

- [ ] **Step 1: Migrate existing ad-hoc checks**

`FloorMap.tsx` — replace:
```typescript
const permissions = useAuthStore((s) => s.user?.permissions ?? []);
const canOpenTicket = permissions.includes("ticket:open");
```
With:
```typescript
const can = useCan()
const canOpenTicket = can('ticket:open')
const canTransfer = can('ticket:transfer')
const canMerge = can('ticket:merge') || can('ticket:transfer')
```

`OrderDetailTab.tsx` — replace inline `permissions?.includes('order_item:refund_line')` with `can('order_item:refund_line')`.

- [ ] **Step 2: Audit payment buttons**

Search for payment/cancel/send actions and wrap with permission codes (align with backend `Permissions.cs`):

| UI action | Permission code (typical) |
|---|---|
| Thanh toán tiền mặt | `payment:cash` |
| Thanh toán QR | `payment:qr` |
| Mở phiếu | `ticket:open` |
| Gửi order | `order:send` |
| Thêm món | `order:add_items` |
| Huỷ phiếu | `ticket:cancel` |
| Đóng phiếu | `ticket:close` |
| Giảm giá | `discount:apply` |

Use `<Can permission="…">` or `can('…') && …` — hide button when false (server still enforces 403).

- [ ] **Step 3: Verify build + lint**

```bash
npm run build && npm run lint
```

- [ ] **Step 4: Commit**

```bash
git add src/pages/FloorMap.tsx src/components/
git commit -m "feat(auth): gate action buttons with useCan permissions"
```

---

### Task 9: Manual test checklist

- [ ] **Cashier-only account**
  - Sees only Thu ngân on module screen (after login flow fix)
  - Can open `/so-do-ban`, `/vao-ca`
  - Deep-link `/kitchen` → `/403`
  - Payment buttons match granted permissions only

- [ ] **Kitchen-only account**
  - Sees only Bếp module
  - Can open `/kitchen`
  - Deep-link `/so-do-ban` → `/403`

- [ ] **Order persona**
  - Can open `/so-do-ban` and `/so-do-ban/goi-mon` when `order.floor_plan` + `order.menu` granted

- [ ] **Live grant change**
  - In NextERP (`WinStaffAccount`), revoke `kitchen.kds` from test user
  - Within ~30s poll, user on `/kitchen` should redirect to `/403` on next navigation (or immediately if you add effect watching accessiblePages)

- [ ] **Logout clears access**
  - After logout, `accessibleModules` and `accessiblePages` empty in store

- [ ] **401 handling**
  - Existing axios 401 → logout still works; access arrays cleared

---

## Spec coverage self-review

| Spec § | Task |
|---|---|
| §3.1 my-menu API | Task 1 |
| §3.2 me permissions (existing) | Task 3 refreshAccess |
| §3.3 ACCESS sync | Task 6 |
| §4 page catalog / mapping | Task 2, 5 |
| §5.1–5.4 types, service, store, hooks | Tasks 1, 3, 4 |
| §5.5 PageAccessRoute | Task 5 |
| §5.6 router wiring | Task 5 |
| §5.7 sync invalidation | Task 6 |
| §5.8 button gating | Task 8 |
| §6 module selection | Task 7 |
| §7 edge cases | Tasks 5, 6, 9 |
| §8 checklist | All tasks |

**Gap addressed beyond spec:** Module selection `logout()` on pick would wipe page access before login — Task 7 removes that anti-pattern.

**Out of scope v1:** Dynamic pageCode per selected module beyond `TABLE_MAP_PAGE_CODES` OR-logic; HttpOnly cookies; automated E2E tests (no test runner in repo).
