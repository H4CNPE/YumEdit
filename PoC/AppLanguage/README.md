# YumEdit PoC — App Language + Dictation

One standalone iOS research app with two tabs and one bundle ID
(`com.hyumpix.applanguagepoc`):

- **App Language** — the original PoC: tests whether the `worse_query` and
  `Splork(hotd0g)` sandbox-escape routes can read and change iOS preferred
  language settings.
- **Dictation** — new in 0.2.0; 0.2.1 removes a crashing MobileGestalt API fallback; 0.2.2 adds a Chinese UI and a cfprefsd sync attempt; 0.2.3 verifies resolved grant paths and prioritizes the relevant roots; 0.2.4 adds a worse_query/Splork route selector: a read-only diagnostic for speech/assistant
  assets. It uses `Splork(hotd0g)` only and never writes, deletes, renames or
  changes permissions on a system file or preference.

The two tabs share one Xcode project, bundle ID, entitlements and installation.
A second app or second bundle ID was deliberately not created. No YumEdit
production source or `Localizable.strings` file was modified.

**Status:** code-level and build verification only. Nothing in this PoC has been
run on a physical device. Read-only discovery is the only default behavior for
both tabs (the App Language write test remains opt-in and off by default). The
device's iOS version and build are shown on-device; do not assume 27.3.

## Project layout

```
RegionSwitch/PoC/AppLanguage/
  AppLanguagePoC.xcodeproj/
  AppLanguagePoC-Info.plist
  AppLanguagePoC/
    AppLanguagePoCApp.swift     (TabView root)
    ContentView.swift           (App Language tab, unchanged UI/behavior)
    DictationView.swift         (Dictation tab + controller)
    DictationScanner.swift      (read-only scan, report model, snapshots)
    PoCController.swift
    LanguageScanner.swift
    PreferenceEditor.swift
    ALAccess.h/.m               (access wrappers; added fid helper for other prefixes)
    AccessBridge.h              (bridging header)
    worse_query.h/.m            (copied)
    Hotd0gShim.h/.m             (copied)
    SigningGroups.h/.m          (copied)
    AppLanguagePoC.entitlements
  AppLanguagePoC-0.1.0-unsigned.ipa
  AppLanguagePoC-0.2.4-unsigned.ipa
  LICENSE
  THIRD_PARTY.md
```

## App Language tab

`ContentView` is the original screen. Its behavior is unchanged: read-only
discovery is the first step; the guarded write test is disabled until **Enable
write test** is turned on and the confirmation alert is accepted. That write test
is the only path in this app that edits a preference file. `worse_query` also
replaces the App Group's `Library/Caches` with a symlink as part of acquiring
access; Splork's traversal is read-only.

The original semantics and caveats still apply:

- Two routes are tested separately; the selected route is shown in grant results
  and every write result. There is no automatic fallback between them.
- App Group access is required for `worse_query`; Splork needs the VoiceShortcuts
  mach-lookup entitlement on iOS 27.3+ (per YumEdit build 28 notes, unverified).
- Discovery parses `.GlobalPreferences.plist`, per-app preference plists and
  language/locale-like keys. "Not found" means not found in the scanned files.
- The write test backs up the current bytes to `Documents/AppLanguageBackups`,
  verifies the backup, writes only `AppleLanguages`, reads back the full
  dictionary and rolls back on mismatch. A successful read-back only proves the
  bytes on disk; `cfprefsd` caching and the actual system effect are not proven.
- Changing the global language requires a restart and can make the device harder
  to navigate. Keep the backup and Settings path ready.

Device testing steps for the App Language tab remain: record the OS, run read-only
discovery with each route in a fresh launch, only then enable the write test,
record the backup path/SHA-256 and read-back result, restart and re-check. Use
**Restore latest backup for target** to put the bytes back. The shared device
procedure is below; the write-test details (backup, read-back, restart, per-app
override, restore) are unchanged from 0.1.0.

## Dictation tab

Tap **Run read-only dictation scan**. The scan:

1. Acquires sandbox access with the selected route (worse_query or Splork(hotd0g)) and records every grant
   result, including failures. Targets include:
   `/private/var/mobile/Library`, its `Caches` and `Preferences`,
   `/private/var/mobile/Library/Caches/com.apple.MobileAsset`,
   `/private/var/mobile/Containers/Shared/AppGroup`,
   `/private/var/containers/Shared/SystemGroup` and the MobileGestalt cache
   directory/plist, `/private/var/MobileAsset` and
   `/private/var/MobileAsset/AssetsV2`.
   `/private/var/mobile/...` paths reuse `ALAcquireAccess`; other prefixes use
   `ALAcquireSplorkArbitrary` (bookmark when stat-able, then LocalStorage
   `fid=<inode>`).
