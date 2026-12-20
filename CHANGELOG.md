# v2.1.0 (2026-12-20)

# TRex 2.1.0

You can now freeze the screen before selecting text, see which OCR engine will run, and copy results sooner after capture.

## Before you capture

**If you use LLM OCR with automatic language detection, TRex now sends images to your configured provider.** Earlier versions silently used Apple Vision in this combination. Check Settings → General to see the active engine. To keep recognition on your Mac, turn off LLM OCR. Turn off cloud post-processing as well to keep recognized text local. (#123)

## Capture and recognition

- Added “Freeze screen during selection” for capturing text in moving videos, menus, and other changing content. Pressing Space in this mode selects the entire frozen display. (#77, #116)
- Reduced delays by preparing Apple Vision at launch and after wake, avoiding unnecessary retries, and copying text before saving history or showing a notification. (#121, #122)
- Improved recognition on macOS 27 and fixed empty Tesseract results for languages including Bengali and Greek. (#95, #98, #100)
- Made “Ignore Line Breaks” work across all OCR engines. (#124)
- Fixed shortcut recording on macOS 26 and 27. (#102)

## AI settings

- Updated the default models for OCR and post-processing to GPT-6 Luna and Claude Sonnet 5.5. TRex replaces obsolete model selections automatically and preserves custom endpoint settings. (#130)
- Moved existing API keys into the macOS Keychain and separated credentials by provider. (#125)
- Fixed image delivery to LLM providers and routing to custom OpenAI-compatible endpoints. With built-in fallback disabled, TRex now reports an LLM failure instead of switching engines. (#73, #81, #123)

## Clipboard and automation

- Preserved clipboard contents on empty captures and restored them when possible after failed writes. (#83, #97)
- Fixed Watch Mode appending unrelated clipboard text and repeatedly processing unchanged blank frames. (#75, #83, #97)
- Fixed the `trex` command hanging after capture in scripts and Alfred workflows. Install the CLI from Settings → General → Command Line Tool. (#94)

## Known issues

- The first capture immediately after launch or wake can still be slow while Apple Vision prepares its model. (#115)
- The crosshair change still needs confirmation on physical multi-monitor setups. (#110)

Requires macOS 14 or later. Supports Apple Silicon and Intel Macs.

[Full changelog](https://github.com/amebalabs/TRex/compare/v2.0.0...v2.1.0)

# v2.0.1-beta.6 (2026-12-03)

# TRex v2.0.1 Beta 6 Release Notes

This beta targets the slow first capture reported on some Macs, makes "Ignore Line Breaks" work with every OCR engine, and moves LLM API keys into the keychain.

## Fixes

- The first capture after an update no longer waits on Apple's text recognition model. TRex now prepares the model in the background at launch and after the Mac wakes, so captures stay fast. (#122, #115)
- Reduced capture latency: a recognition that is slow but succeeding is no longer abandoned and restarted, recovery after a stall starts with the fast model, text reaches the clipboard before the notification and history entry are written, QR detection runs off the main thread, and multiple displays are captured concurrently when freezing the screen. (#121, #115)
- "Ignore Line Breaks" now applies to every OCR engine, including Tesseract, LLM OCR, and the built-in fallback used when the Mac is offline. (#124, #119)
- LLM API keys are stored in the login keychain instead of the preferences file, and kept separately per provider, so a key entered for OpenAI or Anthropic is never sent to a custom endpoint. Existing keys are migrated on first launch. Model names are kept per provider as well. (#125, #120)

## Changes

- LLM OCR requests get up to 30 seconds before TRex falls back to Apple Vision. Previously they shared the 5-second on-device budget and almost always fell back. Tesseract gets the same 30 seconds. (#121)
- Switching the provider in Settings → AI now shows that provider's own API key and model. Custom starts with an empty, optional key. (#125)

## Known Issues

- The multi-monitor crosshair fix and the concurrent display capture still need confirmation on a physical multi-monitor setup. (#110)
- LLM OCR combined with automatic language detection still runs Apple Vision. The fix is in review. (#123)

Requires macOS 14 or later. Includes support for Apple Silicon and Intel Macs.

# v2.0.1-beta.5 (2026-11-11)

# TRex v2.0.1 Beta 5 Release Notes

This beta brings the native macOS selection crosshair to frozen-screen capture and tidies the onboarding setup page.

## Fixes

- Frozen-screen selection now uses the native macOS selection UI on top of the frozen screen, so the crosshair appears as it does with freezing turned off. Previously the pointer could stay an arrow. (#116, #110)
- Fixed the onboarding Quick Setup page cutting off the permissions step inside a small scroll area, aligned the section tabs, and corrected the button label to "Open System Settings". (#117)

## Changes

- With frozen-screen selection, the capture sound now follows the capture sound setting, and pressing Space selects the whole frozen screen instead of a single window. (#116)

## Known Issues

- Apple's accurate OCR model can still stall intermittently, which can delay results by several seconds. (#115, #106)
- Frozen-screen selection with the native selection UI has been tested on a single display only and still needs confirmation on a physical multi-monitor setup. (#110)

Requires macOS 14 or later. Includes support for Apple Silicon and Intel Macs.

# v2.0.1-beta.4 (2026-11-08)

# TRex v2.0.1 Beta 4 Release Notes

This beta improves screen selection on macOS 27 and prevents unsupported fast OCR from copying incorrect text.

## Fixes

- Fixed frozen-screen selection causing other windows to animate or flicker on macOS 27. (#107)
- Restored the crosshair when entering or moving within frozen selection windows, including windows on other displays. Confirmation on a physical multi-monitor setup is still pending. (#112, #110)
- Prevented fast OCR fallback from returning Latin garbage for Arabic and other unsupported languages. When the accurate model fails, TRex now reports failure or uses a configured alternative instead of accepting incorrect fast-model output. (#111)
- Clarified the English language entry as American English. (#108)
- Fixed missing release notes in the Sparkle update window.

## Improvements

- Updated supported-language discovery to Apple's modern Vision API on macOS 15 and later, while preserving existing language choices and macOS 14 compatibility. (#113)

## Known Issues

- Apple's accurate OCR model can still stall intermittently. The Vision API update is not a fix for this issue. For Arabic, enable Tesseract in Settings and select/download Arabic; the reported sample was recognized correctly with that engine. (#106)
- The multi-monitor crosshair fix has automated regression coverage and single-display interaction testing, but still needs confirmation on a physical multi-monitor setup. (#110)

Requires macOS 14 or later. Includes support for Apple Silicon and Intel Macs.

# v2.0.1-beta.3 (2026-09-29)

# TRex v2.0.1 Beta 3 Release Notes

This beta fixes recording keyboard shortcuts on macOS 26 and macOS 27.

## Fixes

- Fixed the shortcut recorder in Settings → Shortcuts not capturing or saving shortcuts on macOS 26 and 27, where the control could also get stuck in the recording state. The KeyboardShortcuts library is updated to 3.1, which contains the upstream fix. Existing saved shortcuts are unaffected and load unchanged.

# v2.0.1-beta.2 (2026-09-27)

# TRex v2.0.1 Beta 2 Release Notes

This beta fixes OCR on macOS 27, restores the command-line workflow, and makes Tesseract recognition work correctly for every language.

## Fixes

- Fixed OCR failing or stalling on macOS 27: recognition now uses Apple's modern Vision API on macOS 15 and later, retries at the fast level when the accurate model fails, bounds every attempt with a timeout, and falls back to a configured Tesseract or AI engine instead of leaving the app stuck.
- Fixed Tesseract reporting success while leaving the clipboard empty. The underlying image-handling bug in TesseractSwift is fixed upstream in 1.2.1, and recognition failures are now reported as errors instead of silent empty results. This also makes Bengali, Greek, and other Tesseract-only languages recognize correctly.
- Fixed the `trex` command-line tool never exiting after a capture, which broke Alfred and scripting integrations. The CLI now exits with a proper status code, prints recognized text even when the clipboard write fails, and no longer races Shortcuts automation on exit.
- Fixed failed clipboard writes erasing the previous clipboard contents. The previous contents are restored when possible, without triggering macOS pasteboard privacy prompts on automatic captures.
- Fixed empty captures clearing the clipboard. Empty recognition results now still run table and document detection on the captured image before the capture is treated as empty.
- Fixed watch mode repeatedly re-running OCR and AI requests on unchanged frames whose recognition produced no text.
- Fixed OCR captures appearing unresponsive while recognition was running.
- Fixed empty automation and capture history inputs being processed.

## Improvements

- Capture failures now show a notification instead of failing silently.
- The Tesseract language list distinguishes languages that are installed from those available to download.

## Testing

- Added regression coverage for CLI exit behavior, Vision failure recovery and repeated recognition on macOS 27, Cyrillic support through the modern Vision API, clipboard restoration policy, watch-mode whitespace handling, padded-row and grayscale Tesseract recognition, empty-result recovery, and Bengali and Greek language exposure.

# v2.0.1-beta.1 (2026-07-12)

# TRex v2.0.1 Beta 1 Release Notes

This beta focuses on update reliability, OCR correctness, and safer handling of captured content.

## Improvements

- Production releases are now also published to the beta update feed, so users on the beta train continue receiving the newest eligible build.
- OCR engine routing, automatic language detection, custom words, and fallback behavior are more consistent across Vision, Tesseract, and LLM providers.
- LLM requests now use fresh sessions for each capture, validate custom endpoints, enforce image-size limits, and support Apple Foundation Models on macOS 26.
- Table output handles uneven rows, escaped Markdown, and embedded line breaks in CSV and TSV more reliably.
- App Store builds now normalize embedded frameworks and exclude unavailable third-party LLM controls and initialization.
- Onboarding, settings, capture history, menu behavior, accessibility labels, and drag-and-drop feedback have been refined for macOS.

## Fixes

- Fixed Unicode text before a URL causing incorrect URL detection ranges.
- Fixed empty Vision results clearing the clipboard or capture history.
- Fixed OCR timeouts waiting indefinitely for operations that ignored cancellation.
- Fixed concurrent Tesseract requests racing through the shared engine.
- Fixed watch mode repeatedly processing blank captures and accepting unsafe output paths.
- Fixed temporary-file collisions and incomplete cleanup in the CLI, Shortcuts, and CLI installer.
- Fixed the CLI installer accepting invalid downloads and preserving stale executable permissions.
- Fixed release signing and notarization cleanup paths that could leave sensitive temporary files behind.
- Fixed screen-coordinate conversion on displays with different scale factors.

## Testing

- Added regression coverage for OCR engine replacement, Unicode URL detection, watch-mode paths, table formatting, timeouts, LLM session isolation, endpoint validation, and image preprocessing.

# v2.0.0 (2026-02-13)

# TRex v2.0.0 Release Notes

## ✨ New Features

### Table Detection
- **Vision-based detection**: Uses macOS 26+ document recognition for table extraction
- **LLM fallback**: Falls back to AI-based table detection on older systems
- **Multiple formats**: Export tables as Markdown, CSV, or plain text
- **Menu bar toggle**: Quick access to table detection settings

### LLM Integration
- **AI-powered OCR**: Use OpenAI, Anthropic, Ollama, or Apple Intelligence for vision-based text recognition
- **Smart post-processing**: Automatically format, correct, or transform captured text with LLM
- **Separate provider configuration**: Choose different providers for OCR vs post-processing
- **On-device processing**: Apple Intelligence runs locally with no API calls (macOS 15.1+)
- **Network-aware fallback**: Automatically falls back to built-in OCR when offline

### Multi-Region Capture
- **Batch selection**: Select multiple screen regions in a single capture session
- **Combined results**: OCR results from all regions are merged together
- **Optional LLM processing**: Post-process combined text with AI
- **Up to 50 regions**: Capture complex layouts in one go

### Watch Mode
- **Continuous monitoring**: Monitor a screen region and automatically capture when content changes
- **Interactive region selection**: Draw regions with a visual overlay
- **Floating control panel**: Start, pause, and reselect regions on the fly
- **Multiple output modes**: Append to clipboard, write to file, or stream notifications
- **Smart detection**: SHA256-based change detection with configurable polling interval
- **URL scheme support**: Trigger watch mode via `trex://watch`

### Capture History
- **Persistent history**: All OCR captures saved with thumbnails
- **Quick access**: Last 5 captures available in menu bar submenu
- **History window**: Browse all captures via `trex://showHistory`
- **Configurable storage**: Set max entries (1–10,000)
- **One-click copy**: Quickly copy any previous capture to clipboard


## 🐛 Bug Fixes

### CLI Improvements
- Fixed CLI not exiting after stdin EOF (#61)
- Added back Intel Support
- Improved temp file handling with UUID-based paths

### Language Recognition
- Added Turkish (tr-TR) to Vision OCR fallback language sets (#62)
- Fixed language code normalization to handle underscore format (#65)

### UI Fixes
- Fixed Quick Setup content overflow with scrollable language grid (#63)
- Added confirmation dialog when hiding menu bar icon with recovery instructions (#60)

## 🔗 Links

- [Full Changelog](https://github.com/amebalabs/TRex/compare/v1.9.1...v2.0.0)
- [GitHub Release](https://github.com/amebalabs/TRex/releases/tag/v2.0.0)

# v2.0.0 (2026-02-13)

# TRex v2.0.0 Release Notes

## ✨ New Features

### Table Detection
- **Vision-based detection**: Uses macOS 26+ document recognition for table extraction
- **LLM fallback**: Falls back to AI-based table detection on older systems
- **Multiple formats**: Export tables as Markdown, CSV, or plain text
- **Menu bar toggle**: Quick access to table detection settings

### LLM Integration
- **AI-powered OCR**: Use OpenAI, Anthropic, Ollama, or Apple Intelligence for vision-based text recognition
- **Smart post-processing**: Automatically format, correct, or transform captured text with LLM
- **Separate provider configuration**: Choose different providers for OCR vs post-processing
- **On-device processing**: Apple Intelligence runs locally with no API calls (macOS 15.1+)
- **Network-aware fallback**: Automatically falls back to built-in OCR when offline

### Multi-Region Capture
- **Batch selection**: Select multiple screen regions in a single capture session
- **Combined results**: OCR results from all regions are merged together
- **Optional LLM processing**: Post-process combined text with AI
- **Up to 50 regions**: Capture complex layouts in one go

### Watch Mode
- **Continuous monitoring**: Monitor a screen region and automatically capture when content changes
- **Interactive region selection**: Draw regions with a visual overlay
- **Floating control panel**: Start, pause, and reselect regions on the fly
- **Multiple output modes**: Append to clipboard, write to file, or stream notifications
- **Smart detection**: SHA256-based change detection with configurable polling interval
- **URL scheme support**: Trigger watch mode via `trex://watch`

### Capture History
- **Persistent history**: All OCR captures saved with thumbnails
- **Quick access**: Last 5 captures available in menu bar submenu
- **History window**: Browse all captures via `trex://showHistory`
- **Configurable storage**: Set max entries (1–10,000)
- **One-click copy**: Quickly copy any previous capture to clipboard


## 🐛 Bug Fixes

### CLI Improvements
- Fixed CLI not exiting after stdin EOF (#61)
- Added back Intel Support
- Improved temp file handling with UUID-based paths

### Language Recognition
- Added Turkish (tr-TR) to Vision OCR fallback language sets (#62)
- Fixed language code normalization to handle underscore format (#65)

### UI Fixes
- Fixed Quick Setup content overflow with scrollable language grid (#63)
- Added confirmation dialog when hiding menu bar icon with recovery instructions (#60)

## 🔗 Links

- [Full Changelog](https://github.com/amebalabs/TRex/compare/v1.9.1...v2.0.0)
- [GitHub Release](https://github.com/amebalabs/TRex/releases/tag/v2.0.0)

# v1.9.1 (2025-11-05)

# TRex v1.9.1 Release Notes

## ✨ New Features

### Command Line Tool
- **In-app CLI installer**: Added one-click installation of the TRex command-line tool directly from the app's preferences window
- **User-local installation**: Installs to `~/.local/bin/trex` with no admin privileges required

## 🐛 Bug Fixes

### Language Recognition
- **Fixed language code normalization**: Resolved issues with Czech (and potentially other) language recognition where language codes with underscores (`cs_CZ`) weren't being properly converted to the hyphen format (`cs-CZ`) required by Apple Vision OCR
- **Fixed engine selection**: Corrected issue where Tesseract engine was being selected even when disabled in preferences, causing fallback to incorrect engines with poor results
- **Language identifier handling**: Improved `LanguageCodeMapper.standardize()` to properly handle locale-based language codes

### Image Preprocessing
- **Enhanced text recognition accuracy**: Added automatic image preprocessing with:
  - +30% contrast enhancement
  - +10% brightness adjustment
  - +10% saturation boost
- These improvements help recognize low-contrast and light-colored text more reliably

## 🔗 Links

- [Full Changelog](https://github.com/amebalabs/TRex/compare/v1.9.0...v1.9.1)
- [GitHub Release](https://github.com/amebalabs/TRex/releases/tag/v1.9.1)

# v1.9.1-BETA-3 (2025-11-05)

# TRex v1.9.1-BETA-3 Release Notes

## 🛠 Fixes

- Improving CLI downloader

# v1.9.1-BETA-2 (2025-11-04)

# TRex v1.9.1-BETA-2 Release Notes

## 🛠 Fixes

- **Release pipeline reliability**: Resolved GitHub Actions caching conflicts by moving the CLI binary into an isolated build cache directory, preventing restore failures when staging artifacts for signing and notarization.
- **Notarization flow guardrails**: Ensured the CLI binary stays signed/notarized in-place, simplifying the notarization submission and reducing chances of entitlement-related errors during packaging.

## 🔧 Improvements

- **CI transparency**: Added targeted logging around staging the CLI artifact during signing and release so troubleshooting future release runs is faster.

## ✅ Deployment Notes

- This build is intended to exercise the full release pipeline end-to-end. Tag the repository with `v1.9.1-BETA-2` to trigger the release workflow once you are ready.

# v1.9.1-BETA-1 (2025-10-15)

# TRex v1.9.1-BETA-1 Release Notes

## 🐛 Bug Fixes

### Czech Language OCR Fix
- **Fixed language code normalization**: Resolved issues with Czech (and potentially other) language recognition where language codes with underscores (`cs_CZ`) weren't being properly converted to the hyphen format (`cs-CZ`) required by Apple Vision OCR
- **Fixed engine selection**: Corrected issue where Tesseract engine was being selected even when disabled in preferences, causing fallback to incorrect engines with poor results
- **Language identifier handling**: Improved `LanguageCodeMapper.standardize()` to properly handle locale-based language codes

### Image Preprocessing
- **Enhanced text recognition accuracy**: Added automatic image preprocessing with:
  - +30% contrast enhancement
  - +10% brightness adjustment
  - +10% saturation boost
- These improvements help recognize low-contrast and light-colored text more reliably

### OCR Engine Management
- **Better engine routing**: Made `OCRManager.engines` publicly readable to allow proper engine filtering based on user preferences
- **Explicit Vision engine selection**: Ensures Apple Vision is used when Tesseract is disabled

## 🔧 Improvements

### Developer Experience
- **Enhanced logging**: Added comprehensive debug logging throughout the OCR pipeline, including:
  - Language selection decisions
  - Engine routing information
  - Recognition results with confidence scores
  - Alternate recognition candidates for debugging

### Code Quality
- **Removed unnecessary entitlements**: Cleaned up app entitlements file by removing unneeded permissions

## 📝 Technical Details

This release primarily addresses language recognition issues that could affect users working with Czech and potentially other languages where locale-based language codes (containing underscores or region identifiers) weren't being properly standardized for the Vision framework.

# v1.9.1-BETA-1 (2025-10-15)

# TRex v1.9.1-BETA-1 Release Notes

## 🐛 Bug Fixes

### Czech Language OCR Fix
- **Fixed language code normalization**: Resolved issues with Czech (and potentially other) language recognition where language codes with underscores (`cs_CZ`) weren't being properly converted to the hyphen format (`cs-CZ`) required by Apple Vision OCR
- **Fixed engine selection**: Corrected issue where Tesseract engine was being selected even when disabled in preferences, causing fallback to incorrect engines with poor results
- **Language identifier handling**: Improved `LanguageCodeMapper.standardize()` to properly handle locale-based language codes

### Image Preprocessing
- **Enhanced text recognition accuracy**: Added automatic image preprocessing with:
  - +30% contrast enhancement
  - +10% brightness adjustment
  - +10% saturation boost
- These improvements help recognize low-contrast and light-colored text more reliably

### OCR Engine Management
- **Better engine routing**: Made `OCRManager.engines` publicly readable to allow proper engine filtering based on user preferences
- **Explicit Vision engine selection**: Ensures Apple Vision is used when Tesseract is disabled

## 🔧 Improvements

### Developer Experience
- **Enhanced logging**: Added comprehensive debug logging throughout the OCR pipeline, including:
  - Language selection decisions
  - Engine routing information
  - Recognition results with confidence scores
  - Alternate recognition candidates for debugging

### Code Quality
- **Removed unnecessary entitlements**: Cleaned up app entitlements file by removing unneeded permissions

## 📝 Technical Details

This release primarily addresses language recognition issues that could affect users working with Czech and potentially other languages where locale-based language codes (containing underscores or region identifiers) weren't being properly standardized for the Vision framework.

# v1.9.0 (2025-10-15)

# TRex v1.9.0 Release Notes

## ✨ What's New

### Enhanced Language Support
- **Tesseract OCR Engine**: Added support for 100+ languages through Tesseract OCR
- **Intelligent Engine Selection**: TRex automatically chooses the best OCR engine (Apple Vision or Tesseract) based on the selected language
- **Comprehensive Language Coverage**: Now supports languages from Afrikaans to Yoruba, including complex scripts like Arabic, Chinese, Japanese, and many more

### Automatic Updates
- **Sparkle Integration**: TRex now supports automatic updates! The app checks for new versions and notifies you when updates are available
- **Manual Check**: Check for updates anytime from Settings → General or the menu bar
- **Beta Channel**: Opt into beta updates to get early access to new features

### Compatibility
- Fixed compatibility with macOS 15.0+ for Option (⌥) symbol display
- Requires macOS 13.0+ for enhanced OCR features

# v1.9.0-BETA-5 (2025-10-15)

# TRex v1.9.0-BETA-5 Release Notes

## 🐛 Bug Fixes

### Tesseract Language Download Fixes
- **Fixed language mapping**: Added comprehensive ISO 639-1 to ISO 639-3 mapping for ~75 additional languages
- **Resolved download failures**: Languages like Slovak (sk), Romanian (ro), Bulgarian (bg), Croatian (hr), Indonesian (id), and many more now download correctly
- Previously, only 27 languages were mapped, causing "Language not supported" errors for the remaining 80+ languages that Tesseract supports
- Tesseract language downloads now work for all 107 supported languages

## 🔧 Improvements

### Auto-Update Configuration
- Fixed GitHub Pages URLs to use correct repository path (amebalabs.github.io/TRex)
- Streamlined release workflow to deploy directly to main branch
- Improved appcast feed configuration for more reliable update delivery

## 📝 Technical Details

- Comprehensive language code mapping now covers all languages supported by both Apple Vision Framework and Tesseract OCR
- Bidirectional mapping ensures proper conversion between ISO 639-1 (Vision) and ISO 639-3 (Tesseract) codes

