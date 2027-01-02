<p align="center">
  <img src="docs/assets/waykin-hero.svg" alt="Waykin concept art: a walker and luminous companion moving through a mountain valley at dawn" width="100%">
</p>

<p align="center">
  <a href="docs/README.md"><img alt="Documentation" src="https://img.shields.io/badge/Documentation-Browse-43C7B8"></a>
  <a href="ARCHITECTURE.md"><img alt="Architecture" src="https://img.shields.io/badge/Architecture-Explore-14372F"></a>
  <a href="WAYKIN_SPEC.md"><img alt="Product specification" src="https://img.shields.io/badge/Product_Spec-Read-F4B860"></a>
  <a href="#quick-start"><img alt="Quick start" src="https://img.shields.io/badge/Quick_Start-Build-0A84FF"></a>
  <a href="docs/canonical/CURRENT_CAPABILITY_MATRIX.md"><img alt="Capability matrix" src="https://img.shields.io/badge/Capability_Matrix-View-7168A6"></a>
</p>

<p align="center">
  <a href="docs/PHYSICAL_DEVICE_WALK_VALIDATION.md"><img alt="Validation" src="https://img.shields.io/badge/Validation-Protocols-C7613A"></a>
  <a href="CONTRIBUTING.md"><img alt="Contributing" src="https://img.shields.io/badge/Contributing-Guide-F4B860"></a>
  <a href="AGENTS.md"><img alt="Agent guide" src="https://img.shields.io/badge/Agent_Guide-Read-7168A6"></a>
  <a href="ROADMAP.md"><img alt="Roadmap" src="https://img.shields.io/badge/Roadmap-Explore-89938D"></a>
  <a href="docs/governance/DOCUMENT_AUTHORITY.md"><img alt="Document authority" src="https://img.shields.io/badge/Authority-Resolve-0B1020"></a>
</p>

<p align="center">
  <a href="https://github.com/Zero-State-LLC/Waykin/actions/workflows/ci.yml"><img alt="Waykin CI" src="https://github.com/Zero-State-LLC/Waykin/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <img alt="Version" src="https://img.shields.io/badge/version-0.9.0-43C7B8">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white">
  <img alt="Platform iOS" src="https://img.shields.io/badge/platform-iOS-0A84FF?logo=apple&logoColor=white">
  <a href="LICENSE"><img alt="Proprietary — Zero State" src="https://img.shields.io/badge/license-Proprietary-334155"></a>
</p>

<p align="center">
  <strong>An AR-designed adaptive walking experience.</strong><br>
  You move. Lira moves with you. The world responds. Bond grows.
</p>

> **Concept visual.** The hero communicates product direction and is not evidence of implemented application graphics or AR functionality. See [`docs/assets/BRAND_GUIDE.md`](docs/assets/BRAND_GUIDE.md).

---

## Shared walks

Start with the [master design](docs/design/SHARED_WALKS_MASTER_DESIGN.md), [implementation spec](specs/002-shared-walks/spec.md) and [review status](docs/handoff/NEXT.md). iPhone leads. A real moving segment qualifies a walk. Demo and empty walks leave the journal and Bond untouched. The [standalone SPECS Lens](spectacles/WaykinLens/README.md) shares distance and memory rules with Swift. Its journal stays on the glasses. See the [build record](docs/design/receipts/LENS_STANDALONE_REVIEW.md) for editor and hardware checks.

## Why Waykin?

Waykin transforms an ordinary walk into a shared journey with a persistent digital companion. Rather than reducing movement to scores or competition, it focuses on **presence, relationship, discovery, tension, and memory**.

A walk produces semantic world state. That state generates bounded events. Events shape Lira, pursuit pressure, audio cues, session memories, and Bond—without requiring a backend or generative-AI runtime.

The launch product remains intentionally small enough for one developer to understand, test, and ship.

## Core Experience