2. Reports iOS version/build and `hw.machine`.
3. Reads identity fields from the MobileGestalt cache plist at
   `/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist`
   through the Splork path. Fields: ProductType, Board, CPU, Audio Product,
   Sales region, Region, Regulatory model, SiriMode, Generative capability.
   Unavailable values are shown as `unavailable`; they are never guessed.
   The 0.2.0 MobileGestalt private-API fallback was removed in 0.2.1 after
   `MGGetSInt32Answer` trapped on hashed keys on iOS 27.0.1; the diagnostic now
   avoids calling that private API.
4. Walks the reachable roots with bounded recursion and records names/paths
   matching speech, siri, assistant, dictation, ASR, voice, MobileAsset,
   Hammer, Quasar, E5RT, Espresso, CoreSpeech, `H*.bundle` and `*.bundle`.
   `.bundle` directories are reported with direct child count, direct size,
   mtimes and child bundle names (for example `H18.bundle`).
5. Scans readable metadata (plist, json, xml, txt, strings, db, sqlite, logs,
   ips) for version-like strings, especially the
   `\d{4}\.\d{5}\.\d{5}\.\d+\.\d+` family (for example
   `3100.50009.81816.13.303353,0`) and the literal `81816`. Structured files
   report the key/value context; text files report the surrounding line.
6. Lists related MobileAsset/UAF metadata and database files when discoverable.
7. Previews the newest readable speech/assistant/siri/voice/coreaudio log files
   with a bounded tail.
8. Saves a timestamped JSON report and a text report to
   `Documents/DictationScans`, offers ShareLink for both, and compares the new
   report with the snapshot that existed before the run (identity changes,
   version-string and bundle-name additions/removals, count deltas).

### Safety and bounds

The Dictation tab is strictly read-only toward the system:

- It never writes, deletes, renames or changes permissions on a system file or
  preference. File access is `open(..., O_RDONLY)` / directory listing only.
- The only files it creates are its own JSON/text report and snapshot files under
  `Documents/DictationScans` inside the app container.
- The UI states that a successful read does not prove the cause of a dictation
  failure.
- Hard limits: at most 120,000 entries visited; recursion depth 3–10 depending on
  the root; at most 600 metadata files read, at most 2 MB each; at most 800
  version findings, 600 matched paths and 500 bundles; newest 8 log candidates
  with the last 8 KB each; 90 s wall-clock limit. Every hit is reported in the
  scan's bounds/skips counters instead of being hidden.
- The Splork inode sweep on first use can take about 10 seconds; it enumerates
  and stats, it does not modify files.
- "Not found" is bounded by these limits. The absence of a finding is not
  evidence that the file or version does not exist elsewhere.

Reports may contain device identifiers, paths and log excerpts. Review and
redact before sharing.

### Incident boundary (kept from the 2026-12-07 report)

The Dictation tab is diagnostic only. It does not attempt a repair and must not
be used to trigger a "self-heal".

- A `409` response, `H18.bundle` and the E5RT/Quasar/EARErrorDomain Code=200
  initialization failure are observations from that incident. **Their causal
  relationship is not proven.**
- It is not proven that residual assets, MobileAsset/UAF state, the `409`, or
  `H18.bundle` caused the failure, nor that any specific repair step was
  necessary.
- If the problem recurs, keep the currently usable state, first collect
  read-only evidence (OS, identity fields, versions, query responses, error
  timeline), and consider any write or cleanup only after that. Do not
  deliberately reproduce the experiment on the working device.
- The 2026-12-07 device recovered after erase + encrypted Finder backup restore
  + setup + restart. That sequence does not prove any single step is required.

## Signing and entitlements

The checked-in entitlement file is unchanged:

```xml
<key>com.apple.security.application-groups</key>
<array>
    <string>group.com.hyumpix.applanguagepoc</string>
</array>
<key>com.apple.security.exception.mach-lookup.global-name</key>
<array>
    <string>com.apple.siri.VoiceShortcuts.xpc</string>
    <string>com.apple.siriactionsd.xpc</string>
</array>
```

Requirements:

