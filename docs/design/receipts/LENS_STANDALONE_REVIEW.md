# SPECS 27 standalone scene · review record

The [source project](../../../spectacles/WaykinLens/README.md) belongs to [draft #31](https://github.com/Zero-State-LLC/Waykin/pull/31). Match the draft revision and CI run there before interpreting the checks. [ADR-0006](../../decisions/ADR-0006-standalone-lens.md) records what changed since the [October setup](LENS_BUILD_20261013T064330Z_3de19ae.md). No earlier editor result carries over.

## OBSERVED · source and host checks

| Area | Result | Reproduce from the repository root |
| --- | --- | --- |
| Scene and controller | One world camera, 23 named edit-time objects, nine initially hidden panels, three audio buses, two local prefabs. All 15 input references resolve to the expected types in the serialized data. | **node scripts/lens_hierarchy_diff.mjs** and **node scripts/lens/verify.mjs** |
| SDK boundary | TypeScript compiled the entry point, platform adapters and their imports against the installed Windows Lens Studio 5.26.0 declarations, CommonJS, ES2021, isolated modules. | Add **--studio "C:/Program Files/Snap Inc/Lens Studio"** to the verifier. No editor process is involved. |
| Movement and loop | Strict ES2019 build. Swift Demo fixture, fresh anchors, poor fixes, duplicates, late callbacks, pause, pressure, time and power stops, weak signal, one-movement qualification and a synthetic 30-minute walk. | **spectacles/tests/walk.test.mjs** via the verifier. Run the separate Swift WGS84 comparison and vector jobs as described in the [quickstart](../../../specs/001-spectacles-lira-walk/quickstart.md). |
| Persistence | No Demo writes, no award for a first fix, exactly one award after movement, five memories, failed commit and retry, capacity limits, corruption, newer schemas, interrupted cleanup and cold recovery. | The same suite injects a clock, positions and a store. It checks the stored profile and the next Home. |
| Runtime wiring | The entry point boots against simulated Snap components. Touch, hand ray and direct contact paths exercise live panel targets. The tests cover an absent model, missing materials, pause on disable, tracking loss, animation recovery, cue selection and shutdown. | **spectacles/tests/stage.test.mjs**. The host supplies a flat projection and stub rendering, storage and audio APIs. |
| Battery | Simulated charging and invalid samples do not trigger an end. A reading of 15% gives one four-second warning. At 8% the guard ends once even during pause. Preview skips the device API. | Session tests and a simulated device subscription and teardown. |
| Dawn Lira | 640,444 bytes, 12,368 triangles, 25 joints, at most four weights, one unlit skinned primitive, six animated actions. Rest height 0.72 m. Blender reimport found less than 0.001 mm of model-local ground deviation across 252 sampled frames. | **scripts/lens/export_lira.py** and **scripts/lens/check_rig.py**. Model-local measurements exclude the real floor and headset pose. |
| Artwork | Embedded surface materials and textures, 256 px glyph and shadow, 512 px icon and 1080 × 1440 preview art. | **scripts/lens/surfaces.py** and **spectacles/tests/project.test.mjs** |
| Sound | Nine local 48 kHz PCM16 tracks, seven mono plus stereo quiet shift and Bond milestone. 2,219,520 decoded bytes. FFmpeg measured −18.20 to −17.87 LUFS and a maximum of −3.34 dBTP. No launch or reveal cue. | **scripts/lens/audio.py** and the project tests. File measurements cannot predict audibility outside. |

The Khronos glTF Validator 2.0.0-dev.3.10 returned zero errors, warnings, informational messages and hints for both GLBs. The exporter now places the skin at scene root and the joints under the armature. A Blender comparison across six actions found identical world positions at 1,912,176 vertex samples after accounting for vertex order. Re-export can change vertex order and small shading details. Use the checked-in files for review.

## What the host checks close

The source implements the pure logic and asset tasks in phases 2b and 2c. **session.ts** owns transitions, sample gating, timing, ending and receipts. **feedback.ts** owns pose, placement, mixer and frame pressure. **storage.ts** owns the profile and checkpoint. **panels.ts** owns copy and navigation. These consolidate the file sketches in [the checklist](../../../specs/001-spectacles-lira-walk/tasks.md). **batteryGuard.ts** and its adapter implement T206. The T054 comparison has run on the checked-in graph. A live editor dump remains open.

Spec 001's device and editor tasks retain their acceptance criteria. In particular the source tree alone cannot establish the imported rig, readable panels, capture, peak draw calls, compiled size or a successful runtime permission request.

## NOT_COMPUTABLE · editor Preview

1. Open a disposable copy of **Waykin.esproj** in Lens Studio 5.26.0. Record the opened project version, SPECS target, any conversion, compile diagnostics and generated permissions. No SIK or UI Kit package is required by the source. Expected sensitive capability is precise location only.
2. Compare the pre-play hierarchy to **expected-hierarchy.txt**. Inspect the script bindings, imported clip names, skin, material, camera and audio. Check the version on Home and in the log.
3. Run onboarding. Decline location and try Demo. Confirm the order against the seven Swift ticks, a pause across a scheduled tick, a fresh five-second delay after Resume and a 392 m summary with Bond held. Try End while paused. Confirm the return greeting survives Demo and a restart.
4. Check visual and audio transitions, loss and reacquisition, Reduce Motion, the five-pinch diagnostic panel and all exits. Check that no receipt contains a route. Record Preview and Project Info with the exact revision, including any runtime fallback. Report results on #31.

## NOT_COMPUTABLE · hardware and release

Use [the field protocol](../../../specs/001-spectacles-lira-walk/quickstart.md) for #13. Confirm actual GPS acceptance, permission behavior, wearer safety, near and far input, visible ground contact, interruption, relaunch, sound, thermal behavior, draw budget, power and drain. Use the separate iPhone device protocol for iOS. The [conversion inventory](../../audio/rights/LENS_CONVERSIONS.json) links nine review files to their masters. The release checker reports pending evidence for the 11 masters and no delivery clearance records for the nine conversions. Keep the [audio rights evidence](../../audio/rights/AUDIO_RIGHTS_LEDGER.json) open for owner review before any second-platform distribution. No submission or release is authorized here.
