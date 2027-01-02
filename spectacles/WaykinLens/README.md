# Waykin for SPECS

Open **Waykin.esproj** in an isolated Lens Studio project folder. The project targets SPECS and contains its own scene, controller, Dawn Lira, interface surfaces and nine audio cues. No phone app, online service, model download or Lens package installation is part of this design. The project source uses the pinned [SPECS sample](https://github.com/specs-devs/samples/tree/110a145b6572a17fa94d86f18b76047278014729/Specs%20Base%20Template) serialization. Expect a project-format update on first open.

**Draft for review.** The native boundary was checked with the Lens Studio 5.26.0 Windows declarations. The saved source graph and host checks do not establish editor import, hardware compatibility or publishing readiness. See the [build record](../../docs/design/receipts/LENS_STANDALONE_REVIEW.md) and [design decision](../../docs/decisions/ADR-0006-standalone-lens.md). The earlier 5.24.1 editor receipt predates this project.

## First minute

1. Start Preview with the SPECS target. On the introduction, choose **Continue**. Review the permission explanation and safety message. Acknowledgment is silent.
2. Choose **Demo Walk**. No location service is created. Expect a new moment every five seconds, including a distant presence, pressure, release and a shared motif. Pause freezes progress. Resume gives you five seconds before the next moment. **End** also works while paused.
3. After seven moments and a final five seconds, the summary shows 392 m and **Bond held**. Choose **Done**. The practice story cannot replace a saved walk.
4. **Begin Walk** requests location. Allowing a position establishes an anchor. At least one accepted segment that adds distance is required to save a memory. A quiet walk counts. On a denied request or a 30 s timeout, Demo remains reachable.
5. Use **Memories** to browse the last five eligible entries, change Reduce Motion or replay onboarding. Pinch the version label five times within three seconds on Home to inspect recent disposition and event labels. The debug page omits coordinates.

On a device, the Lens checks battery at the start of a walk and when the reading changes. Below or at 15% without a charger it shows one four-second warning. At 8% or lower it ends the walk. Only an eligible real walk can earn Bond. Editor Preview skips battery readings.

Controls use a tracked hand ray and pinch. Direct fingertip contact is available on runtimes with hand-interactor state. A mouse or touch in editor Preview projects onto the same buttons. The **Waykin** script on **WaykinRoot** has 15 serialized inputs. Three pooled audio buses are foreground, ambient and moment. The preview camera looks down local −Z. Positions are centimetres at the scene boundary and metres in the placement math.

## Reproduce the checks

Run from the repository root with Node 22 or later. The ZIP contains the project. Use the full repository to reproduce the checks.

```sh
npm ci --prefix packages/waykin-core-ts
bash scripts/sync_core_ts.sh --check
node scripts/lens/verify.mjs
```

For Windows, include the installed editor’s SDK in the last command.

```powershell
node scripts/lens/verify.mjs --studio "C:/Program Files/Snap Inc/Lens Studio"
```

The verifier runs the scene comparison, asset and input checks, ES2019 logic build, Swift fixture replay, synthetic sensor and storage tests, and presentation tests with simulated components. The optional flag typechecks the actual entry point and every import with Snap’s declarations. A failing command returns an error. Use **node scripts/lens_hierarchy_diff.mjs path-to-export.json** to compare the clean edit-time object tree. Supply a JSON array of roots with name and children, or an object with a roots array.

## Where to change behavior

| Area | Owner |
| --- | --- |
| Assembly and lifecycle | Assets/Scripts/Waykin.ts |
| Sensor and audio boundaries, storage writes, hand input | Assets/Scripts/adapters |
| Session, Demo pacing, clocks, eligibility, receipts | Assets/Scripts/logic/session.ts |
| Battery thresholds and charge state | Assets/Scripts/logic/batteryGuard.ts and adapters/BatteryAdapter.lens.ts |
| Atomic profile, recovery, capacity | Assets/Scripts/logic/storage.ts |
| Placement, power, mixer and pose | Assets/Scripts/logic/feedback.ts |
| Copy and navigation | Assets/Scripts/logic/panels.ts |
| World panels, retained controls, rig, echo and shadow | Assets/Scripts/presentation/Stage.ts |
| Movement, events, path and WGS84 | packages/waykin-core-ts/src via scripts/sync_core_ts.sh |

Change generated core behavior in the package and run the sync script. Keep Swift fixtures authoritative. The sync adapts relative module names for Lens. No editor state, tool configuration or raw location trace belongs in a commit.

## Rebuild art and audio

Run at the repo root. Use Blender 5.3, Pillow and FFmpeg. The scripts write derived assets only. Keep the .blend and WAV masters intact.

```sh
blender -b --factory-startup --disable-autoexec ArtSource/Companion/Lira/Lira_AR_Base_with_clips.blend --python-exit-code 1 --python scripts/lens/export_lira.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/lens/check_rig.py
python scripts/lens/surfaces.py
python scripts/lens/audio.py
node scripts/lens/verify.mjs
```

The [sample license](SPECS-SAMPLE-LICENSE.md), embedded GeographicLib notice and repository notices apply. The standalone review ZIP includes the notices and source license. This build grants no distribution approval.
