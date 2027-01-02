# ADR-0005 • A remembered walk and a common distance calculation

Accepted for the review branch on 2027-01-01 in the Waykin product interview. This resolves D-324 and supersedes the spherical model and tolerance in D-100 / CF-27. ADR-0003 still owns storage. ADR-0004 still owns target isolation and Swift authority.

## Decision

iPhone leads delivery. SPECS 27 follows the same movement rules. Both use the repository's matched, distance-only WGS84 inverse calculation for new accepted samples. Keep the ordering of arithmetic, bounded iterations, defaults, accuracy, smoothing and displacement thresholds. Remove the location framework dependency from the Swift processor. Compare the complete movement output to Swift with exact equality. No tolerance or rounding may conceal a changed speed or decision.

The phone commits one Bond point and one concise memory together after at least one accepted moving segment. Only this commit can change durable relationship state. A Demo can produce a diagnostic receipt and show its story, without writing a product record. A stopped session with no accepted displacement has no product write. Continue to read old data as recorded. Do not reclassify, deduct, erase or recalculate historical awards. Home may recall only a completed physical record with positive distance.

## Alternatives and consequences

A spherical approximation already diverged at a fallback speed. Retaining an Apple-only calculation would leave a second model on Lens. A wider tolerance can hide changes in discrete decisions. The common inverse has more arithmetic and a third-party notice obligation. Keep the notice with both implementations and the app distribution.

The earlier migration experiment found 264 changed decisions across 172,032 synthetic processor steps. Its lifecycle comparison reported 66 narrative changes and no observed final Bond or memory changes in that sample. These figures describe a stress set. They do not predict field incidence. Keep the original experiment and its failures available at 6ac4879. New walks near a threshold can differ from historical behavior. Compare accuracy, responsiveness and energy on both devices before distribution.

The change is forward-only. A rollback restores the prior binaries and checks as a unit. No schema migration or rewriting of completed walks is necessary. A rollback would also restore the former award policy, so prefer reverting only the distance commit and its regenerated fixtures if geometry is the problem.
