# Intent • Standalone Lens

## Problem

The phone and Lens agree on movement vectors. A clean checkout still lacks a scene that a SPECS developer can open and a deterministic test of its full walk.

## Proposed outcome

Implement the standalone scene on the existing shared walks draft. Start Demo without GPS. Complete or recover a real walk and recall only a saved moment. Check the actual scene graph, core integration, assets, simulator journeys and editor build separately.

## Affected users / systems

Solo walkers, Lira, location, audio, tracking, the Lens journal, accessibility and CI. The phone remains the lead platform.

## Constraints / non-goals

The product owner expanded the draft after the #30 interview. Preserve ADR-0005 movement and award policy, Swift authority, local storage and physical verification boundaries. No phone bridge, server, account feature, release, publishing or migration of past awards.

## Open questions

Which editor build opens a clean checkout and what does its Preview demonstrate? Does the hardware meet the field requirements for comfort, heat, battery, input and tracking?

## Verified / assumed claims

| Claim | Label | Basis |
|---|---|---|
| The previous receipt came from another installation | OBSERVED | LENS_BUILD_20261013T064330Z_3de19ae and the Git tree |
| A saved local moment makes the second walk meaningful | INFERRED | Owner interview |
| Outdoor tracking and comfort | NOT_COMPUTABLE | Requires SPECS hardware |

## Author / date

Codex · 2027-01-01