| | Pillar | Current contract |
|---|---|---|
| 🚶 | **Real movement** | Walking is the launch activity and primary gameplay input. |
| ✨ | **AR companion presence** | Lira is the single companion and AR is her primary designed session surface when capability allows. |
| 🌎 | **Adaptive world** | Seeded events emerge from movement, context, familiarity, energy, and pressure. |
| 🎧 | **Supporting semantic audio** | Audio preserves presence, discovery, pressure, transition, accessibility, and pocket-safe continuity. |
| 🏃 | **Bounded pursuit** | Tension exists without punishment, coercion, or an enemy-platform expansion. |
| ❤️ | **Bond** | One persistent progression measure represents the relationship with Lira. |

The binding product contract is [`WAYKIN_SPEC.md`](WAYKIN_SPEC.md). Future-state documents do not authorize implementation unless promoted through the repository’s governance process.

## Current Product Loop

```text
Home
  → Begin Walk (real) / Demo Walk
  → Active Session
  → Session Summary
  → Memory
```

Demo Mode runs the same deterministic loop without physical movement or location permission.

## Current MVP

| Capability | State | Evidence boundary |
|---|---|---|
| Walking session loop | ✅ Implemented | Package and native tests |
| Lira companion runtime | ✅ Implemented | Deterministic runtime tests |
| Bond progression | ✅ Implemented | Local persistence tests |
| Semantic audio cues | ✅ Implemented | Device playback still requires direct evidence |
| Deterministic Demo Mode | ✅ Implemented | Package-testable |
| Local session memories | ✅ Implemented | Concise, privacy-bounded facts |
| Real-walk Core Location wiring | 🟡 Validation | Outdoor GPS requires device receipts (#41) |
| AR app adapter (MVP) | ✅ Implemented (frozen) | Presentation-only; outdoor tracking PARTIAL / re-walk (#41) |
| Packaged companion (Ember Fox) | ✅ Implemented (#246) | Async load + procedural fallback + live replace; device outdoor evidence still open |
| Path progress + session map | ✅ Implemented | Semantic path, not navigation-grade |
| HealthKit read enrichment | ✅ Implemented | Soft context; physical HK evidence open |
| Multiplayer, marketplace, LiveOps | 🔒 Deferred | Outside current scope |
| Generalized AI Director | 🔒 Future reference | Not current implementation authority |

See the complete [`Current Capability Matrix`](docs/canonical/CURRENT_CAPABILITY_MATRIX.md). AR redesign planning (supporting only): [`AR Product Redesign Map`](docs/design/AR_PRODUCT_REDESIGN_MAP.md) · long-term [`North Star`](docs/design/PRODUCT_VISION_NORTH_STAR.md) · [`MVP → Vision Ladder`](docs/canonical/MVP_TO_VISION_LADDER.md).

## Quick Start

### Requirements

- macOS with a compatible Xcode installation
- Swift 6 toolchain
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- An iOS Simulator for simulator validation

### Build and Validate

```bash
git clone https://github.com/Zero-State-LLC/Waykin.git
cd Waykin

make build
make test
make validate
make validate-simulator
python3 Tools/version.py check
```

`make validate-simulator` targets `iPhone 17 Pro` by default. Override it with:

```bash
WAYKIN_SIMULATOR_NAME="iPhone 17 Pro" make validate-simulator
```

### Run the Deterministic Demo

```bash
make demo
```

## Runtime Architecture

<p align="center">
  <img src="docs/assets/runtime-architecture.svg" alt="Waykin runtime architecture from movement through world state, events, Lira, audio, memory, and Bond" width="100%">
</p>

`WaykinCore` owns semantic gameplay truth. SwiftUI, MapKit, SwiftData, Core Location, AVFoundation, ARKit, and RealityKit remain adapters or presentation concerns.

The core knows semantic state and semantic audio cue kinds. It does not know UI layout, asset filenames, route-provider details, AR entities, or platform persistence implementation.

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for ownership, dependency direction, AR boundaries, and deferred seams.

## Implemented Surface

- Deterministic walking-session state machine
- Real-sample movement integrity processing
- Seeded, weighted, cooldown-aware event generation
- Lira companion runtime
- Bounded pursuit state
- Seven semantic audio cue kinds
- App-target `AVAudioPlayer` adapter with safe-silence fallback
- SwiftData persistence for Bond and concise session memories
- Deterministic Demo Mode
- When-In-Use Core Location wiring for physical-device walks
- Privacy-filtered local field-test receipts
- Platform-neutral AR presentation contracts

Compatibility values for running, cycling, hiking, and climbing may remain in source models, but **walking is the only current product activity**.

## Scope Boundaries

Waykin does **not** currently include:

- Accounts, authentication, or backend infrastructure
- Multiplayer or social graphs
- Marketplace or creator systems
- Generative-AI runtime behavior
- Generalized narrative engines
- LiveOps, currencies, inventory, or skill trees
- Wearable dependence
- AR-glasses dependence
- Live weather integration

Future-state specifications are reference material until promoted through an accepted issue, architecture review, and—when necessary—an ADR. See [`DOCUMENT_AUTHORITY.md`](docs/governance/DOCUMENT_AUTHORITY.md) and [`SPEC_PROMOTION_PROCESS.md`](docs/governance/SPEC_PROMOTION_PROCESS.md).

## Safety and Privacy

Legal and safety documents live under [`docs/legal/`](docs/legal/README.md) (Privacy, Terms, Safety brief, Notices). Source code is **proprietary — property of Zero State** ([LICENSE](LICENSE)).

- Waykin is not safety equipment or medical advice.
- Location is requested only during an active real walk.
- Demo Mode requires no location permission.
- Pause and stop behavior remain available.
- Pursuit must never pressure a user to continue through distress or unsafe conditions.
- Memories are concise deterministic facts, not precise route archives.
- Field receipts exclude coordinates and personal memory text, retain at most 20 files, and never upload automatically.
- First-run onboarding includes a safety acknowledgment; Settings → Legal can reopen notices.

## Validation Status

Workflow badges report the current `main` branch state. Re-run locally:

```bash
make validate          # package + generation + native app build
make test              # Swift package tests (count changes over time)
# optional: make validate-simulator
```

| Layer | Command or protocol | How to read |
|---|---|---|
| Swift package | `make build` / `make test` | CI + local; counts are not frozen in this table |
| Canonical harness | `make validate` | Required before merge claims |
| Simulator UI | `make validate-simulator` / UITests | Sim evidence only |
| Outdoor AR (historical) | Device receipt 2026-07-20 | **PARTIAL** — continuity/audio notes; not GPS FAIL |
| Outdoor COH PASS | Issue #41 re-walk on tip SHA | Open until daylight device evidence |

Do not claim GPS, outdoor audio loudness, battery, thermal, outdoor usability, interruption recovery, or outdoor AR quality without direct device evidence on a named build.

## Versioning and release

Waykin uses semantic versioning. Current cut: **`0.9.0`** (build from `BUILD`).

| Artifact | Role |
|---|---|
| `VERSION` / `BUILD` | Single source of truth |
| `App/Info.plist` + `project.yml` | iOS marketing version + build |
| [`CHANGELOG.md`](CHANGELOG.md) | Release history |
| [`docs/VERSIONING.md`](docs/VERSIONING.md) | Bump policy and commands |
| [`docs/SHIP_CHECKLIST.md`](docs/SHIP_CHECKLIST.md) | TestFlight / App Store gates |

```bash
python3 Tools/version.py show
python3 Tools/version.py check
python3 Tools/version.py bump patch
```

## Roadmap

**Snap Spectacles.** ADR-0004 approves a standalone Spectacles Lens, "Lira Walks With You." It runs `packages/waykin-core-ts`, a TypeScript port of `WaykinCore` that must match Swift-exported test vectors. The iOS app remains the reference implementation. See `docs/decisions/ADR-0004-snap-spectacles-target.md` and `specs/001-spectacles-lira-walk/`.

Waykin progresses by proving one bounded layer before promoting the next:

1. **Physical loop proof** — outdoor GPS, audio audibility, and interruption evidence (#41).
2. **AR outdoor evidence** — re-walk continuity + COH after code mitigations (app-target AR already frozen for engineering).
3. **Experience tuning** — outdoor balance of produced cues and event weights from device receipts (engineering tones already replaced).
4. **Future systems** — Watch / AI Directors only through explicit promotion after MVP evidence gates.

See [`ROADMAP.md`](ROADMAP.md) for milestones, status labels, and promotion gates. Ship readiness: [`docs/SHIP_CHECKLIST.md`](docs/SHIP_CHECKLIST.md).

## Repository Guide

```text
Waykin/
├── App/                  iOS presentation and platform adapters
├── AppTests/             Native app tests
├── Sources/WaykinCore/   Platform-neutral semantic runtime
├── Tests/                Swift package tests
├── docs/                 Documentation, evidence, governance, and assets
├── scripts/              Canonical validation harnesses
├── WAYKIN_SPEC.md        Binding product contract
├── ARCHITECTURE.md       System ownership and dependency direction
├── AGENTS.md             Coding-agent operating contract (`CLAUDE.md` is a thin pointer here)
├── intent/               Intent template for non-trivial work; then spec.md / plan
├── CONTRIBUTING.md       Human collaboration workflow
└── ROADMAP.md            Evidence-gated product progression
```

### Where to Start

1. Read [`WAYKIN_SPEC.md`](WAYKIN_SPEC.md).
2. Read [`ARCHITECTURE.md`](ARCHITECTURE.md).
3. Open the [`Documentation Portal`](docs/README.md).
4. Contributors read [`CONTRIBUTING.md`](CONTRIBUTING.md).
5. Coding agents also read [`AGENTS.md`](AGENTS.md) (`CLAUDE.md` is a thin pointer there). Non-trivial work starts with [`intent/`](intent/README.md).

## Contributor Flow

<p align="center">
  <img src="docs/assets/contributor-flow.svg" alt="Waykin contributor workflow from issue through branch, implementation, validation, draft pull request, review, and merge" width="100%">
</p>

Every pull request states its authority context, allowed and frozen systems, validation evidence, device-evidence status, risk, and rollback path.

## Documentation Portal

| Area | Start here |
|---|---|
| Product | [`WAYKIN_SPEC.md`](WAYKIN_SPEC.md) · [`SOLO_MVP_SCOPE.md`](docs/SOLO_MVP_SCOPE.md) · [`ROADMAP.md`](ROADMAP.md) |
| Engineering | [`ARCHITECTURE.md`](ARCHITECTURE.md) · [`CURRENT_CAPABILITY_MATRIX.md`](docs/canonical/CURRENT_CAPABILITY_MATRIX.md) |
| Validation | [`KNOWN_LIMITATIONS.md`](KNOWN_LIMITATIONS.md) · [`PHYSICAL_DEVICE_WALK_VALIDATION.md`](docs/PHYSICAL_DEVICE_WALK_VALIDATION.md) · [`FIELD_TEST_PROTOCOL.md`](docs/FIELD_TEST_PROTOCOL.md) |
| Collaboration | [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`AGENTS.md`](AGENTS.md) · [`intent/`](intent/README.md) |
| Governance | [`DOCUMENT_AUTHORITY.md`](docs/governance/DOCUMENT_AUTHORITY.md) · [`SPEC_PROMOTION_PROCESS.md`](docs/governance/SPEC_PROMOTION_PROCESS.md) · [`MASTER_PACK_INDEX.md`](docs/governance/MASTER_PACK_INDEX.md) |
| Visual identity | [`BRAND_GUIDE.md`](docs/assets/BRAND_GUIDE.md) |

Browse the complete [`Waykin Documentation Portal`](docs/README.md).

## Contributing

Waykin uses issue-scoped branches, small draft pull requests, explicit scope boundaries, and evidence-backed validation.

Start with [`CONTRIBUTING.md`](CONTRIBUTING.md). Coding agents must also read [`AGENTS.md`](AGENTS.md) before modifying the repository.

## License

**Proprietary** — Copyright (c) 2024–2026 **Zero State** / **Zero State LLC**.  
All rights reserved. Waykin is the property of Zero State. No open-source license is granted.

See [`LICENSE`](LICENSE) and [`docs/legal/`](docs/legal/README.md). Contact Zero State for commercial licensing.


## License

Copyright © 2026 Zero State LLC. All Rights Reserved. Licensed under the Zero State Proprietary License v1.0. See [`LICENSE`](LICENSE).

Third-party components remain subject to their respective licenses.

Skill source selection, migration and safe checks: [SKILL_PROVENANCE.md](SKILL_PROVENANCE.md).
