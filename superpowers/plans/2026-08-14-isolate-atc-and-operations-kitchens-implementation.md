# Isolate ATC and Operations Kitchens Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rewrite the 30-minute defense runbook and harden the two ATC SQL scripts so `BN — Bếp Nóng` is exclusive to ATC while all other demo flows use `BN2 — Bếp Nóng 2` and ERP/OMS-created data.

**Architecture:** The backend scripts own only deterministic ATC history and queue rows marked `__ATC_SEED__` and `__ATC_KDS__`. The presentation runbook owns all Windows screen choreography and all non-ATC preparation through named ERP/OMS pages. The two layers meet through one fixed station/item contract: nine curated items at `BN`, five operational items at `BN2`.

**Tech Stack:** PostgreSQL 16 SQL scripts, NextERP, OMS/KDS, Windows 11 taskbar shortcuts, Markdown runbooks, Docker PostgreSQL verification.

## Global Constraints

- Keep `BN — Bếp Nóng` unchanged and use it only for ATC.
- Create `BN2 — Bếp Nóng 2` through NextERP and use it for Sale, Set Menu components, return handling, and seven-day reporting data.
- Do not use any of the nine ATC items in the five non-ATC flows.
- Use SQL only for `Rpom-backend/scripts/atc_demo_seed.sql` and `Rpom-backend/scripts/atc_demo_scenario.sql`.
- Prepare every other master-data and transaction state through the exact ERP/OMS page named in the runbook.
- Use Windows shortcuts `Win+1` through `Win+7`; do not add macOS instructions.
- Use real business names and codes; do not introduce placeholder names such as “Demo 1” or “Demo 2”.
- Keep the full presentation at exactly 30 minutes and place ATC immediately after Sale.
- Preserve unrelated working-tree changes in both the root repository and `Rpom-backend` repository.

---

## File Map

| File | Responsibility |
|---|---|
| `Rpom-backend/scripts/atc_demo_seed.sql` | Set the nine curated `PrepMinutes` values and recreate exactly 63 marked cook-history rows. |
| `Rpom-backend/scripts/atc_demo_scenario.sql` | Recreate only the nine-item ATC queue at `BN`, with guards against touching operational queues. |
| `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md` | Become the single six-flow, 30-minute Windows runbook, including UI-only preparation instructions. |
| `docs/06-design-history/specs/2026-08-14-kds-atc-presentation-runbook.md` | Read-only source for ATC history, ranking, narration, and KDS gestures. |
| `docs/superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md` | Read-only approved station/data contract and acceptance criteria. |

The root and backend directories are separate Git repositories. Backend script commits must run with `git -C Rpom-backend`; runbook commits must run from the workspace root.

---

### Task 1: Restrict ATC cook history to nine curated items

**Files:**
- Modify: `Rpom-backend/scripts/atc_demo_seed.sql:1-121`
- Reference: `docs/06-design-history/specs/2026-08-14-kds-atc-presentation-runbook.md:50-82`

**Interfaces:**
- Consumes: active station `kitchen_stations.code = 'BN'` and the exact item tuple `(id, code, name, PrepMinutes)` listed below.
- Produces: exactly 63 `order_items` rows with `notes = '__ATC_SEED__'`, seven rows per curated item, plus the configured `PrepMinutes` values used by Task 2.

- [ ] **Step 1: Run the static scope check and confirm the current script fails it**

Run:

```bash
rg -n "every kitchen-routed|menu-wide|ranges\(|0\.7 \+ 0\.6" Rpom-backend/scripts/atc_demo_seed.sql
```

Expected before editing: matches for the menu-wide target, category backfill, and fallback-duration formula. These matches prove the current script violates the approved nine-item boundary. The same command must return no matches in Task 5.

- [ ] **Step 2: Replace the menu-wide header and preflight with the exact item contract**

Keep `\set ON_ERROR_STOP on` and `BEGIN;`. Replace the menu-wide description and category backfill with a preflight that validates all four stable properties:

```sql
DO $$
BEGIN
  IF (
    SELECT count(*)
    FROM (VALUES
      ( 5, 'KV_GOI_005', 'Nộm sứa hoa chuối'),
      (10, 'KV_GOI_010', 'Gỏi tôm càng'),
      (12, 'KV_GOI_012', 'Gỏi gà xé phay'),
      (42, 'MC_COM_042', 'Cơm gà Hải Nam'),
      (60, 'MC_PHO_060', 'Phở gà'),
      (62, 'MC_PHO_062', 'Bún bò Huế'),
      (76, 'MC_MI_076', 'Mì xào hải sản'),
      (89, 'LN_LAU_089', 'Lẩu hải sản'),
      (91, 'LN_LAU_091', 'Lẩu riêu cua bắp bò')
    ) AS e(item_id, item_code, item_name)
    JOIN items i ON i.id = e.item_id
                AND i.code = e.item_code
                AND i.name = e.item_name
    JOIN kitchen_stations ks ON ks.id = i.kitchen_station_id
                            AND ks.code = 'BN'
                            AND ks.is_active
  ) <> 9 THEN
    RAISE EXCEPTION 'ATC seed requires the exact nine curated items at active station BN';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM order_items WHERE notes IS DISTINCT FROM '__ATC_SEED__'
  ) THEN
    RAISE EXCEPTION 'ATC seed requires one existing order_item as immutable order/ticket/UOM context';
  END IF;
END $$;
```

