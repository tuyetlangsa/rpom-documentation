# TODO: Project_Introduction.md — Corrections & Deferred Features

**Source:** Verification report `Project_Introduction-verify.md`
**Priority:** P0 = wrong/misleading, P1 = improvement

---

## P0 — Incorrect Claims (Must Fix)

### 1. Real-time technology: SignalR → Polling

**Location:** Section 5 Technology Stack table, row "Real-time"
**Current:** `SignalR (WebSocket)`
**Correct:** `Polling-based version sync (no WebSocket) — DomainVersion table, 5 scopes, 2-60s intervals`
**Evidence:** SO §1 ("RPOM dùng polling-based sync, không WebSocket/SignalR"), SO reconciliation v1→v2 ("Real-time: SignalR → Polling-based version sync"), FS Design Decision #18

### 2. Payment provider: VNPay → SePay

**Location:** Section 5 Technology Stack table, row "Payment"
**Current:** `VNPay REST API (sandbox)`
**Correct:** `SePay (webhook-based QR payment gateway)`
**Evidence:** TS §2.1 ("SePay webhook — QR payment gateway"), SO §1 external systems ("SePay (QR Payment Gateway)"), FS FE-50 ("Process QR payment (generate QR code via SePay)")

### 3. Feature list: mark AI, NextGuest, Scheduling as deferred

**Location:** Section 3 "Key features of the system" (bullets 5, 6, 8)
**Current:** Presented as current capabilities alongside implemented features
**Required:** Add `(deferred — not in v1)` tag after each:
- AI Operations Assistant — FE-62, FE-93 DEFERRED (FS Subsystem 5)
- Customer Self-Order via QR (NextGuest) — FE-87 to FE-92 all DEFERRED (FS Subsystem 7)
- Staff Scheduling — FE-71 to FE-80 all DEFERRED (FS Subsystem 6)

---

## P1 — Misleading / Improvement Needed

### 4. Frontend stack split

**Location:** Section 5 Technology Stack table, row "Frontend"
**Current:** `React SPA (JavaScript) — 8 subsystems, ~119 screens`
**Issue:** Conflates two separate frontend apps with different frameworks/architectures
**Suggested:** Split into two rows or clarify:
- **POS Frontend:** React 19 + TypeScript + Vite 8 (SPA)
- **ERP Frontend:** Next.js 16 + React 19 + TypeScript (SSR/hybrid)
- Combined total: ~119 screens designed, ~68 implemented in v1

### 5. "~119 screens" clarification

**Location:** Section 5 Technology Stack table, and implied count
**Current:** "~119 screens"
**Issue:** This is the planned/designed total from PB §4. FS Part 2 shows ~68 screens/windows actually implemented. S6 (12 screens) and S7 (5 screens) are fully deferred.
**Suggested:** Add note clarifying that ~119 is the designed scope; ~68 are implemented in v1.

### 6. Scope by Actor — mark deferred features

**Location:** Section 6.1 Major Features by Actor
**Issue:** Manager's AI and scheduling features, Order Staff's QR generation, and all Guest features are presented as current, but are deferred.
**Suggested:** Add `(deferred)` label to each.

### 7. LE-07 verification

**Location:** Section 6.2 LE-07
**Current:** "modifiers do not affect stock"
**Issue:** No source file explicitly confirms this rule. Rpom-backend CLAUDE.md §22 says "Modifier IS an Item", and items *can* have BOM/stock deduction. This needs design confirmation.
**Suggested:** Either confirm the rule with a design source citation, or reclassify as TBD.

---

## Deferred Features Summary

| Feature | Actor | Source | Status |
|---------|-------|--------|--------|
| AI Operations Assistant (chat) | Manager | FS FE-62 | DEFERRED — domain entities exist, no endpoints/UI |
| AI proactive notifications | Manager | FS FE-93 | DEFERRED — domain entities exist, no implementation |
| Customer Self-Order QR generation | Order Staff | FS FE-87 | DEFERRED |
| NextGuest — view menu | Guest | FS FE-88 | DEFERRED |
| NextGuest — add/edit/remove cart | Guest | FS FE-89 | DEFERRED |
| NextGuest — send order | Guest | FS FE-90 | DEFERRED |
| NextGuest — view bill total | Guest | FS FE-91 | DEFERRED |
| NextGuest — token revocation | Guest | FS FE-92 | DEFERRED |
| Staff Scheduling (all 10 features) | Owner/Manager/Staff | FS FE-71..80 | DEFERRED — no domain entities, endpoints, or UI |

---

## Document Status After Fixes

After applying P0 fixes (SignalR→polling, VNPay→SePay, deferred feature markings), the document will accurately reflect the current state of the RPOM codebase.
