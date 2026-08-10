# Cook Sequencing (ATC) — report diagrams

Source of the class diagram, the sequence diagram and the algorithm description for the
"cook next" suggestion feature (`GET /api/kitchen/cook-suggestions`).

| File | Purpose |
|---|---|
| `class-diagram.mmd` | Mermaid source of the class diagram |
| `sequence-diagram.mmd` | Mermaid source of the sequence diagram |
| `mermaid-config.json` | Black-and-white theme so the output matches the existing report figures |
| `class-diagram.svg` / `.png` | Rendered output — **insert the SVG into Word** |
| `sequence-diagram.svg` / `.png` | Rendered output — **insert the SVG into Word** |
| `algorithm-description.md` | Section 4.4 text, with placeholders for extra figures |

## Rendering

Requires Node (via `npx`) and a local Chrome. No global install needed.

```bash
cd docs/diagrams/atc-cook-sequencing
export PUPPETEER_EXECUTABLE_PATH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

# vector output — this is what goes into the report
npx -y @mermaid-js/mermaid-cli -i class-diagram.mmd    -o class-diagram.svg    -c mermaid-config.json -b white --width 2400
npx -y @mermaid-js/mermaid-cli -i sequence-diagram.mmd -o sequence-diagram.svg -c mermaid-config.json -b white --width 2400

# raster preview, only for quick checking
npx -y @mermaid-js/mermaid-cli -i class-diagram.mmd    -o class-diagram.png    -c mermaid-config.json -b white --width 2400 --scale 2
npx -y @mermaid-js/mermaid-cli -i sequence-diagram.mmd -o sequence-diagram.png -c mermaid-config.json -b white --width 2000 --scale 2
```

For a quick edit without the CLI, paste the `.mmd` content into <https://mermaid.live> and export
SVG from there — the same source produces the same drawing.

## Inserting into Word

Word 2016 and later reads SVG natively: **Insert → Pictures → This Device →** pick the `.svg`.
The picture stays vector, so zooming in the PDF keeps the text sharp. Do not paste the PNG into the
report; it is only a preview.

If the diagram is wider than the page, set the picture width to the text width and let Word scale
the height, then place it on a landscape section if it is still too small to read.

## Conventions taken from the existing report figures

The class diagram deliberately copies the style of the diagrams already in Report 7
(`4.3 Detailed Design`):

- **No package or namespace boxes** — the classes are laid out flat.
- **Only two relationship labels**: `uses` (dashed open arrow) and `implements` (dashed hollow
  triangle pointing at the interface). No composition, no aggregation, no free-text labels.
- **Only the `«interface»` stereotype.** Records and static classes are drawn as ordinary classes.
- Cross-cutting services that a handler merely holds (`ICurrentStaff`, `IDateTimeProvider`,
  `IConfigValueService`) appear **only as private fields** of the handler, not as their own boxes —
  exactly as in `Figure 4.3.1.1.1` and `Figure 4.3.1.3.1`. `IDbContext` / `ApplicationDbContext` and
  `ICookTimeEstimator` / `CookTimeEstimator` do get boxes, because their implementation pair is part
  of what the figure documents.
- Member style `+Id: long` and `+Handle(request: Query, ct: CancellationToken) : Task<...>`.
- Entity boxes list the full column set, like the entity boxes in the existing figures.
- White boxes, black borders (`theme: base` in `mermaid-config.json`).

## Layout notes

- The class diagram uses `direction TB` so the drawing reproduces the arrangement of the existing
  report figures: endpoint and handler on the top row, the types they use fanning out below them,
  the interface above its implementation, and the entity boxes spread along the bottom row.
- Mermaid cannot place nodes by coordinate — the arrangement comes from the direction of the
  edges. The two realization edges are therefore declared **interface first**
  (`IDbContext <|.. ApplicationDbContext`, `ICookTimeEstimator <|.. CookTimeEstimator`). Written
  the other way round (`ApplicationDbContext ..|> IDbContext`) the layout engine puts the
  implementation *above* the interface, which is the opposite of the report figures.
- In the sequence diagram every message carries the **real call and its arguments**, copied from the
  source files listed below. Plain-language explanations live in `Note` blocks next to the step they
  explain, so the arrows stay verifiable against the code while the diagram is still readable.
- Mermaid treats `;` as a statement separator, so it must never appear inside a message label.
  That also rules out HTML entities such as `&lt;` — write `List<Row>` directly, which Mermaid
  renders correctly. The operators `&&`, `||`, `=>`, `??` and `<=` are all safe inside a label.
  Use `<br/>` for line breaks instead.
- Participant names are split over two lines (`:GetCookSuggestions<br/>Endpoint`) so the label stays
  inside its box, matching the style of the other sequence diagrams in the report.
- The sequence diagram names the **concrete implementation classes** that actually run at runtime
  (`:Mediator` for MediatR's `ISender`, `:CurrentStaff`, `:ConfigValueService`, `:CookTimeEstimator`,
  `:ApplicationDbContext`), not the interfaces. The class diagram keeps both, since the
  interface-to-implementation relationship is part of what it documents.

## Source of truth

The diagrams describe this code — update them when it changes:

- `Rpom-backend/src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs`
- `Rpom-backend/src/Rpom.Application/Kitchen/CookSuggestions/GetCookSuggestions.cs`
- `Rpom-backend/src/Rpom.Application/Kitchen/CookSuggestions/CookSuggestionScorer.cs`
- `Rpom-backend/src/Rpom.Application/Kitchen/CookSuggestions/CookTimeEstimation.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs`

The measured numbers in §4.4.1.11 come from
`Rpom-backend/tests/Rpom.Application.Tests/Kitchen/AtcReplayHarness.cs`:

```bash
cd Rpom-backend
dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AtcReplayHarness" \
  --logger "console;verbosity=detailed"
```