Delete the `ranges` CTE and its global `PrepMinutes` backfill. No item outside the nine-item contract may be updated by this script.

- [ ] **Step 3: Keep only the exact nine `PrepMinutes` updates**

Use this exact relation for the update:

```sql
WITH expected(item_id, item_code, item_name, prep_minutes) AS (VALUES
  ( 5, 'KV_GOI_005', 'Nộm sứa hoa chuối',     5),
  (10, 'KV_GOI_010', 'Gỏi tôm càng',           5),
  (12, 'KV_GOI_012', 'Gỏi gà xé phay',         5),
  (42, 'MC_COM_042', 'Cơm gà Hải Nam',        15),
  (60, 'MC_PHO_060', 'Phở gà',                12),
  (62, 'MC_PHO_062', 'Bún bò Huế',            12),
  (76, 'MC_MI_076', 'Mì xào hải sản',         10),
  (89, 'LN_LAU_089', 'Lẩu hải sản',           25),
  (91, 'LN_LAU_091', 'Lẩu riêu cua bắp bò',  25)
)
UPDATE items i
SET prep_minutes = e.prep_minutes,
    updated_at = now()
FROM expected e
WHERE i.id = e.item_id
  AND i.code = e.item_code
  AND i.name = e.item_name
  AND i.prep_minutes IS DISTINCT FROM e.prep_minutes;
```

- [ ] **Step 4: Restrict the history insert target and preserve the seven exact samples**

Replace the current menu-wide `targets` CTE with:

```sql
targets AS (
  SELECT i.id, i.code, i.name, i.kitchen_station_id, i.prep_minutes
  FROM (VALUES
    (5),(10),(12),(42),(60),(62),(76),(89),(91)
  ) AS e(item_id)
  JOIN items i ON i.id = e.item_id
  JOIN kitchen_stations ks ON ks.id = i.kitchen_station_id AND ks.code = 'BN'
),
```

Retain these chronological D-7 through D-1 histories and their expected medians:

```text
5:  4,5,5,5,6,6,7       median 5
10: 4,4,5,5,5,6,6       median 5
12: 6,6,7,7,7,8,9       median 7
42: 7,7,8,8,8,9,10      median 8
60: 5,5,6,6,6,7,8       median 6
62: 7,7,8,8,8,9,9       median 8
76: 6,7,8,8,8,9,10      median 8
89: 27,28,29,30,31,32,34 median 30
91: 25,26,27,28,29,30,32 median 28
```

Remove the fallback duration formula for non-curated items. Each inserted duration must come from `exact_history`.

- [ ] **Step 5: Make the report fail visibly unless the marker scope is exact**

After `COMMIT;`, report the marker invariant and medians:

```sql
SELECT count(*) AS history_rows,
       count(DISTINCT item_id) AS items_covered,
       CASE WHEN count(*) = 63 AND count(DISTINCT item_id) = 9
            THEN 'PASS' ELSE 'FAIL' END AS invariant
FROM order_items
WHERE notes = '__ATC_SEED__';

SELECT i.id, i.name, i.prep_minutes,
       count(*) AS samples,
       percentile_cont(0.5) WITHIN GROUP (
         ORDER BY extract(epoch FROM (oi.ready_at - oi.start_cook_at)) / 60.0
       ) AS median_minutes
FROM order_items oi
JOIN items i ON i.id = oi.item_id
WHERE oi.notes = '__ATC_SEED__'
GROUP BY i.id, i.name, i.prep_minutes
ORDER BY i.id;
```

- [ ] **Step 6: Execute twice and verify idempotency**

Run the following command twice:

```bash
docker exec -i rpom-postgres psql -U postgres -d rpom < Rpom-backend/scripts/atc_demo_seed.sql
```

Expected both times:

```text
history_rows | items_covered | invariant
63           | 9             | PASS
```

Run the cross-boundary assertion:

```bash
docker exec rpom-postgres psql -U postgres -d rpom -P pager=off -c "SELECT count(*) AS forbidden_rows FROM order_items WHERE notes='__ATC_SEED__' AND item_id IN (13,17,37,57,63);"
```

Expected: `forbidden_rows = 0`.

- [ ] **Step 7: Review and commit only the seed script in the backend repository**

Run:

```bash
git -C Rpom-backend diff --check -- scripts/atc_demo_seed.sql
git -C Rpom-backend diff -- scripts/atc_demo_seed.sql
git -C Rpom-backend add -- scripts/atc_demo_seed.sql
git -C Rpom-backend commit -m "fix(atc): isolate estimator history to curated dishes" -- scripts/atc_demo_seed.sql
```

Expected: one backend commit containing only `scripts/atc_demo_seed.sql`.

---

### Task 2: Isolate the ATC KDS queue at `BN`

**Files:**
- Modify: `Rpom-backend/scripts/atc_demo_scenario.sql:1-184`
- Reference: `docs/06-design-history/specs/2026-08-14-kds-atc-presentation-runbook.md:84-204`

