# Sales Coach

Pocket-triggered audio recorder for door-to-door sales conversations. One
trigger starts recording, one stops it. On stop it transcribes **on-device**,
then sends the transcript to **Gemini Flash** for two outputs:

1. **Coaching feedback** — private pitch coaching, for the rep only.
2. **CRM summary** — formatted to paste into SalesRabbit's notes field.

Native iOS, Swift/SwiftUI. Personal-use sideload (not App Store).

## Status: MVP

The framework plus the tuning/edge-case/polish pass are done — the app is a
working MVP end-to-end. The `// FABLE:` markers remain as the future tuning
points (prompt wording, cloud-transcription fallback), but nothing is a stub.

### What's wired

| Area | File |
|------|------|
| App entry + URL-scheme routing + foreground retry | `SalesCoach/SalesCoachApp.swift` |
| Recording state machine + debounce + retry queue | `SalesCoach/Coordinator/RecordingCoordinator.swift` |
| Background audio recording + interruptions | `SalesCoach/Services/AudioRecorder.swift` |
| On-device transcription + confidence scoring | `SalesCoach/Services/TranscriptionService.swift` |
| **Gemini Flash** AI call (coaching + structured CRM) | `SalesCoach/Services/GeminiService.swift` |
| Reachability watcher for offline retry | `SalesCoach/Services/NetworkMonitor.swift` |
| Keychain API-key storage | `SalesCoach/Services/KeychainService.swift` |
| Local JSON persistence | `SalesCoach/Services/SessionStore.swift` |
| UI (home / result / history / detail / settings) | `SalesCoach/Views/` |
| App icon + accent color | `SalesCoach/Assets.xcassets/` |
| Info.plist (background mode, perms, URL scheme) | `SalesCoach/Info.plist` |
| Trigger wiring guide | `Shortcuts/README.md` |

### What the MVP pass added on top of the framework

- **Structured CRM note.** Gemini returns discrete fields (disposition,
  interest, prospect, objection, next step, follow-up, notes); the pasted note
  is assembled in code so it has the **same shape every time**. Model pinned to
  `gemini-2.5-flash`.
- **Sharper coaching prompt** — direct, bulleted, next-door-focused feedback.
- **Low-confidence guard.** On-device transcripts below a confidence threshold
  are held back from the AI and flagged so the rep can re-record or analyze
  anyway instead of getting a summary of garbage.
- **Offline retry queue.** If the AI call fails while offline, the transcript is
  saved as *pending* and re-analyzed automatically on reconnect (or app
  foreground) — nothing is lost in the field.
- **UI polish.** Pulsing live indicator, result/detail status banners with a
  Retry / "Analyze anyway" action, history status badges, an API-key setup
  nudge, an app icon, and an accent color.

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

## Remaining tuning (optional)

The CRM note now emits a fixed set of labeled fields (Disposition / Interest /
Prospect / Objection / Next step / Follow-up / Notes) via a code-side template,
so its shape is consistent every run. If SalesRabbit expects a specific field
order or wording, adjust `CRMFields.formattedNote` and the field guidance in
`buildRequest` in `GeminiService.swift` — the plumbing stays the same.

## Permissions

First run asks for **Microphone** and **Speech Recognition**. Both are required;
usage strings are in `Info.plist`.