- **VoiceShortcuts mach lookup (for Splork, and therefore for the Dictation
  tab):** the signed profile must include the two mach-lookup exceptions above.
  Without them the XPC connection fails and Splork cannot acquire anything; the
  UI shows the connect/error detail. YumEdit build 28 records the same
  requirement; it is unverified on device.
- **App Group (for the App Language tab's `worse_query`):** the group must exist
  for this App ID in the provisioning profile. `group.com.hyumpix.applanguagepoc`
  is only a default; if your profile only grants YumEdit's group, edit the
  entitlements file to `group.com.hyumpix.yumedit`. A dedicated group is
  preferable because `worse_query` deletes and recreates the group's
  `Library/Caches` each time it runs. The Dictation tab does not need the App
  Group.
- Team ID and bundle ID default to `B2F9932GMA` and
  `com.hyumpix.applanguagepoc`. Change both for your signing identity; keep the
  entitlements in sync with the profile.
- A normal development profile may not allow a custom mach-lookup exception.
  Whatever signing route YumEdit build 28 uses to get this entitlement is the
  one to reuse here.

## Prebuilt unsigned IPAs

- `AppLanguagePoC-0.1.0-unsigned.ipa` — the original build (bundle ID
  `com.hyumpix.applanguagepoc`, version 0.1.0 build 1).
- `AppLanguagePoC-0.2.4-unsigned.ipa` — Release build with both tabs, a Chinese
  UI, crash-fixed identity lookup, cfprefsd sync write attempt and verified grant
  paths (bundle ID `com.hyumpix.applanguagepoc`, version 0.2.3 build 5, display
  name `YumEdit PoC`).
  SHA-256: `99fc198216a0a8040bc747cb84e13065b85114539bd457e5f116975426386073`.

Both are unsigned and have no embedded entitlements; re-sign with the App Group
and VoiceShortcuts mach-lookup entitlements described above before installing.

## Build

Verified locally with Xcode 26.5 (17F42), iOS 26.5 SDK, signing disabled:

```sh
cd RegionSwitch/PoC/AppLanguage
xcodebuild \
  -project AppLanguagePoC.xcodeproj \
  -scheme AppLanguagePoC \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/AppLanguagePoC-build \
  CODE_SIGNING_ALLOWED=NO \
  build
```

To build and install on the device with signing:

```sh
xcodebuild \
  -project AppLanguagePoC.xcodeproj \
  -scheme AppLanguagePoC \
  -configuration Release \
  -destination 'platform=iOS,id=<DEVICE_UDID>' \
  -allowProvisioningUpdates \
  build
```

Then install the `.app` or use Xcode's Run action. Check the installed binary's
entitlements before testing:

```sh
codesign -d --entitlements :- <path>/AppLanguagePoC.app
```

## Device procedure

1. Back up the device (encrypted Finder backup or iCloud). The App Language
   write test edits real preference files; the Dictation tab does not.
2. Install the signed build, then record the iOS version and build shown in
   each tab. Do not assume 27.3. Confirm the signed entitlements include the
   VoiceShortcuts mach-lookup names, and the App Group if the App Language tab
   will be used.
3. **Dictation tab first, read-only:** tap **Run read-only dictation scan**.
   Record identity fields + sources, every grant result, counts, bundles
   (especially `H*.bundle` names), version findings with context,
   MobileAsset/UAF files, log previews, bounds/skips and duration. Save/share the
   JSON report. If the device is currently usable, do not run any repair step.
4. Run the scan a second time later and inspect the snapshot comparison. Different
   grants or OS state can change counts without any underlying cause.
5. **App Language tab (original):** leave the guard off. Select `worse_query`,
   tap **Run read-only discovery**, record the two grant rows, global
   `AppleLanguages`/`AppleLocale` and every per-app override. Repeat with
   `Splork(hotd0g)` in a fresh launch. A route has acquired access only if the
   files are visible/readable and the values make sense; a green icon alone is
   not enough. Only then enable the write test, confirm the alert, record the
   result/readback/backup path, restart fully and re-check.
6. If the guard writes a bad value and readback fails, do not reboot if the
   message says the rollback failed; keep the backup and restore it manually.
7. For any dictation symptom, prefer read-only evidence collection. Do not use
   this app to delete, re-download, repair or "reset" speech assets.

Record for each run: app version/build, iOS version/build, route, grant detail,
identity values and sources, counts and limits/skips, version findings, bundle
list, log excerpts, report path, and (for App Language) write/readback/restart
behavior and final UI language.

## 0.2.2 on-device report notes

The first 0.2.2 dictation scan on iPhone16,2 (iOS 27.0.1, 24A446) reached
`/private/var/mobile/Library`, its `Caches` and `Preferences`, read the current
MobileGestalt identity (iPhone16,2 / D84AP / t8130 / Audio Product iPhone16,2 /
LL / LL/A / A2849), and found 118 `.bundle` directories whose child bundle was
H16.bundle. No H18.bundle or `81816` string was found in the scanned Library
caches. For iPhone16,2 (A17 Pro) the H16 generation is the expected hardware
bundle, so H16-only is the normal post-restore baseline; H18 would be the
unexpected residual from the spoofed iPhone18,2 identity. This report therefore
documents a healthy baseline, not a failure state.

The same report exposed two PoC problems fixed in 0.2.3; 0.2.4 also lets the Dictation tab test worse_query against the same roots:

- The fid route could return a different path than requested (for example
  `ISP/Pearl` or `Logs/CoreDuet`) and the old helper still marked the grant OK.
  0.2.3 compares the resolved path with the requested path and marks a mismatch
  as failed.
- The scan timed out after 125.6 s while walking a broad Library tree and never
  reached the system-group roots. 0.2.3 lowers the Library depth, prioritizes
  system-group and MobileAsset roots, and uses a 150 s limit. It also reports
  direct stat/read/list access next to each grant.

The report did not prove access to `/private/var/MobileAsset` or the speech
asset package. Conclusions about a residual H18 asset therefore remain open.

## What is verified vs. unverified

Verified by inspection/build (local only):

- The single project compiles for `generic/platform=iOS` in Release with
  `CODE_SIGNING_ALLOWED=NO` using Xcode 26.5 / iOS 26.5 SDK.
- The built `Info.plist` has bundle ID `com.hyumpix.applanguagepoc`, version
  0.2.4, build 6, display name `YumEdit PoC`, minimum iOS 16.0.
- The app contains the App Language tab (original files unchanged) and the new
  Dictation tab. The App Group and mach-lookup entitlements are present in the
  build settings; with signing disabled they are not embedded in the built app.
- The scanner source contains only read-only file operations (`open` with
  `O_RDONLY`, directory listing, `lstat` metadata) and report writes under
  `Documents/DictationScans`.
- The exploit sources are byte-copies of the files currently in
  `RegionSwitch/YumEdit` (except for this PoC's added access wrapper and the new
  MobileGestalt probe helper).

Not verified, still requiring the device:

- Whether Splork can grant access to `/private/var/mobile/Library`,
  `/private/var/MobileAsset`, `/private/var/MobileAsset/AssetsV2`,
  `/private/var/containers/Shared/SystemGroup` or the MobileGestalt cache on
  the user's exact iOS version. YumEdit build 28's notes document the App Group
  route for iOS 26 and 27.0–27.2 and Splork for 27.3+; this PoC does not assume
  either outcome and shows the device's actual OS.
- Whether speech/assistant assets appear under `/private/var/MobileAsset` or
  `/private/var/MobileAsset/AssetsV2` on that OS, and what their bundle
  children and version strings look like.
- Whether any log file is readable through the Splork path and whether the
  bounded tail contains the relevant startup/error lines.
- Whether the chosen roots contain the installed speech asset at all; a
  "not found" result is bounded by the scan limits.
- Whether the signed profile retains the mach-lookup exceptions on the user's
  signing route.
- Whether the App Language write test is accepted, survives `cfprefsd` and
  changes the system/UI language after a restart, or changes a per-app language.
- Any causal link between read-back results, `409`, `H18.bundle`, E5RT/Quasar
  errors and dictation failure. The read-only scan exists to collect evidence,
  not to establish that link by itself.

## Risks and limits

- Reading system metadata and logs is low-risk but not zero-risk: the surface
  is broad and the report can contain device identifiers. Keep reports local and
  redact before sharing.
- `worse_query` touches the App Group's `Library/Caches`; use a dedicated group
  if possible.
- The Splork inode sweep enumerates inode numbers and can take about 10 seconds;
  it is read-only.
- Editing preference files (App Language write test) can reset or lose unrelated
  settings if a bug or a concurrent daemon write occurs. The full-dictionary
  read-back check and backup exist for this reason; keep the backup until the
  device has been verified.
- Global language changes require a restart and temporarily change the system UI
  language; have the backup and Settings path ready.