**Interfaces:**
- Consumes: the nine-item `BN` contract and 63 history rows produced by Task 1.
- Produces: five marked tickets at `T08/T09/T10/VIP3/VIP4`, eight sent orders, nine `PENDING` items at `BN`, one rushed item, one pinned VIP4 order, and `kitchen.atc.top_n = 8` without changing `BN2`.

- [ ] **Step 1: Add station, item, history, and operational-queue preflight guards**

Extend the existing `DO` block with these checks:

```sql
IF (
  SELECT count(*)
  FROM (VALUES
    ('T08', 'Sảnh chính'),
    ('T09', 'Sảnh chính'),
    ('T10', 'Sảnh chính'),
    ('VIP3', 'Khu VIP'),
    ('VIP4', 'Khu VIP')
  ) AS e(table_code, area_name)
  JOIN tables tb ON tb.code = e.table_code AND tb.is_active
  JOIN areas a ON a.id = tb.area_id AND a.name = e.area_name AND a.is_active
  JOIN counters c ON c.id = a.counter_id
                 AND c.name = 'Quầy Trung Tâm'
                 AND c.is_active
) <> 5 THEN
  RAISE EXCEPTION 'Required active ATC tables T08, T09, T10, VIP3, VIP4 are missing';
END IF;

IF NOT EXISTS (
  SELECT 1
  FROM cash_drawer_sessions cds
  JOIN counters c ON c.id = cds.counter_id
  WHERE c.name = 'Quầy Trung Tâm'
) THEN
  RAISE EXCEPTION 'ATC scenario requires a cash drawer session at Quầy Trung Tâm as ticket context';
END IF;

IF NOT EXISTS (
  SELECT 1 FROM kitchen_stations WHERE code = 'BN' AND is_active
) THEN
  RAISE EXCEPTION 'Required active kitchen station BN is missing';
END IF;

IF (
  SELECT count(*)
  FROM (VALUES
    ( 5, 'KV_GOI_005', 'Nộm sứa hoa chuối'),
    (10, 'KV_GOI_010', 'Gỏi tôm càng'),
    (12, 'KV_GOI_012', 'Gỏi gà xé phay'),
    (42, 'MC_COM_042', 'Cơm gà Hải Nam'),
    (60, 'MC_PHO_060', 'Phở gà'),
    (62, 'MC_PHO_062', 'Bún bò Huế'),
    (76, 'MC_MI_076', 'Mì xào hải sản'),
    (89, 'LN_LAU_089', 'Lẩu hải sản'),
    (91, 'LN_LAU_091', 'Lẩu riêu cua bắp bò')
  ) AS e(item_id, item_code, item_name)
  JOIN items i ON i.id = e.item_id
              AND i.code = e.item_code
              AND i.name = e.item_name
  JOIN kitchen_stations ks ON ks.id = i.kitchen_station_id
                          AND ks.code = 'BN'
) <> 9 THEN
  RAISE EXCEPTION 'ATC scenario requires the exact nine curated items at station BN';
END IF;

IF (
  SELECT count(*) FROM order_items
  WHERE notes = '__ATC_SEED__'
) <> 63 THEN
  RAISE EXCEPTION 'Run atc_demo_seed.sql first: expected 63 ATC history rows';
END IF;

IF EXISTS (
  SELECT 1
  FROM order_items oi
  JOIN tickets tk ON tk.id = oi.ticket_id
  JOIN kitchen_stations ks ON ks.id = oi.kitchen_station_id
  WHERE ks.code = 'BN'
    AND oi.status IN ('PENDING','PROCESSING','READY')
    AND tk.notes IS DISTINCT FROM '__ATC_KDS__'
) THEN
  RAISE EXCEPTION 'BN contains an active operational queue; finish it in OMS/KDS before resetting ATC';
END IF;
```

This guard deliberately permits the previous marked ATC queue so the script remains re-runnable, but stops on every unmarked active `BN` row.

- [ ] **Step 2: Remove the global stale-order cancellation**

Delete both update blocks that cancel `order_items` and `order_item_details` older than one day. The reset section may delete only rows reachable from tickets with `notes = '__ATC_KDS__'`, plus the existing one-time compatibility cleanup for `notes = '__ATC_DEMO__'`.

This is the key boundary that prevents the scenario script from mutating `BN2`, `BL`, or real operational rows.

- [ ] **Step 3: Pin every inserted line explicitly to `BN`**

In the Step D insert query, replace the unconstrained item join with:

```sql
JOIN items i ON i.id = lm.item_id
JOIN kitchen_stations ks ON ks.id = i.kitchen_station_id
                        AND ks.code = 'BN'
JOIN uoms u ON u.id = i.base_uom_id
```

Keep the existing order numbers, waiting times, rush flag, and item IDs; replace the table-code mapping so the visible queue becomes:

```text
T08: Lẩu hải sản; Cơm gà Hải Nam
T09: Nộm sứa hoa chuối; Gỏi tôm càng
T10: Phở gà; Lẩu riêu cua bắp bò
VIP3: Mì xào hải sản, Hối
VIP4: Gỏi gà xé phay; Bún bò Huế, Ghim
```

