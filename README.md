# Sales Coach

Pocket-triggered audio recorder for door-to-door sales conversations. One
trigger starts recording, one stops it. On stop it transcribes **on-device**,
then sends the transcript to **Gemini Flash** for two outputs:

1. **Coaching feedback** — private pitch coaching, for the rep only.
2. **CRM summary** — formatted to paste into SalesRabbit's notes field.

Native iOS, Swift/SwiftUI. Personal-use sideload (not App Store).

## Status: Opus framework

This is the framework scaffolding. It builds and runs end-to-end; the parts
marked **`// FABLE:`** in the source are the tuning/polish extension points
(prompt wording, CRM template, richer edge-case handling).

### What's wired

| Area | File |
|------|------|
| App entry + URL-scheme routing | `SalesCoach/SalesCoachApp.swift` |
| Recording state machine + debounce | `SalesCoach/Coordinator/RecordingCoordinator.swift` |
| Background audio recording + interruptions | `SalesCoach/Services/AudioRecorder.swift` |
| On-device transcription | `SalesCoach/Services/TranscriptionService.swift` |
| **Gemini Flash** AI call (coaching + CRM) | `SalesCoach/Services/GeminiService.swift` |
| Keychain API-key storage | `SalesCoach/Services/KeychainService.swift` |
| Local JSON persistence | `SalesCoach/Services/SessionStore.swift` |
| UI (home / result / history / settings) | `SalesCoach/Views/` |
| Info.plist (background mode, perms, URL scheme) | `SalesCoach/Info.plist` |
| Trigger wiring guide | `Shortcuts/README.md` |

> **AI provider:** the spec originally called for the Claude API; per the build
> owner's decision this uses **Google Gemini Flash** (`generativelanguage.googleapis.com`)
> instead. The provider is isolated to `GeminiService.swift`, so swapping it out
> later only touches that one file.

## Setup

1. Open `SalesCoach.xcodeproj` in Xcode 16+.
2. Set your own **Team** and a unique **Bundle Identifier** on the target
   (Signing & Capabilities). The default is `com.example.SalesCoach`.
3. Build & run on a physical device (mic + Speech + background audio need real
   hardware; the simulator can't record).
4. In the app: **Settings → Gemini API key** and paste a key from Google AI
   Studio. It's stored in the iOS Keychain, never in code.
5. Wire the Action Button or Back Tap trigger — see `Shortcuts/README.md`.

### Deployment (from the spec)

- **Phase 1:** free Apple ID sideload via Xcode. The app expires after 7 days;
  reconnect to the Mac and reinstall weekly.
- **Phase 2:** $99/yr Apple Developer account for ~1-year signing. No App Store
  submission either way.

## Open question (for the CRM prompt)

The CRM-summary prompt in `GeminiService.swift` uses a generic
name/address/objection/interest/next-step shape. Confirm what SalesRabbit's
notes field actually expects and refine the prompt/template to mirror it
exactly. This is the `// FABLE:` block in `buildRequest`.

## Permissions

First run asks for **Microphone** and **Speech Recognition**. Both are required;
usage strings are in `Info.plist`.
