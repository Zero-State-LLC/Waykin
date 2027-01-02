# Quickstart: Validate Lira Walks With You

Start with the [standalone project](../../spectacles/WaykinLens/README.md) and [build record](../../docs/design/receipts/LENS_STANDALONE_REVIEW.md). Keep host checks, editor Preview and physical measurements separate.

## Step 1 · Replay both implementations

From the repository root, install the locked package with **npm ci --prefix packages/waykin-core-ts**. On a Mac, run **make vectors** and **node scripts/check_shared_distance.mjs**. Compare all six fixture families and require a clean vector diff. CI runs the Swift and TypeScript jobs independently.

## Step 2 · Validate the project sources

Use Node 22 or later. Run **WAYKIN_REQUIRE_VECTORS=1 npm test --prefix packages/waykin-core-ts** in Bash. Run **bash scripts/sync_core_ts.sh --check**, **npm run isolation --prefix packages/waykin-core-ts** and **node scripts/lens/verify.mjs**. The last command accepts an optional **--studio** path for the installed 5.26.0 Windows declarations.

## Step 3 · Open a local copy

Open **spectacles/WaykinLens/Waykin.esproj** in Lens Studio with the SPECS target. Review upgrades on a disposable copy. Use [ADR-0006](../../docs/decisions/ADR-0006-standalone-lens.md) for native controls and module selection. Confirm all 15 script inputs, the world camera, six clips, three buses and nine cues. Verify RawLocation with no Internet or experimental requirement. Compare the clean edit-time tree before running Preview. Follow the [build record](../../docs/design/receipts/LENS_STANDALONE_REVIEW.md) for expected results. Save logs and record any editor-specific repairs.

## Step 4 · Prepare a device candidate after Preview

Record device, OS, tool versions, commit and permissions. This design uses native controls. Enter N/A for SIK and UI Kit. Check Demo Walk indoors with the Performance Overlay before any outdoor walk. Publishing is a separate decision.

## Step 5: Run the 15-minute outdoor walk protocol

1. Charge the device fully. Record the ambient conditions: sun or shade, and the approximate temperature.
2. Enable the Performance Overlay. Choose **Begin Walk**.
3. Walk for 15 minutes on a safe, low-traffic path. At least once, pause, resume, and use End near the end.
4. Record FPS, CPU/GPU power percentage, battery percentage via `getBatteryState()`, and any throttle or thermal warnings at 0, 5, 10, and 15 minutes. For T202, log start/end battery, charging state, and whether guard warnings/end occurred. TST-071 drain gate is ≤40 percentage points over 15 minutes.
5. Close and reopen the Lens. Confirm that Bond and memories persist. Attach privacy-filtered physical receipts to [`Zero-State-LLC/Waykin#13`](https://github.com/Zero-State-LLC/Waykin/issues/13), **not** the unrelated `scrimshawlife-ctrl/Waykin#41`.

## Receipt template

Each value is `NOT_COMPUTABLE` until you record it from a device. Change a label to `OBSERVED` only for values that you saw directly. Don't record coordinates or routes.

```text
Device: <dev Spectacles 2024 | consumer Specs>  OS: <ver>  Lens commit: <sha>
Lens Studio: <ver>  SIK: <ver>  UI Kit: <ver>  Evidence issue: Zero-State-LLC/Waykin#13
Conditions: <sun/shade>, <temp>
| Claim                                   | Value | Label           |
|-----------------------------------------|-------|-----------------|
| Parity suite green                      |       | NOT_COMPUTABLE  |
| Sustained 60 FPS for 15 min             |       | NOT_COMPUTABLE  |
| Power < 100% budget throughout          |       | NOT_COMPUTABLE  |
| No thermal standby/shutdown in 15 min   |       | NOT_COMPUTABLE  |
| Battery % start / end                   |       | NOT_COMPUTABLE  |
| Battery drain (percentage points)      |       | NOT_COMPUTABLE  |
| D-061 guard: warning / power end       |       | NOT_COMPUTABLE  |
| GPS samples accepted / rejected         |       | NOT_COMPUTABLE  |
| Events fired (kinds only)               |       | NOT_COMPUTABLE  |
| Stop reachable in one interaction       |       | NOT_COMPUTABLE  |
| Bond/memories persisted after relaunch  |       | NOT_COMPUTABLE  |
| Permissions: RawLocation only           |       | NOT_COMPUTABLE  |
```

A Lens Studio Preview run doesn't count as evidence of device behavior.