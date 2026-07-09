# Authorization — Reconciliation Decision (canonical, supersedes conflicting parts of the two FE specs)

> **Status:** 📌 Decision record — still-relevant architectural decision (2026-07-03).

**Date:** 2026-06-21
**Status:** Decided & partially executed (backend NextERP pages refined + reseeded).
**Audience:** Backend (`Rpom-backend`), NextERP FE, Operations FE.

This note resolves the divergence between the two FE-authored specs and the **already-built** backend. Where this note conflicts with either FE file, **this note wins**.

Reconciled files:
- `Operations-Management-System-FE/docs/operations-management-module-page-spec.md` (Operations FE) — *partially superseded* (see §4).
- `docs/superpowers/specs/2026-06-21-nexterp-module-page-catalog.md` (NextERP) — *adopted* (see §3).
- Backbone specs (unchanged, authoritative): `2026-06-20-module-page-ui-authorization-design.md`, `2026-06-20-account-management-authorization-admin-design.md`, `2026-06-21-operations-fe-authorization-integration-guide.md`.

---

## 1. Canonical model (DECIDED — do not change)

The backend is already built, tested (31 access integration tests green), and seeded. We **keep it**:

- **Two layers, separate:**
  - **Page access** = "can the user *open* this screen?" → gates **navigation** (FE route guard / menu). Source: `GET /api/access/my-menu`. **Not** server-enforced on data APIs.
  - **Permission** = "can the user *do* this action?" → gates **API calls + buttons**. Source: `permissions[]` from `GET /api/auth/me`. **Server-enforced** on every endpoint.
- **Schema (fixed):** tables `modules`, `pages`, `staff_account_page_access`; permissions in the existing flat `permissions` + `staff_account_permissions`. Postgres + EF Core (snake_case).
- **A `Page` belongs to exactly one `Module`** (FK `ModuleId`). One page = one *navigable screen*.

### Explicitly REJECTED (from the Operations FE file)
These were proposed but do **not** match the built model and are **not** adopted:
- ❌ `module_pages` many-to-many junction. (A page belongs to one module.)
- ❌ `page_type` = ROUTE / VIEW / FEATURE. (A page is always a navigable screen.)
- ❌ `parent_id` page hierarchy, `route_path`, `route_query`, `icon` columns on `pages`.
- ❌ `entry_route` / `requires_counter` / `requires_kitchen` columns on `modules`.
- ❌ Permissions bound to a `page_id`. (Permissions are standalone flat codes.)
- ❌ SQL-Server seed scripts. (Backend is Postgres; seeding is via `AccessSeeder` in code.)

**Why:** the two-layer design intentionally separates *navigation* (page) from *action* (permission). Modeling actions/tabs as "pages" with a richer schema is a large rewrite (new entity columns, M:N, migrations, 9 handlers) for no benefit in a single-tenant capstone. FEATURE/VIEW entries from the Operations file map onto **permissions** (actions) or are **not gated at the page level** (tabs/overlays inside a screen).

---

## 2. Canonical module codes (DECIDED)

Lowercase, as already seeded and as NextERP uses:

| Code | Name | Web |
|---|---|---|
| `nexterp` | NextERP — Quản trị | NextERP admin |
| `cashier` | Cashier | Operations |
| `order` | Order | Operations |
| `kitchen` | Kitchen | Operations |

➡️ **Operations FE must change** `NEXT_CASHIER` / `NEXT_ORDER` / `NEXT_KITCHEN` → `cashier` / `order` / `kitchen` in its constants and storage (`oms_selected_module`, etc.). Backend does not change.

---

## 3. NextERP pages — ADOPTED & EXECUTED ✅

The NextERP catalog file matched the real desktop windows (`NextERP/data/subsystems.ts`, verified). It is adopted. **Backend already executed** this on `feature/cashier-pricing` (commit `refactor(access): refine NextERP pages to 17 real windows`):

- `Pages.cs`, `AccessSeeder.SeedPagesAsync`, `RolePageDefaults` updated.
- Old coarse pages **removed** (`nexterp.dashboard`, `.categories`, `.menu`, `.price_tables`, `.areas_tables`, `.inventory`, `.roles_permissions`) and old `nexterp.config`/`nexterp.reports` demoted to future (not seeded).
- Local dev DB cleaned + reseeded. **Verified: 17 NextERP pages, 27 total, Owner has all 27 grants.**

**Seeded NextERP pages (17):**
`nexterp.counters`, `nexterp.areas`, `nexterp.area_menu_category`, `nexterp.tables`,
`nexterp.items`, `nexterp.uom`, `nexterp.uom_conversion`, `nexterp.choice_categories`, `nexterp.set_menu`, `nexterp.kitchen_stations`,
`nexterp.stock`, `nexterp.stock_movement`,
`nexterp.pricing`, `nexterp.discount_policies`,
`nexterp.staff_accounts`, `nexterp.shifts`, `nexterp.cancellation_reasons`.

**Declared-but-not-seeded (future, 6):** `nexterp.floor_plan`, `nexterp.service_charge`, `nexterp.schedule`, `nexterp.config`, `nexterp.reports`, `nexterp.ai` — uncomment the seed row when the window ships.

**NextERP FE action:** implement `constants/pageAccess.ts` + Start-Menu guard per §10 of the NextERP catalog file (the `SUBSYSTEM_PAGE_CODE` map there matches these codes exactly).