Replace the table codes in `ticket_map`, `order_map`, `line_map`, comments, and the pin query consistently. No occurrence of table codes `T01`, `T02`, `T03`, `VIP1`, or `VIP2` may remain in this script.

Constrain `session_context` to the same real counter instead of taking a drawer from any counter:

```sql
WITH session_context AS (
  SELECT cds.id AS cash_drawer_session_id, cds.counter_id, cds.shift_id
  FROM cash_drawer_sessions cds
  JOIN counters c ON c.id = cds.counter_id
  WHERE c.name = 'Quầy Trung Tâm'
  ORDER BY (cds.status = 'OPEN') DESC, cds.id DESC
  LIMIT 1
),
```

- [ ] **Step 4: Add exact post-run assertions to the SQL report**

Append:

```sql
SELECT count(*) AS pending_rows,
       count(DISTINCT oi.item_id) AS distinct_items,
       count(*) FILTER (WHERE oi.is_rushed) AS rushed_rows,
       CASE WHEN count(*) = 9
                  AND count(DISTINCT oi.item_id) = 9
                  AND count(*) FILTER (WHERE oi.is_rushed) = 1
            THEN 'PASS' ELSE 'FAIL' END AS invariant
FROM order_items oi
JOIN tickets tk ON tk.id = oi.ticket_id
JOIN kitchen_stations ks ON ks.id = oi.kitchen_station_id
WHERE tk.notes = '__ATC_KDS__'
  AND ks.code = 'BN'
  AND oi.status = 'PENDING';
```

- [ ] **Step 5: Verify the preflight now and record the post-ERP rehearsal gate**

First query whether all five dedicated ATC tables already exist:

```bash
docker exec rpom-postgres psql -U postgres -d rpom -Atc "SELECT count(*) FROM tables WHERE code IN ('T08','T09','T10','VIP3','VIP4') AND is_active;"
```

If the result is below `5`, run the scenario once and expect it to stop with `Required active ATC tables T08, T09, T10, VIP3, VIP4 are missing`. This is the correct preflight result. Do not create the tables with SQL; Task 3 documents their creation through NextERP.

After the presenter has created all five tables through NextERP, close or complete any unmarked active row at `Bếp Nóng` through OMS/KDS. Do not clean it with SQL. Then run the following command twice as the mandatory rehearsal gate:

Run the following command twice:

```bash
docker exec -i rpom-postgres psql -U postgres -d rpom < Rpom-backend/scripts/atc_demo_scenario.sql
```

Expected both times:

```text
pending_rows | distinct_items | rushed_rows | invariant
9            | 9              | 1           | PASS
```

Verify no ATC marker is routed elsewhere:

```bash
docker exec rpom-postgres psql -U postgres -d rpom -P pager=off -c "SELECT ks.code, count(*) FROM order_items oi JOIN tickets tk ON tk.id=oi.ticket_id JOIN kitchen_stations ks ON ks.id=oi.kitchen_station_id WHERE tk.notes='__ATC_KDS__' GROUP BY ks.code;"
```

Expected: exactly one row, `BN | 9`.

If UI preparation has not happened during implementation, record the successful missing-table preflight in the task report and mark the two successful scenario runs as a pending manual rehearsal gate, not as a passing automated result.

- [ ] **Step 6: Review and commit only the scenario script in the backend repository**

Run:

```bash
git -C Rpom-backend diff --check -- scripts/atc_demo_scenario.sql
git -C Rpom-backend diff -- scripts/atc_demo_scenario.sql
git -C Rpom-backend add -- scripts/atc_demo_scenario.sql
git -C Rpom-backend commit -m "fix(atc): isolate KDS scenario to Bep Nong" -- scripts/atc_demo_scenario.sql
```

Expected: one backend commit containing only `scripts/atc_demo_scenario.sql`.

---

### Task 3: Rewrite the runbook foundation and UI-only preparation

**Files:**
- Modify and add to Git: `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md:1-267`
- Reference: `docs/superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md:1-360`

**Interfaces:**
- Consumes: the `BN`/`BN2` contract and exact account/item list from the approved spec.
- Produces: a Windows-only preparation runbook in which every required state names its application, account, page, buttons, values, and expected result.

- [ ] **Step 1: Change the title, objective, and locked timeline to six flows**

Use this exact timeline:

```markdown
| Thời gian | Nội dung |
|---|---|
| 00:00–00:30 | Giới thiệu sáu luồng |
| 00:30–09:30 | Luồng 1 — Sale end-to-end tại Bếp Nóng 2 |
| 09:30–13:30 | Luồng 2 — ATC trên KDS Bếp Nóng |
| 13:30–19:30 | Luồng 3 — Cấu hình bán hàng và kiểm chứng trên POS |
| 19:30–22:00 | Luồng 4 — Kho và quy đổi đơn vị |
| 22:00–25:30 | Luồng 5 — Ghép phiếu và trả món |
| 25:30–29:30 | Luồng 6 — Báo cáo và AI |
| 29:30–30:00 | Kết luận |
```

State explicitly that the six segments are one continuous presentation, while their data states remain independently recoverable.

- [ ] **Step 2: Replace the six-window layout with seven fixed Windows taskbar entries**

Write this exact mapping:

