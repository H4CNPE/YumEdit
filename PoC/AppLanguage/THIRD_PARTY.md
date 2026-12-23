# Third-party code

This directory is a research PoC derived from GPL-3.0-licensed sandbox-escape
proofs of concept. The GPL-3.0 text is in [LICENSE](LICENSE). The GPL headers in
the copied source files are kept unchanged.

| File | Origin | License |
| --- | --- | --- |
| `AppLanguagePoC/worse_query.h`, `worse_query.m` | forcequitOS/worse_query, Copyright (C) 2026 Taj C (forcequit) | GPL-3.0 |
| `AppLanguagePoC/Hotd0gShim.h`, `Hotd0gShim.m` | lostfnm/hotd0g, Copyright (C) 2026 Simon Münch; Splork's secondary modifications (huami1314/splork) as copied into RegionSwitch/YumEdit | GPL-3.0 |
| `AppLanguagePoC/SigningGroups.h`, `SigningGroups.m` | RegionSwitch/YumEdit | as distributed with YumEdit |
| `AppLanguagePoC/ALAccess.h`, `ALAccess.m` | New for this PoC; 0.2.0 adds `ALAcquireSplorkArbitrary` for non-`/private/var/mobile` prefixes | GPL-3.0 |
| `AppLanguagePoC/DictationView.swift`, `DictationScanner.swift`, Swift sources, Xcode project, README | New/updated for the 0.2.0 Dictation tab | GPL-3.0 |

`CacheTokenAccess.m` from YumEdit is not included; the generic hotd0g shim
entry points are used directly.

Reference: [MapsLingo development notes](https://blog-cyd.pages.dev/mapslingo/)
(community write-up used only as evidence for per-domain `AppleLanguages`
semantics; no code was copied).