---

## 4. Operations pages — keep built set; FEATURE/VIEW → permissions

The Operations web has **4 real navigable routes**, already covered by the seeded pages. No schema change, no new page model.

| Real route | Seeded page code(s) used |
|---|---|
| `/vao-ca` (mở/đóng ca) | `cashier.cash_drawer` |
| `/so-do-ban` (sơ đồ bàn + panel phiếu) | `cashier.floor_plan` / `order.floor_plan` (+ `cashier.tickets` / `order.tickets` as the bill panel) |
| `/so-do-ban/goi-mon` (gọi món) | `order.menu` (Order) — Cashier reaches it from its floor-plan flow |
| `/kitchen` (KDS) | `kitchen.kds` (+ `kitchen.stations`, `kitchen.ingredients` if those are separate screens) |

**Seeded Operations pages (unchanged, 10):** `cashier.floor_plan`, `cashier.tickets`, `cashier.payment`, `cashier.cash_drawer`; `order.floor_plan`, `order.tickets`, `order.menu`; `kitchen.kds`, `kitchen.stations`, `kitchen.ingredients`.

> If the Operations FE finds a real *navigable screen* not covered (or a seeded page with no screen), adjust the catalog on the backend (`Pages.cs` + seeder, add/remove a const + row, no migration) — coordinate with backend. Tabs/overlays (Tab Phiếu, payment overlay) are **not** separate pages.

### 4.1 Operations "FEATURE" entries → permissions (alias map)

The Operations file's FEATURE actions are **permissions**, not pages. Most already exist in the backend `Permissions.cs`. FE must use the **existing backend codes** (left column = what the Operations file proposed; right = canonical backend permission):

| Operations file proposed | Canonical backend permission | Status |
|---|---|---|
| `ticket:open` | `ticket:open` | exists |
| `ticket:transfer` | `ticket:transfer` | exists |
| `ticket:merge` | `ticket:merge` | exists |
| `ticket:split` | `ticket:split` | exists |
| `ticket:cancel` | `ticket:cancel` | exists |
| `order_item:cancel` | `order_item:cancel_pending` | use existing |
| `order_item:mark_done` | `order_item:mark_done` | exists |
| `order_item:refund_line` | `order_item:refund_line` | exists |
| `cart:add` | `order:add_items` | use existing |
| `cart:edit` / `cart:delete` / `cart:note` / `cart:set_menu` | `order:add_items` | covered by add_items (cart edit is same screen capability) |
| `cart:send` | `order:send_kitchen` | use existing |
| `payment:cash` | `payment:cash` | exists |
| `payment:qr` | `payment:qr` | exists |
| `payment:cancel` | `payment:cancel_pending` | use existing |
| `shift:open` / `shift:close` | `cash_drawer:open` / `cash_drawer:close` | use existing |
| `kitchen:start_cook` | `order_item:start_cooking` | use existing |
| `kitchen:mark_ready` | `order_item:mark_ready` | use existing |
| `kitchen:menu_lock` | `item:toggle_availability` | use existing |

**Genuinely new (only add if the feature needs distinct gating — DEFERRED, confirm before adding):**
- `ticket:cancel_self` — "self-authorize cancel without manager" (the Operations file wants to replace a hardcoded `roleCode` check). If kept, add to `Permissions.cs` + seeder.
- `order_item:remind_kitchen` — "nhắc bếp". Add only if it becomes a real gated action.

➡️ **Operations FE action:** gate buttons with the **canonical** codes above (from `me.permissions`), per `2026-06-21-operations-fe-authorization-integration-guide.md`. Do **not** invent `cart:*` / `shift:*` / `kitchen:*` codes — they won't exist server-side.

---

## 5. `GET /api/auth/me` shape (clarification)

The Operations file proposed `me` returning `modules[]` + `pages[]` + `permissions[]`. **Backend `me` returns only `permissions[]`** (+ profile). Navigation (`modules`/`pages`) comes from the **separate** `GET /api/access/my-menu`. Keep them separate — do not expect `modules`/`pages` on `me`.

---

## 6. What each side does now

**Backend** — ✅ done (NextERP 17-page refine + reseed, committed). Optional later: add `ticket:cancel_self` / `order_item:remind_kitchen` permissions **only if** Operations confirms it needs them.

**NextERP FE** — add `constants/pageAccess.ts` + Start-Menu / desktop-icon guard reading `my-menu`; gate window actions with existing permissions (`master_data:view/manage`, `staff_account:manage`, …). Follow the NextERP catalog file §10.

**Operations FE** —
1. Rename module codes `NEXT_*` → `cashier`/`order`/`kitchen`.
2. Map its 4 routes → the seeded page codes (§4); add `pageCode` route guard + `/403`.
3. Gate buttons with the **canonical permission codes** (§4.1), not its proposed `cart:*`/`shift:*` codes.
4. Follow `2026-06-21-operations-fe-authorization-integration-guide.md` for the route-guard + version-poll wiring (add `ACCESS` to `SyncScope`).

---

## 7. Changelog

| Date | Change |
|---|---|
| 2026-06-21 | Reconciliation decided: keep built two-layer model + lowercase codes; reject Operations file's richer schema; adopt NextERP 17-page catalog (executed on backend); Operations FEATURE→permission alias map. |