```markdown
| Phím | Profile/cửa sổ | Tài khoản | Trạng thái đầu |
|---|---|---|---|
| `Win+1` | PowerPoint | — | Slide tổng quan sáu luồng |
| `Win+2` | Chrome `ERP-OWNER` | `owner01 / 123` | NextERP Desktop |
| `Win+3` | Edge `CASHIER-01` | `cashier02 / 123` | Màn hình Vào ca |
| `Win+4` | Firefox `ORDER-01` | `order01 / 123` | Sơ đồ bàn |
| `Win+5` | Brave `KITCHEN-OPS` | `kitchen02 / 123` | Bếp Nóng 2, tab Chưa làm |
| `Win+6` | Chrome/Edge profile `KITCHEN-ATC` | `kitchen01 / 123` | Bếp Nóng, tab Chưa làm |
| `Win+7` | Opera `CASHIER-OPS` | `cashier03 / 123` | Sơ đồ bàn, drawer đã mở |
```

Retain Windows `Duplicate`, the rule against `Alt+Tab`, the requirement to close OMS panels with `X`, and separate browser profiles for KDS localStorage/JWT.

- [ ] **Step 3: Replace the isolation matrix with station and item boundaries**

Add one visible table containing:

```text
ATC/BN only:
5 Nộm sứa hoa chuối
10 Gỏi tôm càng
12 Gỏi gà xé phay
42 Cơm gà Hải Nam
60 Phở gà
62 Bún bò Huế
76 Mì xào hải sản
89 Lẩu hải sản
91 Lẩu riêu cua bắp bò

Operations/BN2 only:
13 Chả giò rế
17 Mực chiên giòn
37 Cơm gà xối mỡ
57 Phở bò tái
63 Bún chả Hà Nội
```

State that `CB_TRUA_VAN_PHONG` is a Set Menu container with no station, while its `Cơm gà xối mỡ` component routes to `BN2`. Keep Coca-Cola and Pepsi at `BL`.

- [ ] **Step 4: Add the exact NextERP setup for `BN2`, item routing, tables, and POS devices**

Write one preparation table per resource, each with columns `Ứng dụng`, `Tài khoản`, `Trang`, `Nút/thao tác`, and `State cần đạt`.

The required operations are:

```text
NextERP / owner01 / Bếp con / Tạo mới
Code BN2; Tên hiển thị Bếp Nóng 2; Mô tả Bếp xử lý các luồng vận hành bán hàng;
Thứ tự 2; Kích hoạt; Lưu.

NextERP / owner01 / Hàng hóa / Dịch vụ / Sửa Item > Thông tin
Set Trạm bếp BN2 for item IDs 13,17,37,57,63; Lưu; reopen and verify.

NextERP / owner01 / Hàng hóa / Dịch vụ / Sửa Item > Thông tin
Verify the nine ATC items remain at BN and their Thời gian nấu equals the runbook PrepMinutes.

NextERP / owner01 / Bàn / Phòng / Máy > Bàn / Tạo nhiều
Quầy Trung Tâm; Sảnh chính; prefix T0; bắt đầu 4; số lượng 4; ghế 4; active;
preview T04 → T07; Lưu.

NextERP / owner01 / Bàn / Phòng / Máy > Bàn / Tạo nhiều
Quầy Trung Tâm; Sảnh chính; prefix T; bắt đầu 8; số lượng 3; ghế 4; active;
preview T08 → T10; Lưu.

NextERP / owner01 / Bàn / Phòng / Máy > Bàn / Tạo nhiều
Quầy Trung Tâm; Khu VIP; prefix VIP; bắt đầu 3; số lượng 2; ghế 6; active;
preview VIP3 → VIP4; Lưu. Reserve these five tables exclusively for ATC.

NextERP / owner01 / Bàn / Phòng / Máy > Máy POS bán hàng / Tạo máy mới
Create POS-QUAY-TRUNG-TAM-01 and POS-QUAY-TRUNG-TAM-02; place each token in its own cashier profile.

NextERP / owner01 / Cấu hình nhà hàng > Bếp (KDS & ATC)
Verify kitchen.atc.enabled=true, kitchen.atc.k=2.0, kitchen.atc.top_n=8,
kitchen.atc.estimator.window_days=30, kitchen.atc.estimator.min_samples=5,
kitchen.atc.estimator.outlier_cap_minutes=240, kitchen.atc.estimator.refresh_minutes=10,
kitchen.atc.near_due_minutes=5, kitchen.atc.quick_minutes=4; click Lưu thay đổi only when a value differs.
```

- [ ] **Step 5: Rewrite every non-ATC dataset preparation as UI actions**

Preserve the real names from the existing runbook and state the exact start condition:

