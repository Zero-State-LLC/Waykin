# ADR-0006 • A standalone SPECS scene

Review-branch decision following the owner’s expansion of [#30](https://github.com/Zero-State-LLC/Waykin/issues/30). iPhone still leads. This amendment adds the standalone scene and hardware-independent checks to [draft #31](https://github.com/Zero-State-LLC/Waykin/pull/31). It changes no release permissions.

## The walk

A first-time walker can reach a meaningful ending without sharing location. They can take a real walk, stop immediately, pause, recover from interruption, or try the seven-event story. Lira’s response, the audio cue and the text all come from the same semantic state.

Apply [ADR-0005](ADR-0005-shared-walks.md) to the Lens as well. A saved walk needs a positive increment from accepted movement. A single verified profile update gives one Bond point and one memory. A resolved encounter takes precedence, then a Bond moment, then the last observed event. Keep a quiet ending when none happened. A first fix, stationary noise and a practice run cannot change the relationship. A simulated receipt cannot prove movement outdoors.

This supersedes the older Demo award, Demo checkpoint, distance-based award and early-end minimum-time rules in SPECS 001. The practice summary retains its story. No practice progress survives a restart. The real checkpoint is written at lifecycle changes and every 30 active seconds. Its start timestamp also identifies a completed walk across cleanup failures. Storage is local to this Lens. The two devices share rules and words, with separate journals.

## Scene and boundaries

Use a single typed composition root in a serialized SPECS scene. Keep decision logic in testable TypeScript. Use Snap’s platform components at the boundary. The editor-local project from October was absent from the checkout. The checked-in project takes the SPECS camera and render format from the MIT template and serializes explicit inputs. It includes no package archives or references to editor-local package IDs.

For this draft the implementation uses native Text, meshes, GestureModule and the optional hand-interactor pose for direct taps. This replaces the SIK and UI Kit implementation prescription in D-325 and PRS-054. It avoids a dependency on the missing local packages. The original input, spacing, permission and readability acceptance checks remain. The host SDK is 5.26.0. Revalidate editor import and preview after any version upgrade. Older 5.24.1 support is unverified. No microphone, Internet or experimental module is requested. Check the generated permissions in the editor before any device run.

The [tree contract](../../specs/001-spectacles-lira-walk/expected-hierarchy.txt) replaces the earlier one-script-per-object sketch. The studio graph has nine initially hidden panel anchors. The presenter pools labels and buttons per visited panel and instantiates the rig, shadow and alert echo from local glTF prefabs. Runtime placement uses the specified fallback plane 1.45 m below the head without scanning the environment. This limits uneven-ground fidelity. An authored atlas bakes the Dawn palette into one unlit skinned primitive. The rig fits below 4 MB without Draco. Lossless texture storage preserves the narrow palette strips.

## Validation and reversal

Check the [build record](../design/receipts/LENS_STANDALONE_REVIEW.md). The source hierarchy, mocked input and extracted SDK checks leave real Lens import and hardware as separate evidence. Retain the existing app and distance contracts. To back out this extension, return to the prior draft revision as a unit and retain any new local journal for a compatible version. No changes to previous walk data, schema or Swift scoring are required.
