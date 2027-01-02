# Notices and attribution

```yaml
document_id: WAYKIN-LEGAL-NOTICES
version: 3.0
date: 2026-08-11
```

## Waykin source (Zero State)

Copyright (c) 2024–2026 **Zero State**.  
All rights reserved.

Waykin is **proprietary software**. Full terms: [LICENSE](../../LICENSE).  
No Proprietary, MIT, or other open-source license is granted for the current tree.

## Platform frameworks (runtime)

Builds may link Apple frameworks including but not limited to:

- SwiftUI, UIKit, Foundation  
- CoreLocation  
- MapKit  
- ARKit, RealityKit  
- HealthKit (optional)  
- AVFoundation  

Those frameworks remain subject to Apple’s software license agreements and App Store Review Guidelines. Trademarks remain with their owners.

## Design package assets

Visual candidate packages under `Waykin-Design` (when used) may include brand, icon, and companion materials with their own stage status. Integration into the app does not change third-party font licensing (e.g. if DM Sans or other OFL fonts are bundled later — document the license file beside the font).

Current app typography uses **system fonts** unless otherwise noted.

## Audio cues

The 11 production cues under `App/Resources/Audio/` were **generated with ElevenLabs** under a
paid commercial licence held by Zero State LLC. They ship as static files; the app performs no
AI processing at runtime and contacts no AI service.

**Zero State holds all rights necessary to use and distribute this audio.** Chain-of-title
records are maintained in [`../audio/rights/`](../audio/rights/) and validated by
`scripts/validate_audio_rights.py` as a release gate.

Attribution to ElevenLabs is **not** required under a paid plan — the credit requirement in the
Eleven Music terms applies to free-tier access only.

> **Standing licence condition.** Ten cues are ElevenLabs Sound Effects, which carry no games
> carve-out. `lira_launch_theme.wav` is **Eleven Music**, which does — and one such asset is
> enough to constrain the whole app. Waykin is cleared for **iOS App Store only**; shipping on a
> second platform while monetised requires an ElevenLabs Enterprise agreement. See
> [`ELEVENLABS_LICENSE_DETERMINATION.md`](../audio/rights/ELEVENLABS_LICENSE_DETERMINATION.md).

## Generated and artist assets

- Procedural / generated mid-LOD assets are Zero State work product.  
- Artist blend sources under `ArtSource/` retain provenance receipts; redistribution is governed by the project proprietary LICENSE unless a file states a separate third-party license.

## No endorsement

Names of tools (Xcode, Blender, GitHub, etc.) are used for interoperability description only and do not imply endorsement.

## WGS84 distance calculation

GeographicLib JavaScript, Copyright (c) Charles Karney (2011-2025).
https://geographiclib.sourceforge.io/html/js/
PortableGeodesic.swift and portableGeodesic.ts are distance-only
adaptations of version 2.2.0.

The MIT License (MIT).

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