```text
Sale: T01 empty; cashier02 drawer closed; GIAM10 active/auto; Phở bò tái and Chả giò rế at BN2.
Configuration: CB_TRUA_VAN_PHONG ordinary item, 149,000 default price, no station;
PV-VIP-UUDAI, Chọn nước dùng kèm, and UUDAI_VIP5 absent; VIP1 open and unpaid.
Stock: NVL_GAO_ST25 created at Hàng hóa / Dịch vụ, base kg, conversion 1 g = 0.001 kg,
no station, no BOM; initial 10 kg entered at Nhập/Xuất kho and verified at Tồn kho.
Merge/return: T04 and T05 opened by order02; Chả giò rế ×1 and Phở bò tái ×2 sent to BN2;
kitchen02 presses Bắt đầu then Sẵn sàng; order02 presses Đã lên món; both tickets remain OPEN/unpaid.
Reports: D-7 through D-1, at least two real OMS tickets closed per day using only IDs 13,17,37,57,63;
kitchen02 processes them at BN2; every day has nonzero revenue and both cash/non-cash are represented.
ATC: T08/T09/T10/VIP3/VIP4 are active, have no operational ticket, and are never opened through OMS;
only atc_demo_scenario.sql creates marked presentation tickets on these five tables.
```

Do not retain wording that calls the report dataset “seed data”. Do not add SQL preparation for these states.

- [ ] **Step 6: Add the ATC-only reset instructions**

Name both commands and their purpose using Windows PowerShell syntax:

```powershell
Set-Location .\Rpom-backend
Get-Content .\scripts\atc_demo_seed.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
docker compose restart api
Get-Content .\scripts\atc_demo_scenario.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
```

State that the API restart shown above clears the estimator cache, that the scenario script must be run immediately before presenting, and that no ATC item should be moved to `BN2` or used in another flow.

- [ ] **Step 7: Validate the preparation half and commit it in the root repository**

Run:

```bash
rg -n "BN2|Bếp Nóng 2|KITCHEN-OPS|KITCHEN-ATC|T04|T07|NVL_GAO_ST25|PV-VIP-UUDAI|__ATC_SEED__|__ATC_KDS__" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
rg -n "MacBook|macOS|Demo 1|Demo 2|dữ liệu lịch sử seed 7 ngày" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
git diff --check -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

Expected: the first command finds all named boundaries; the second command returns no matches; `git diff --check` returns no errors.

Commit only the runbook:

```bash
git add -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
git commit -m "docs: prepare isolated six-flow demo runbook" -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

---

### Task 4: Write the exact 30-minute screen choreography and speech

**Files:**
- Modify: `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md:268-533`
- Reference: `docs/06-design-history/specs/2026-08-14-kds-atc-presentation-runbook.md:136-220`

**Interfaces:**
- Consumes: all browser profiles, master data, and start states documented by Task 3.
- Produces: six self-contained timed flow tables with one row per screen switch, exact buttons, exact speech, expected state, fallback, and stop point.

- [ ] **Step 1: Compress Sale into `00:30–09:30` and route all cooking through `Win+5`**

Retain this exact business sequence and real data:

```text
cashier02 Vào ca with 1,000,000đ → order01 opens T01 for four walk-in guests →
Phở bò tái ×3 plus Chả giò rế ×1 → Gửi đi → kitchen02/Bếp Nóng 2 Bắt đầu →
NextERP Nhập/Xuất kho shows Trừ kho (StartCook) → kitchen02 Sẵn sàng →
order01 Đã lên món → cashier02 opens Thanh toán → GIAM10 appears automatically →
Thông tin HĐ for Nguyễn Minh Anh / 0901234567 / minhanh@gmail.com → In tạm tính →
Tiền mặt → Kết thúc → automatic receipt job → Xuất hóa đơn tài chính → Xuất hóa đơn →
Ra ca with zero variance.
```

Every KDS row in this flow must say `Win+5`, `kitchen02`, and `Bếp Nóng 2`. End with `Win+1` at `09:20–09:30` for the two-kitchen transition slide.

- [ ] **Step 2: Insert the independent ATC flow at `09:30–13:30`**

Use `Win+6`, `kitchen01`, `Bếp Nóng`, and tab `Chưa làm`. Add timed rows and exact speech for these gestures:

```text
09:30 Point to Lẩu hải sản, the earliest sent item, then point to Top 8.
Say that it needs about 30 minutes and ATC does not simply follow FIFO.

10:15 Point to badges and explain override order Hối > Ghim > ATC score.

10:50 Click chip #1 Mì xào hải sản, then Bắt đầu.
Say the started item leaves Chưa làm and ranking is recalculated.

11:35 Open VIP4 and remove Ghim.
Say manual priority is removed and the two items return to natural ATC ranking.

12:15 Point to Nộm sứa hoa chuối and Gỏi tôm càng moving ahead of long dishes.

12:45 Click the naturally first ATC item and press Bắt đầu.
Do not press Xong.

13:15 Win+1, transition to configuration.
```

Include the throughput sentence: in ten minutes the kitchen can complete two approximately five-minute dishes, while starting the 30-minute hotpot completes none in that interval.

- [ ] **Step 3: Rewrite configuration as `13:30–19:30` and verify its Set Menu at POS**

Keep this ordered UI sequence:

```text
Win+2 Bảng giá bán: create PV-VIP-UUDAI, assign 159,000đ to CB_TRUA_VAN_PHONG.
Win+2 Loại lựa chọn: create Chọn nước dùng kèm with Coca-Cola lon and Pepsi lon.
Win+2 Set Menu: enable CB_TRUA_VAN_PHONG, add fixed Cơm gà xối mỡ component,
attach Chọn nước dùng kèm, save.
Win+2 Chính sách giảm giá: create UUDAI_VIP5, 5%, manual, Khu VIP, threshold 100,000đ.
Win+7 VIP1: order Set cơm trưa văn phòng, select Coca-Cola lon, send,
then open Thanh toán and manually select Ưu đãi khách VIP 5% without paying.
```

