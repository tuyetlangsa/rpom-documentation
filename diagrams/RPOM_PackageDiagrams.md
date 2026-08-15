# RPOM — Package Diagrams

Structural view of how the source is organised. Deliberately shallow: packages and the
dependency direction between them, not classes or files.

---

## Figure 1 — Frontend Package Diagram (Operations POS client)

```mermaid
flowchart TB
  subgraph FE["Frontend — Operations Management System"]
    direction TB

    config["config<br/>(router, bootstrap)"]
    pages["pages"]
    layouts["layouts"]
    components["components"]
    context["context"]
    hooks["hooks"]
    store["store"]
    services["services"]
    utils["utils"]
    types["types"]
    constants["constants"]

    config --> pages
    pages --> layouts
    pages --> components
    layouts --> components
    layouts --> context
    components --> hooks
    components --> store
    pages --> store
    hooks --> services
    store --> services
    services --> types
    services --> utils
    components --> constants
    services --> constants
  end

  classDef pkg fill:#ffffff,stroke:#333333,stroke-width:1px,color:#000000;
  class config,pages,layouts,components,context,hooks,store,services,utils,types,constants pkg;
```

**Reading it.** `config` boots the router and hands control to `pages`; a page composes a
`layout` and `components`. UI never calls HTTP directly — it goes through `hooks` (permission
checks, polling) and `store` (Zustand) down to `services`, the single place that talks to the
API. `types`, `utils` and `constants` are leaves: they depend on nothing above them.

---

## Figure 2 — Backend Package Diagram (Rpom.Api)

```mermaid
flowchart TB
  subgraph BE["Backend — RPOM"]
    direction TB

    subgraph Host["Host"]
      api["Rpom.Api<br/>(Endpoints: Cashier, Kitchen,<br/>Erp, System, Guest)"]
      worker["Rpom.Worker<br/>(Quartz jobs, outbox)"]
    end

    subgraph App["Rpom.Application — use cases (CQRS)"]
      appAbs["Abstraction<br/>(IDbContext, ICurrentStaff, …)"]
      appCashier["Cashier · Tickets · Payments"]
      appKitchen["Kitchen · EInvoicing"]
      appAdmin["Items · Pricing · Access · Reports"]
    end

    subgraph Dom["Rpom.Domain — aggregates"]
      domSales["Sales · Documents"]
      domRest["Restaurant · Menu · Inventory"]
      domOther["Access · Scheduling · Common"]
    end

    subgraph Inf["Rpom.Infrastructure — adapters"]
      infDb["Database (EF Core, migrations, seeders)"]
      infAuth["Authentication · Authorization"]
      infExt["EInvoicing · Payments · Email · Export"]
    end

    api --> App
    worker --> App
    api --> Inf
    worker --> Inf
    App --> Dom
    Inf --> Dom
    Inf -.implements.-> appAbs
  end

  classDef pkg fill:#ffffff,stroke:#333333,stroke-width:1px,color:#000000;
  class api,worker,appAbs,appCashier,appKitchen,appAdmin,domSales,domRest,domOther,infDb,infAuth,infExt pkg;
```

**Reading it.** Dependencies point inward: `Domain` references nothing, `Application` references
`Domain`, `Infrastructure` references both, and the hosts (`Api`, `Worker`) reference
`Application` + `Infrastructure`. The dashed arrow is the inversion that keeps it clean —
`Application` declares interfaces in `Abstraction`, `Infrastructure` supplies the
implementations, so business code never depends on EF Core or an HTTP client directly.

`Rpom.Api` groups endpoints by **persona** (Cashier, Kitchen, Erp, System, Guest) while
`Rpom.Application` groups by **use case**, one folder and one file per operation.
