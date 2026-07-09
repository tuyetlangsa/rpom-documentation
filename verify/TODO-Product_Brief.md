# TODO: Product_Brief Deferred Features

## Features to correct in Product_Brief.md

The following features are described as implemented/active in Product_Brief.md but are actually **DEFERRED** (no code beyond data model). Each needs to be corrected.

### 1. AI Operations Assistant (Pillar 3)

**What Product_Brief says:** Core feature, unique differentiator, success metrics with specific targets (>=75% correct, <=5s p95), accessible from chat sidebar on every ERP screen, proactive cron-driven notifications.

**Actual status:** Domain entities exist only (AiConversation, AiMessage, AiNotification, AiToolCallLog, RagDocumentChunk). ZERO handlers, ZERO endpoints, ZERO UI. Anthropic.SDK NuGet package is unreferenced in any .cs file. Both FE-62 and FE-93 are DEFERRED per Features_and_Screens.

**Needs fixing:**
- Remove AI from Pillar 3 / Success Metrics / Unique Value Proposition, or mark as "planned for v2"
- Remove "AI Operations Assistant (reactive chat on every screen + proactive cron-driven notifications)" from Line 20 Key Points
- Remove AI from Key Capabilities #6 (Line 130)
- Remove AI from "What Makes This Different" section (Lines 137-142)
- Mark AI as DEFERRED in the subsystem table (Line 114)
- Merge the AI data model + unused NuGet dependency reference into a "Planned / Data Model Ready" section

### 2. Staff Scheduling (Subsystem 6)

**What Product_Brief says:** 12 screens, auto-draft respecting labor-law caps (44h/week, 8h/day), manager review/publish, shift swap requests with colleague-accept + manager-approve. "Buffer (safe to thin)."

**Actual status:** ZERO code. All 10 scheduling features DEFERRED per Features_and_Screens. No entities, no endpoints, no UI.

**Needs fixing:**
- Mark Subsystem 6 as DEFERRED in the subsystem table (Line 114)
- Remove the detailed Staff Scheduling description from Key Capabilities (Line 133-134)
- Remove Staff Scheduling from Minimum Viable Solution (Line 153)
- Change "Buffer (safe to thin)" to "DEFERRED — not in v1"
- Reduce screen count from 12 to 0

### 3. NextGuest — Customer Self-Order via QR (Subsystem 7)

**What Product_Brief says:** 5 screens, guests scan QR, view menu, add/edit/remove items, send to kitchen, view bill total — all anonymously via token authentication.

**Actual status:** ZERO code. All 5 Guest self-order features DEFERRED per Features_and_Screens. System_Overview confirms Guest only pays via QR through Cashier.

**Needs fixing:**
- Mark Subsystem 7 as DEFERRED in the subsystem table (Line 114)
- Remove or heavily qualify the NextGuest description from Key Capabilities (Lines 132-133)
- Reduce screen count from 5 to 0
- Add note: "QR payment handled by Cashier (in-person scanning). Guest self-order deferred."

### 4. SignalR / WebSocket

**What Product_Brief says:** `| **Real-time** | SignalR (WebSocket) — KDS, cart sync, OOS alerts |` (Line 253)

**Actual status:** Polling-based version sync (DomainVersion table, 5 scopes, FE polls 2-60s). Zero SignalR code exists anywhere in the system.

**Needs fixing:**
- Replace SignalR with "Polling-based version sync (DomainVersion table, 5 scopes)"
- Add note: "NO WebSocket/SignalR in v1. FE polls GET /api/sync/versions?scopes=... every 2-60s."

### 5. Screen count (119)

**What Product_Brief says:** ~119 screens across 8 subsystems (Line 103, Table Lines 105-115)

**Actual status:** ~66 screens implemented. Subsystem 1 is overstated by 2.5x (42 claimed vs 17 actual). Subsystems 6 and 7 have 0 implemented screens.

**Needs fixing:**
- Subsystem 1: Change 42 to ~17
- Subsystem 5: Change 14 to ~10 (tabs within a single report window)
- Subsystem 6: Change 12 to 0 (DEFERRED)
- Subsystem 7: Change 5 to 0 (DEFERRED)
- Total: Change ~119 to ~66 implemented (+ ~17 deferred)
- Better: "~66 implemented screens across 6 subsystems; ~17 additional in deferred pipeline"

### 6. Frontend description

**What Product_Brief says:** "React SPA (JavaScript)" (Lines 236, 249)

**Actual status:** 2 separate frontend apps. POS: Operations-Management-System-FE (React 19 + Vite 8 + TypeScript). ERP: NextERP (Next.js 16 + TypeScript).

**Needs fixing:**
- Change "React SPA (JavaScript)" to "2 apps: POS FE (React 19 + Vite 8 + TypeScript) + ERP FE (Next.js 16 + TypeScript)"
- Update the Technology Stack table (Line 249)

---

## Contradictory "Reconciled" label

The doc claims "Reconciled against built features — 2026-07-04" (Line 7) but this is contradicted by the 5+ material errors above. The doc appears partially updated (stack, architecture) but uncleaned for feature status. Consider:

- Apply all fixes above
- Change status to "Partially reconciled" noting the specific caveats
- Or update Features_and_Screens.md first (source of truth for feature status), then re-derive Product_Brief from it

## Priority order for fixes

1. **Critical** (misrepresent system capability):
   - SignalR → Polling (incorrect infrastructure claim)
   - AI Operations Assistant → DEFERRED (incorrect product claim)
   - Staff Scheduling → DEFERRED (incorrect product claim)
   - NextGuest → DEFERRED (incorrect product claim)

2. **High** (misleading numbers):
   - Screen count: 119 → ~66

3. **Medium** (nits):
   - JavaScript → TypeScript
   - Single React SPA → 2 apps