State that the container has no station and `Cơm gà xối mỡ` appears only at `Win+5`/`Bếp Nóng 2` if the component is sent.

- [ ] **Step 4: Rewrite stock as `19:30–22:00`**

Keep the three exact transactions and expected states:

```text
Nhập kho 2 kg: 10 → 12 kg.
Điều chỉnh tăng 500 g: preview 0.5 kg; 12 → 12.5 kg.
Hao hụt / hư hỏng 250 g: preview -0.25 kg; 12.5 → 12.25 kg.
Tồn kho: NVL_GAO_ST25 = 12.25 kg.
```

Each row must name `Win+2`, `owner01`, `Nhập/Xuất kho` or `Tồn kho`, the button `Ghi nhập/xuất`, and the sentence to speak.

- [ ] **Step 5: Rewrite merge/return as `22:00–25:30` and route the return through `Win+5`**

Use this exact sequence:

```text
Win+7 cashier03: T04 → Ghép phiếu → choose T05 → confirm.
Win+7 cashier03: T05 → Phở bò tái DONE → Trả hàng quantity 1 →
reason and note Khách phản hồi món → confirm → Đang order → send return line → close panel.
Win+5 kitchen02/Bếp Nóng 2: find T05 return → Xử lý → point to Không hoàn NVL and Có hoàn NVL →
choose Có hoàn NVL → Hoàn full → Xác nhận xử lý.
```

No return row may direct the presenter to `Win+6` or `kitchen01`. Keep `T06–T07` as the UI-prepared recovery pair.

- [ ] **Step 6: Rewrite reporting/AI as `25:30–29:30` and conclusion as `29:30–30:00`**

Use `Win+2`, `owner01`, and seven real OMS transaction days. Preserve the ten report-tab one-line explanations, then perform:

```text
Báo cáo doanh thu tổng thể → Phân tích bằng AI → show report explanation →
+ Mới → ask “Phân tích doanh thu từng ngày trong 7 ngày gần nhất và bắt buộc trình bày bằng biểu đồ đường.” →
point to narrative, dates, revenue series, and the line chart rendered inside chat.
```

Replace the conclusion with six named flows and state explicitly that ATC was isolated at `Bếp Nóng`, while operational cooking ran at `Bếp Nóng 2`.

- [ ] **Step 7: Rewrite the final checklist and rescue table around the two-station contract**

The checklist must include:

```text
Win+1..Win+7 open the correct profiles.
kitchen01 is locked to BN; kitchen02 is locked to BN2.
Nine ATC items remain at BN; five operational items are at BN2.
atc_demo_seed.sql reports 63/9/PASS.
atc_demo_scenario.sql reports 9/9/1/PASS.
T01 is empty; T04/T05 are OPEN/DONE/unpaid; T06/T07 are untouched.
T08/T09/T10/VIP3/VIP4 are reserved for the marked ATC queue only.
No ATC item appears in Sale, Set Menu, return, or seven-day reports.
The ATC queue contains no unmarked operational row.
The report has seven nonzero revenue days.
```

Rescue actions must never recommend SQL for non-ATC flows. For a dirty `BN` queue, finish/cancel the operational row in OMS/KDS before rerunning the ATC scenario. For a dirty `BN2` queue, locate by table and continue only the intended T01/T04/T05 line.

- [ ] **Step 8: Validate and commit the timed choreography**

Run:

```bash
rg -n "00:00|00:30|09:30|13:30|19:30|22:00|25:30|29:30|30:00" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
rg -n "Win\+5|kitchen02|Bếp Nóng 2|Win\+6|kitchen01|Bếp Nóng" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
rg -n "MacBook|macOS|Demo 1|Demo 2|dữ liệu lịch sử seed 7 ngày" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
git diff --check -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

Expected: all nine boundary times appear; both KDS mappings appear; the forbidden-word command has no output; whitespace check passes.

Commit only the runbook:

```bash
git add -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
git commit -m "docs: add timed six-flow demo choreography" -- docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

---

### Task 5: Run cross-file acceptance checks

