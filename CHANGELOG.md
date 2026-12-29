# Changelog

## 2.1 (build 87) - 2026-12-29

- Redesigned the Tracker view as an **Amiga ProTracker 2.3D** console with beveled steel-grey chrome, midnight-navy CRT grid, live LCD counters (`POS`, `PAT`, `ROW`, `BPM`, `SPD`), and **ProTracker Classic / Modern Dark** themes.
- Added a live stereo **Paula oscilloscope** (`SCOPE`) and **A500** Paula low-pass filter toggle (persisted across launches).
- Added pixel-locked channel headers with `L/R` Paula panning badges for 4-channel MODs, 8-segment LED VU meters, click-to-**Mute**, Option-click-to-**Solo**, and an **UNMUTE** deck button.
- Locked the active row dead-center with beat/bar shading, vertical channel rails, dimmed empty placeholders, compact **PT** column mode (hides `VOL`), optional subtle **CRT** scanlines, and single-`AttributedString` channel rendering for lower CPU/GPU usage.

## 2.0 (build 86) - 2026-12-29

- Made Finder **Quick Look** previews (`AuDeluxeQL`) playable with inline Play/Pause, elapsed/total timestamps, and scrubbing for both tracker modules and `IFF 8SVX` audio files.
- Added **Tools → Extract Audio from ADF…** (`⇧⌘A`) supporting AmigaDOS OFS/FFS filesystems and automatic raw NDOS/trackloader sector ripping, with inline auditioning and batch export to original format or WAV.
- Added classic Amiga prefix filename recognition (`mod.axelf`, `med.intro`, etc.) and native `IFF 8SVX` decoding (uncompressed 8-bit signed PCM and Fibonacci Delta), registering `com.theblifemovement.audeluxe.8svx` for `.8svx` and `.svx` files.

## 1.9.1 (build 85) - 2026-12-29

- Registered `org.videolan.mod` in both the app and Quick Look `Info.plist` so Finder **Open With** and Quick Look work for `.mod` files even when VLC is installed.
- Restored the main window automatically when opening a module from Finder while AuDeluxe is minimized to the menu bar, synced library selection for opened tracks, and prevented startup playlist autoplay from overriding a file opened from Finder on launch.

## 1.9 (build 84) - 2026-12-28

- Added a **Tools** menu with **Convert to WAV…** (`⌘E`) to render any tracker module offline to WAV without interrupting playback.
- Added persisted WAV export settings (sample rate, bit depth, stereo/mono channels, stereo separation, interpolation filter, and extra loops) accessible from both **Settings → Export** and the converter sheet.
- Added live conversion progress, cancellation, sandbox-safe atomic output, and **Reveal in Finder** on completion.
- Added automated Swift Testing coverage for WAV conversion formats, looping, error/cancellation handling, and settings persistence.

## 1.8.1 (build 83) - 2026-12-28

- Hardened the libopenmpt audio engine and `ModuleActor` for mono, stereo, and multichannel/interleaved output formats, generation-guarded playback/seek transitions, cancellable pattern caching, and SHA-256 library cache keys.
- Extracted `PlaybackProgressState` and `TimeFormatter` to isolate per-tick playback updates from the rest of the window hierarchy and reduce tracker CPU/GPU overhead.
- Hardened file rename/trash operations (including APFS case-only renames with rollback), synced custom playlists on rename/delete, and cached security-scoped music folder bookmarks.
- Improved the Local AI playlist builder with pre-validation, strict HTTP(S) endpoint normalization, `<think>` block stripping, cancellation on close, deduplicated saves, and clearer unavailable notices.
- Fixed single-window lifecycle, `.onOpenURL` / **Open File…** handling, About window Dock visibility, deferred Sparkle startup, and Quick Look metadata loading for third-party module UTIs.
- Expanded automated Swift Testing coverage across engine, storage, file mutation, AI builder, and window lifecycle components, and added macOS CI verification.

## 1.8 (build 82) - 2026-08-29

- Moved AI playlist creation out of Settings and into a dedicated toolbar action.
- Added inference-server availability checks and actionable provider-mismatch guidance before playlist generation.
- Made the menu-bar player appear only while AuDeluxe is minimized, reliably hiding and restoring both the main window and Dock icon.
- Presented Settings as a modal sheet and clarified that the startup update check looks for a new AuDeluxe app release.
- Reworked the header into a full-width AuDeluxe artwork banner.
- Added a dedicated Artist column to the library list.
- Cleaned up module metadata presentation and added structural module details.
- Suppressed repetitive cached-library completion notices.
- Added visible progress while recursively discovering and processing tracker
  modules, including the current nested filename and completed file count.
- Added cancellation and dismiss controls with clear completion, cancellation,
  skipped-file, and failure feedback.
- Fixed scan cancellation so the background worker stops promptly while the
  existing playlist remains available until a new scan completes successfully.

## 1.7 (build 79) - 2026-07-29

- Completed Sparkle's sandboxed installer configuration so future
  EdDSA-signed updates can be installed from inside AuDeluxe.
- Rotated the Sparkle key used by build 79 and added a packaging check that
  prevents publishing an update signed by a different key.
- Documented Sentinel as a free, user-approved first-install workaround for
  Macs that quarantine the unnotarized app.
- Build 79 is a one-time manual update; automatic updates resume after it is
  installed.

## 1.7 (build 78) - 2026-07-28

- Added universal Apple Silicon and Intel builds from a pinned, project-local
  libopenmpt dependency; Homebrew is no longer required to build.
- Fixed shuffled queue ordering, pause/resume, seeking and stale audio-buffer
  completion behavior.
- Made recursive library scanning cancellable and protected the UI from stale
  scan results.
- Made the playlist cache sensitive to supported files anywhere below the
  selected library folder.
- Added safe, user-visible handling for rating, rename and trash failures,
  including rollback when a rename cannot complete.
- Added Quick Look declarations for all 24 supported tracker formats and
  bounded preview input size.
- Added automated coverage for playback queues, formats, malformed input,
  module rendering, scanning fingerprints, cache round trips and file
  mutations.

## 1.6 (build 77) - 2025-08-18

- Added Sparkle updates, library caching, playlist search, current-song
  navigation and menu-bar playback controls.
- Fixed initial sorting and repeat timeline behavior.
