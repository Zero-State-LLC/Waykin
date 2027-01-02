# Shared walks with Lira

## Problem Statement

A walker should return to something that actually happened with Lira. A preview, an empty start or a failed save can currently look like a lasting shared walk. A paused preview can stall. The two movement implementations also disagree on derived speed.

## Solution

Let iPhone lead. Bring back one real moment on Home, make Demo a clearly marked preview, and allow a walker to stop without a penalty at any time. Share one deterministic distance model with the standalone SPECS 27 core.

## Standalone scene amendment

Deliver the [standalone project](../../spectacles/WaykinLens/README.md) with a world camera, Dawn rig, audio, onboarding, practice, live walk, pause, end, recovery, summary and memories. Verify scene references, actual asset budgets, the pure loop, platform interfaces and restart behavior. Use [ADR-0006](../../docs/decisions/ADR-0006-standalone-lens.md) for scope and the [build record](../../docs/design/receipts/LENS_STANDALONE_REVIEW.md) for the exact editor and hardware checks. A successful host replay cannot close a native Preview check.

## User Stories

1. As a new walker, I want to meet Lira and see Begin Walk first so I know how to start.
2. As a returning walker, I want the latest saved real moment on Home so the relationship carries across launches.
3. As a walker with old history, I want earlier records preserved so an upgrade cannot take away Bond.
4. As a curious visitor, I want Demo without location so I can preview the full story privately.
5. As a visitor, I want the summary to identify simulated movement so I know why nothing was added to my journal.
6. As a visitor, I want a paused Demo to stay still so that fast-forward cannot freeze the app or duplicate sound.
7. As a walker waiting for permission, I want one request at a time so I cannot accidentally start two sessions.
8. As a walker who declines location, I want an explanation and Demo on the current screen so I can continue.
9. As a walker who loses location, I want a clear exit so I never find myself in unexplained Demo controls.
10. As a walker switching modes, I want stale callbacks ignored so a prior request cannot interrupt the new session.
11. As a walker, I want to open AR by choice so camera access stays under my control.
12. As a walker without usable AR, I want a clear way back to Lira on screen and in sound so the walk can continue.
13. As a walker who pauses or takes a call, I want the displayed clock to exclude the gap so it reflects the walk.
14. As a walker returning from a pause, I want a fresh anchor so the gap never becomes movement.
15. As a walker who stops early, I want a gentle ending without a quota so I can choose when to stop.
16. As a walker with no confirmed movement, I want a truthful unsaved ending so a first fix alone cannot earn Bond.
17. As a walker who moves briefly, I want one memory and one Bond point so even a short walk counts.
18. As a walker with a quiet session, I want a truthful quiet memory so an encounter is never fabricated.
19. As a walker, I want to end from AR or the main controls only once so a double tap cannot duplicate a save.
20. As a walker whose save fails, I want the prior Bond preserved and a clear warning so I know what survived.
21. As a walker, I want a count refresh failure kept separate from the save so a successful memory remains mine.
22. As a walker using larger text or VoiceOver, I want legible source, status and controls so I can complete the journey without relying on color or sound.
23. As a privacy-conscious walker, I want concise local memories so neither route nor health data becomes a journal.
24. As a walker using either device, I want the same sample sequence to have the same movement decisions so gameplay does not depend on platform geometry.
25. As a maintainer, I want exact Swift replay, including hard geometry and thresholds, so I can detect future drift.
26. As a release reviewer, I want build evidence separated from physical evidence so a simulator cannot lift an outdoor hold.

## Implementation Decisions

- Use the existing real and Demo controllers, presentation tokens, semantic event history, local completion repository and receipt observer. Allow one source at a time. Stop and pause outrank all presentation.
- A real segment qualifies only when the existing processor contributes positive moving distance. Preserve all thresholds. No additional minimum. Never qualify a preview, anchor, stationary sample, rejected point or paused displacement.
- Select a factual sentence from the real session. Store it with the existing physical scenario identifier. Filter Home to positive-distance physical completions, newest first. Leave prior awards and the existing storage schema intact.
- Hold real relationship changes until the completion commits. Keep the prior state on failure. Expose saving, saved, unsaved, preview and no-movement states. Keep receipt outcomes truthful. Make no new data collection.
- Replace platform distance and the spherical approximation with the port's existing matched WGS84 inverse in both languages. Use the same model in the public distance helper. D-100's distance tolerance becomes zero. Retain the historical research, attribution and old migration results. Compare full movement results. Swift alone exports new fixtures.
- Update native tests that expressly specified Demo awards or an empty-start award to assert the accepted new behavior. Preserve equivalent durable-write and relaunch coverage using real accepted samples. For known metre inputs use independently specified WGS84 geometry and retain the precision checks.

## Testing Decisions

Exercise public outcomes. Follow the existing controller and movement tests for pause, first fix, stationary, rejection and fresh anchor. Exercise the app model with the existing fake provider, clock, persistence gateway and receipt store. Observe summary state, actual durable reads, duplicate End, failed saves and reopening. Exercise simulator UI through user controls, including Demo pause, Home and camera fallback. Validate Swift debug and optimized exports, all six fixture families, ES2019 typecheck, isolation and generated Lens sync. No assertion relaxation. Repeated physical walks, real camera, audible cues, battery and consumer Lens execution require matched hardware evidence.

## Out of Scope

No merge, release, TestFlight upload, device claim or publishing pipeline. No other activity, account, network service, route archive, event retuning, AR anchoring rewrite or historical data migration.

## Further Notes

This review integrates the earlier #26 work for #23, #24, #25 and #27. Keep that draft untouched. Zero State #13 and upstream #41 and #247 remain independent physical and archive gates. The numerical migration may change future borderline decisions. The prior 264 changes in 172,032 synthetic steps are a regression-study result, not an estimate of outdoor frequency.