**Files:**
- Verify: `Rpom-backend/scripts/atc_demo_seed.sql`
- Verify: `Rpom-backend/scripts/atc_demo_scenario.sql`
- Verify: `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md`
- Verify against: `docs/superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: evidence that the scripts are deterministic and station-safe and the runbook is internally consistent.

- [ ] **Step 1: Run static scope checks on the seed script**

Run:

```bash
rg -n "menu-wide|ranges\(|every kitchen-routed|0\.7 \+ 0\.6|cat_id" Rpom-backend/scripts/atc_demo_seed.sql
rg -n "__ATC_SEED__|KV_GOI_005|LN_LAU_091|ks.code = 'BN'|count\(\*\) = 63" Rpom-backend/scripts/atc_demo_seed.sql
```

Expected: the first command has no output; the second finds the marker, boundary item codes, `BN` guard, and 63-row assertion.

- [ ] **Step 2: Run static destructive-scope checks on the scenario script**

Run:

```bash
rg -n "sent_at < now\(\) - interval '1 day'|UPDATE order_item_details|UPDATE order_items" Rpom-backend/scripts/atc_demo_scenario.sql
rg -n "__ATC_KDS__|active operational queue|ks.code = 'BN'|count\(\*\) = 9" Rpom-backend/scripts/atc_demo_scenario.sql
rg -n "'T01'|'T02'|'T03'|'VIP1'|'VIP2'" Rpom-backend/scripts/atc_demo_scenario.sql
```

Expected: the first and third commands have no output; the second finds the marker, safety guard, station guard, and nine-row assertion.

- [ ] **Step 3: Run the available database assertions and preserve the UI-preparation gate**

Run:

```bash
docker exec -i rpom-postgres psql -U postgres -d rpom < Rpom-backend/scripts/atc_demo_seed.sql
docker exec -i rpom-postgres psql -U postgres -d rpom < Rpom-backend/scripts/atc_demo_scenario.sql
docker exec rpom-postgres psql -U postgres -d rpom -P pager=off -c "SELECT (SELECT count(*) FROM order_items WHERE notes='__ATC_SEED__') AS history_rows, (SELECT count(DISTINCT item_id) FROM order_items WHERE notes='__ATC_SEED__') AS history_items, (SELECT count(*) FROM order_items oi JOIN tickets tk ON tk.id=oi.ticket_id WHERE tk.notes='__ATC_KDS__' AND oi.status='PENDING') AS queue_rows;"
```

Expected: `history_rows = 63`, `history_items = 9`, `queue_rows = 9`.

Run the scenario and queue assertion only after `T08/T09/T10/VIP3/VIP4` have been created through NextERP. If they are still absent, require the scenario to fail with the dedicated missing-table exception, verify `history_rows = 63` and `history_items = 9`, and record `queue_rows = 9` as pending until the rehearsal checklist is executed. Never create the five tables with SQL to make this verification pass.

- [ ] **Step 4: Confirm operational item IDs never enter marked ATC data**

Run:

```bash
docker exec rpom-postgres psql -U postgres -d rpom -P pager=off -c "SELECT count(*) AS forbidden_rows FROM order_items oi LEFT JOIN tickets tk ON tk.id=oi.ticket_id WHERE oi.item_id IN (13,17,37,57,63) AND (oi.notes='__ATC_SEED__' OR tk.notes='__ATC_KDS__');"
```

Expected: `forbidden_rows = 0`.

- [ ] **Step 5: Check runbook completeness and timing language**

If all five dedicated tables have been created through NextERP and the scenario reports `9 | 9 | 1 | PASS`, open `Win+6`, refresh KDS with `Ctrl+R`, select `Bếp Nóng`, `Chưa làm`, and `Tất cả khu`. Verify this exact initial order visually:

```text
1 Mì xào hải sản
2 Gỏi gà xé phay
3 Bún bò Huế
4 Nộm sứa hoa chuối
5 Gỏi tôm càng
6 Phở gà
7 Cơm gà Hải Nam
8 Lẩu riêu cua bắp bò
Lẩu hải sản is present in the queue but absent from Top 8.
```

If the order differs, do not accept the runbook. Confirm the ATC configuration values, restart the API to clear estimator cache, rerun the scenario, and repeat this same check.

If the five tables are still absent, do not claim a visual Top 8 pass. Record this exact KDS check as pending in the handoff and require it in the runbook's pre-defense checklist after NextERP preparation.

Then run:

```bash
rg -n "Luồng 1|Luồng 2|Luồng 3|Luồng 4|Luồng 5|Luồng 6" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
rg -n "ERP|OMS|Tài khoản|Trang|Thao tác|State|Win\+1|Win\+7" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
rg -n '^[[:space:]]*(psql|sqlcmd|docker[[:space:]].*psql|Get-Content[[:space:]].*\.sql|SELECT|INSERT|UPDATE|DELETE|TRUNCATE|ALTER|CREATE|DROP)\b' docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md | rg -v 'atc_demo_(seed|scenario)\.sql'
rg -n "MacBook|macOS|Demo 1|Demo 2" docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

Expected: all six flows and UI/state vocabulary are found; the executable-SQL and legacy-word commands return no matches. Prose that explicitly prohibits SQL remains required and is intentionally outside the executable-command pattern.

- [ ] **Step 6: Review repository boundaries and final diffs**

Run each command separately:

```bash
git status --short
git -C Rpom-backend status --short
git show --stat --oneline HEAD
git -C Rpom-backend log -2 --stat --oneline
```

Expected: the task commits contain only the runbook at root and the two ATC scripts in the backend repository. Existing unrelated dirty files remain untouched.

- [ ] **Step 7: Record the handoff evidence**

In the final handoff, report:

```text
Root runbook path and root commit IDs.
Backend seed/scenario commit IDs.
Seed result: 63 rows / 9 items / PASS.
Scenario result: 9 PENDING / 9 items / 1 rushed / PASS.
Forbidden operational ATC rows: 0.
Any UI-only state the presenter must still create manually before rehearsal, especially BN2 and seven-day transactions.
```
