# Waykin • What Lira remembers

Master design for the iPhone release and shared movement contract · 1 January 2027

Product decision record [ADR-0005](../decisions/ADR-0005-shared-walks.md) · [Build specification](../../specs/002-shared-walks/spec.md) · [Glossary](../../GLOSSARY.md)

## The promise

A walker can put the phone away, stop when they choose, and come back to a companion who remembers one thing they shared. Lira might have stopped to listen or come close when a presence passed. A quiet walk deserves an ending too. The next visit opens with that moment. The walker owes Lira nothing.

The [Solo MVP](../SOLO_MVP_SCOPE.md) asks whether someone wants to walk again tomorrow. That is the product test. Duration, total metres, time looking at the screen and repeated app opens are poor substitutes. Use a small, consented walk study. Ask what the walker remembers before showing the summary, then ask what they would like to do with Lira next time. Record whether they independently choose a second walk. Keep qualitative notes separate from local diagnostics.

## What the audit changed

Evidence is from Zero-State-LLC/Waykin main 2bffdca and draft #26 at 6ac4879. The original repository's #41 and #247 refer to device validation and archive hold. Zero State #13 tracks the physical gate.

| Priority | Observation on the audited revision | Consequence and decision |
| --- | --- | --- |
| P0 | Both run-to-end loops depend on an index that cannot advance while paused. #25 fixed only the Swift controller in the draft. | Disable the control while paused. Check progress before every observable side effect. Keep End available. |
| P0 | The app can receive a late location failure after a Demo starts. Failure copy lives on Home and the live screen treats any non-live state as Demo. | One active source at a time. Scope callbacks to a real request or walk. Show recovery where the walker is. |
| P0 | The real end path awards one point with zero samples. Demo writes a completed session to the same history. | Commit only real movement. Preserve earlier records. Separate source from the chosen walk style. |
| P0 | The model publishes Bond before the write. A second read for the count can turn a successful save into a reported failure. | Commit first, publish once. A diagnostics read cannot redefine the outcome. No false saved state on ephemeral storage. |
| P0 | On the draft, step 11 produces 2.223901604670658 m/s in TypeScript and 2.2263898158654714 in Swift. | Use matched WGS84 on both targets. Verify exact Swift replay, including distance and the derived speed. |
| P1 | Home shows the newest record regardless of source. The clothing picker precedes the invitation to walk. | Establish identity, last real moment and next action before cosmetic choices. |
| P1 | Automatic suspension omits the manual pause clock adjustment. AR failure is legible principally to operators. | Freeze displayed time, reacquire a fresh anchor and explain the camera fallback in ordinary language. |
| P1 | Main CI includes an empty test step. Its vector job and the two badges do not demonstrate a native session. | Exercise the actual package, native app and UI targets. Prove receipt and local store behavior independently. |

These are source observations except for the reproduced numerical failure. No walk, device or product outcome follows from a code inspection.

## Decisions from the Pocock interview

| Decision | Resolution | What it rules out |
| --- | --- | --- |
| Which experience leads? | iPhone first. SPECS 27 follows. | A glasses requirement for walkers |
| Why return? | One true shared moment from the last saved real walk | A streak, a leaderboard or a fabricated encounter |
| Where should the build land? | Public Zero State issue and draft PR with Mac CI | Merge, archive, publication to a store or deployment |
| What counts? | One accepted moving segment. No additional time or distance goal. | A fix alone or a reward for opening the app |
| How does Lira greet me? | Recall on Home, with AR by choice and visual and audio continuity | Automatic camera prompts or nagging |
| How broad is this build? | Build the standalone scene alongside the phone journey and verify shared distance | Calling a port a working Lens scene |
| What about changed threshold decisions? | Adopt shared WGS84 in the draft, retain history and thresholds, demand exact replay | Tolerance expansion or rewriting history |

## The experience, screen by screen

### 1. Meet again

Open on the selected form of Lira. The first visit has one small invitation. On return the heading “Last walk together” introduces the latest eligible memory, including after relaunch. Keep the actual sentence visible and readable aloud. The first action is Begin Walk. Demo Walk is a visibly secondary preview. Form, journal and settings remain reachable without stepping through a session. A legacy Demo may still be in the journal. It must never be chosen for the greeting.

### 2. Leave together

Preparation explains why the phone needs location during a real walk. Distinguish asking, waiting for signal and actually moving. If access is denied, give a local explanation and a way to try Demo without another request. If the provider fails mid-walk, clear the live presentation and offer a fresh start. Discard late callbacks after switching mode. Do not infer permission from a successful Health request.

### 3. Stay present

