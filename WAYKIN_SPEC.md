# Waykin Current Product Specification

## Status

- Maturity: `CURRENT`
- Authority: `BINDING`
- Implementation status: `PARTIAL`
- Approved scope: `true`
- Spec revision: 2026-10-11 — ADR-0004 adds Snap Spectacles as an approved, non-mandatory target.

## Product Contract

Waykin is an AR-designed adaptive walking experience in which one persistent companion, Lira, and one bounded pursuit-pressure state respond to how the user moves. Movement is gameplay authority; AR is the primary designed session surface when capability allows, with audio, 2D presence, map, and HUD as supporting presentation channels.

The current product is a solo-developer MVP vertical slice. Complexity belongs in deterministic data and configuration, not in additional platforms or generalized systems.

## Shared walks • ADR-0005

iPhone leads delivery. [Shared walks](specs/002-shared-walks/spec.md) governs new completions. One accepted moving segment qualifies a real walk for one local memory and +1 Bond on commit. An empty walk or Demo leaves durable product state unchanged. Home recalls the most recent qualifying real memory. Keep AR available by choice. Movement uses the same WGS84 inverse in Swift and TypeScript with exact replay. Existing history and thresholds remain intact. See [ADR-0005](docs/decisions/ADR-0005-shared-walks.md) and the [master design](docs/design/SHARED_WALKS_MASTER_DESIGN.md).

## Approved MVP Systems

1. Movement integrity and Movement Engine
2. World State and deterministic Event Generator
3. Lira Companion Runtime
4. Bounded Pursuit State
5. AR Presentation Contracts and milestone-scoped app adapters
6. Semantic Audio Experience
7. Local Bond and concise Session Memory persistence
8. Privacy-filtered local field-test receipts

## Binding Invariants

- Walking is the launch activity.
- Lira is the single canonical companion.
- Bond is the single persistent progression metric.
- Pursuit is bounded pressure, not a generalized enemy framework.
- Seeded behavior must remain reproducible.
- `WaykinCore` must not gain **new** dependencies on ARKit, RealityKit, SwiftUI, MapKit, or audio filenames. Existing isolation baseline exceptions (today: SwiftData persistence + CoreLocation sample adapter seams checked by `scripts/check_core_framework_isolation.sh`) are grandfathered only; do not expand them without an explicit issue.
- AR, audio, 2D, map, and HUD adapters may realize semantic state but may not become alternate gameplay authorities.
- AR is the primary designed session surface on capable devices; a walk must remain safe and completable when AR is denied, unavailable, or degraded.
- Semantic audio remains required supporting presentation for presence, pocket use, accessibility, and safety.
- Physical-device behavior is not validated without direct device evidence.
- Safety, pause, and stop behavior take precedence over dramatic pressure.

## Explicitly Excluded or Deferred

The following are not authorized by this specification:

- Backend infrastructure, accounts, authentication, or cloud save
- Multiplayer or social graphs
- Marketplace, creator tools, or creator SDK
- Generalized narrative engine
- Generalized AI Director
- Economy or LiveOps systems
- Generative AI runtime
- Mandatory AR glasses or wearable dependency for the iOS product (a standalone Snap Spectacles Lens is authorized by ADR-0004; other glasses or wearable integrations remain excluded)
- Expansion to run, cycle, hike, or climb before walking is proven

Detailed future documents may guide seams. They do not authorize implementation.

## Target Platform (ADR-0004)

- iOS is the reference implementation. Swift `WaykinCore` is the gameplay source of truth and the only producer of parity test vectors.
- Snap Spectacles is an approved, non-mandatory target. The MVP is the standalone Lens "Lira Walks With You", specified in `specs/001-spectacles-lira-walk/`.
- The Lens uses `packages/waykin-core-ts`, a TypeScript port that must match Swift vectors bit-exactly and must not import Lens APIs.
- The Spectacles MVP excludes HealthKit, Mobile Kit or iPhone sync, the map, Snap Cloud, and multiplayer.
- All binding invariants apply to the Lens. Device behavior remains `NOT_COMPUTABLE` without device receipts.

## Validation Contract

```bash
make build
make test
make validate
git diff --check
```

Run `make validate-simulator` for simulator-visible changes. Use the applicable physical-device protocol for GPS, device audio, AR tracking, interruption recovery, thermal, or battery-sensitive behavior.

## Evidence Vocabulary

- `OBSERVED`: directly verified in code, command output, or device evidence.
- `INFERRED`: conclusion derived from observed evidence.
- `NOT_COMPUTABLE`: required evidence is unavailable.
