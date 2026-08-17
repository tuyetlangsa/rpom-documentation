# RPOM defense question bank — design

## Goal

Create one Vietnamese Markdown study guide containing exactly 100 realistic capstone-defense
questions and model spoken answers grounded in RPOM's current business rules and source code.

## Audience and answer style

- Audience: the RPOM presenter preparing for a Vietnamese capstone defense panel.
- Answers should be speakable in 30–60 seconds before the presenter opens the deeper explanation.
- Every entry contains the question, a model answer, a deeper follow-up, and a warning about a
  misleading answer to avoid.
- Questions must be project-specific and should heavily use adversarial forms such as “nếu như”,
  “tại sao”, “điều gì đảm bảo” and “hệ thống xử lý thế nào”.

## Distribution

| Group | Questions |
|---|---:|
| Product, business value and scope | 8 |
| Roles, authorization and configuration | 8 |
| Menu, set menu, pricing and discount | 15 |
| End-to-end sale, tickets, orders, tables and shifts | 15 |
| KDS, item lifecycle and ATC | 12 |
| Inventory, BOM, UoM and returns | 10 |
| Payments, invoices and e-invoices | 12 |
| Reservation, reports and AI assistant | 9 |
| Architecture, coding, concurrency, security, testing and deployment | 11 |
| **Total** | **100** |

## Accuracy rules

- Current source code wins when older documentation differs.
- Distinguish live transactional state from immutable snapshots.
- Describe current limitations honestly rather than inventing capabilities.
- Distinguish advisory AI/OR output from enforced business decisions.
- Use the actual concurrency mechanism appropriate to each operation instead of claiming one
  universal lock strategy.
- Keep ATC demo data isolated on the existing ATC hot-kitchen station; operational demo items route
  to the second hot-kitchen station.

## Deliverable

`docs/04-specs/RPOM_Capstone_Defense_100_Questions.md`