Movement alone advances the world. Keep the existing seeded event rules and bounded pressure. The screen conveys a single current behavior, status in words, and large Pause or Resume and End controls. AR is an invitation to see Lira when the walker chooses. Denial or unsupported hardware must leave the same session accessible. Use the existing Echo palette, illustrated Lira states, semantic cues and system type scaling. Frame the authored portrait inside the orbit. Keep state words dark on light backgrounds and light on dark ones. Place Lira’s name and Bond together and use the form glyphs as selectors. Never make color, hearing or camera access the only way to understand a state. Do not instruct the walker to speed up, pursue a heading or keep the phone raised.

A manual pause stays paused. An interruption suspends the visible clock too. Resume starts with a fresh anchor, without credit for movement during the gap. Demo has its own scripted timeline. Its pause freezes all seven beats, sound requests, map updates and receipt counters.

### 4. End without pressure

| End condition | What appears | Durable effect |
| --- | --- | --- |
| Scripted preview | Demo label, story and simulated measures, explicit preview explanation | None |
| No accepted moving segment | Quiet goodbye with a signal explanation and no missed-goal language | None |
| Qualifying real walk | One real moment first, then supporting time, distance and save status | Atomic memory and +1 Bond |
| Durable store unavailable or write fails | A legible, unsaved ending. Preserve the prior relationship. | No successful save claim |
| Count refresh fails after commit | Keep the saved ending. Diagnostics can refresh later. | Exactly the original commit |

A walker can always leave the summary. A duplicate End cannot add a second memory or replay the milestone. When the screen returns Home, it reads the last successful physical walk. No retention of raw points, camera images, health samples or event logs for this feature.

## How a moment is chosen

Use facts already emitted by the walk. A release after pressure, a Bond moment, Lira drawing close, pausing to listen or moving ahead can each carry a sentence. Select a single truthful moment. A quiet walk gets its own plain line. Never infer a place, motive, medical state, danger or memory from coordinates. A selected form changes the illustration only. Keep one copy of the final text in the existing completed-session record. A presentation can recall it without rerunning the generator or querying a service.

## Architecture and failure boundaries

Physical provider → integrity and shared distance → accepted movement → existing world, events, Lira and sound → phone completion → atomic local write → summary and next Home.

The Swift engine owns accepted distance. The app decides whether this session is eligible to be saved and projects a sentence from semantic facts. SwiftData owns the commit. Camera, maps, diagnostics, health context and audio cannot qualify a walk. The TypeScript port consumes Swift-exported vectors. Its generated Lens copy has no independent edits. Keep the existing numerical research isolated as historical evidence.

**Review the boundaries before each extension.** A new activity needs movement integrity and its own field evidence. Another rendering target consumes the same semantic state. A different relationship rule needs a forward-only decision for existing history. New personal data needs an explicit retention rationale. The current design requires no network, account, generative service, location archive, new companion, currency or additional persistent metric.

## Walking with glasses

The [SPECS scene](../../spectacles/WaykinLens/README.md) gives a new walker a short introduction and a practice walk before any request for location. A returning walker sees one saved moment, can review up to five and can change Reduce Motion. Home always offers a route into practice. During a walk the HUD keeps Pause and End within one action. In a quiet stretch Lira stays beside the walker. After an interruption, recovery offers to keep an eligible walk or discard it. A failed save never claims a Bond increase.

The phone and glasses share movement, event meaning and memory selection. Each keeps its own local journal. The glasses use three audio channels and a pooled world panel. Pinch targeting is primary, with direct contact on supporting runtimes. The assumed ground is 1.45 m below the head. See [ADR-0006](../decisions/ADR-0006-standalone-lens.md) for the native controls and the [build record](receipts/LENS_STANDALONE_REVIEW.md) for the evidence behind this decision.

## Release evidence

1. After installing the locked TypeScript dependencies, run **node scripts/check_shared_distance.mjs** on a Mac. Compare the generated Lens ES2019 helper to the Swift shipping implementation at both optimization levels on 60,175 coordinate pairs. Replay Swift debug and release outputs, all six vector families and TypeScript source compiled for ES2019. Include awkward latitudes, the antimeridian, threshold edges, rejection, pause and reset. Preserve the numeric migration report.
2. Verify app-model outcomes for preview, no movement, an eligible walk, denial, interruption, idempotence, store failure and reopening. Exercise the phone UI in the simulator. Check text scaling, labels and escape paths with camera unavailable.
3. On the exact candidate build, observe the authored Ember Fox replacing its fallback. Then repeat daylight walks with and without AR, with interrupted audio, poor signal and optional Health access. Follow [the physical protocol](../PHYSICAL_DEVICE_WALK_VALIDATION.md) and [field protocol](../FIELD_TEST_PROTOCOL.md). Pair privacy-filtered receipts with manual observations.
4. For SPECS 27, run the same vectors in the editor and on hardware, inspect the saved scene and adapters, and complete the separate Lens acceptance matrix. The phone may be reviewed independently. Release of either target requires its own evidence.

**No release claim** follows from the design, a green build or a simulator. The next investment depends on observed readability, reliable local saves and voluntary return.
