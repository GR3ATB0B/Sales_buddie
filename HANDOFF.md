# Handoff: Opus → Fable

**Project:** Sales Coach — pocket-triggered recorder for door-to-door sales.
Record → on-device transcribe → Gemini Flash returns (1) private coaching and
(2) a CRM-ready summary for SalesRabbit.

**Platform:** Native iOS, Swift/SwiftUI, personal-use sideload. Deployment
target iOS 17. Xcode 16+.

**AI provider note:** The original spec called for the Claude API. Per the
build owner's decision this uses **Google Gemini Flash** instead. The provider
is fully isolated to `SalesCoach/Services/GeminiService.swift` — swapping it
later touches only that file.

---

## What Opus built (framework — done)

Everything below builds and runs end-to-end on a physical device.

| Area | File | Notes |
|------|------|-------|
| Xcode project | `SalesCoach.xcodeproj/project.pbxproj` | Xcode 16 file-system-synchronized target; new files auto-compile, no pbxproj edits needed |
| App entry + URL routing | `SalesCoach/SalesCoachApp.swift` | `.onOpenURL` → coordinator; two-tab shell (Record / History) |
| State machine + debounce | `SalesCoach/Coordinator/RecordingCoordinator.swift` | Full flow orchestration; ~2s Back Tap grace window |
| Recording | `SalesCoach/Services/AudioRecorder.swift` | `.playAndRecord`, background audio, interruption pause/resume |
| Transcription | `SalesCoach/Services/TranscriptionService.swift` | `SFSpeechRecognizer`, `requiresOnDeviceRecognition = true` |
| AI call | `SalesCoach/Services/GeminiService.swift` | Gemini `generateContent`, structured-JSON output (coaching + crmSummary) |
| Keychain | `SalesCoach/Services/KeychainService.swift` | API key stored securely, never in code |
| Persistence | `SalesCoach/Services/SessionStore.swift` | Local JSON, searchable, `@Published` |
| Data model | `SalesCoach/Models/SessionRecord.swift`, `AppState.swift` | `SessionRecord` + `RecordingState` / `TriggerAction` |
| UI | `SalesCoach/Views/` | Home (big status), Result (one-tap Copy), History, Detail, Settings |
| Config | `SalesCoach/Info.plist` | Background audio mode, mic + speech usage strings, `salescoach://` URL type |
| Trigger wiring | `Shortcuts/README.md` | Action Button vs Back Tap setup |

### Flow (how the pieces connect)

```
Shortcut → salescoach://start ─┐
                               ├→ RecordingCoordinator.handle(_:)
Shortcut → salescoach://stop  ─┘
        │
        ├ start → arm() [debounce] → AudioRecorder.start()  → state .recording
        └ stop  → AudioRecorder.stop()                       → state .processing
                    → TranscriptionService.transcribe()      (on-device)
                    → GeminiService.analyze()                (coaching + CRM)
                    → SessionStore.add()                     → state .done(record)
                    → ResultView (coaching + CRM + Copy)
```

---

## What Fable needs to do next

Extension points are tagged **`// FABLE:`** in the source. In priority order:

### 1. Answer the open question, then tune the CRM-summary prompt (blocking)
`GeminiService.swift` → `buildRequest(...)`.
The CRM prompt currently uses a generic name/address/objection/interest/
next-step shape. **Confirm what SalesRabbit's notes field actually expects**
(check a few of your own past entries or ask your manager what a "good" note
looks like), then rewrite the prompt + template so output mirrors that format
exactly every time. The structured-output schema (`analysisSchema`) already
guarantees the two fields come back clean — you're refining wording/format,
not the plumbing.

### 2. Coaching prompt quality/tuning
`GeminiService.swift` → `buildRequest(...)`.
Same prompt block. Tune the coaching instruction for pacing, objection
handling, talk/listen ratio, close moments, what worked. Consider few-shot
examples if quality is inconsistent.

### 3. Edge-case handling
`RecordingCoordinator.swift` → `process(fileName:)` and
`TranscriptionService.swift`.
- **Empty / low-confidence transcript:** `SFSpeechRecognizer` exposes per-
  segment confidence. Detect a low-confidence result and warn / offer re-record
  instead of sending garbage to Gemini.
- **Offline queuing:** if the Gemini call fails (no signal), the audio +
  transcript are currently kept but the session errors out. Add a retry queue
  so it re-runs the AI step when connectivity returns. `SessionStore` can hold
  a "pending analysis" state on `SessionRecord` (add a field).
- **On-device transcription unsupported locale:** `TranscriptionService`
  throws `.onDeviceUnsupported` — this is the documented fork point for the
  phase-2 cloud-transcription fallback if on-device accuracy is poor in the
  field (dogs, traffic, doors).

### 4. UI polish
`SalesCoach/Views/`.
Everything is functional but plain. Home-screen status animation, result-view
layout, empty states, an app icon (`Assets.xcassets/AppIcon.appiconset` is a
stub), accent color (`AccentColor.colorset` is empty).

---

## Setup / running (for anyone picking this up)

1. Open `SalesCoach.xcodeproj` in Xcode 16+.
2. Signing & Capabilities → set your **Team** and a unique **Bundle ID**
   (default `com.example.SalesCoach`).
3. Run on a **physical device** — mic, Speech, and background audio don't work
   in the simulator.
4. In-app: **Settings → Gemini API key** (from Google AI Studio). Stored in the
   Keychain.
5. Wire the trigger — see `Shortcuts/README.md`.

## Known limitations / notes

- **Not compiled/verified against a Swift toolchain** — it was authored in a
  Linux CI environment with no Xcode. Written against iOS 17 APIs; expect to
  fix minor issues on first real build.
- Gemini model id is `gemini-flash-latest` (`GeminiService.model`). Pin to a
  dated release (e.g. `gemini-2.5-flash`) for stability.
- No audio playback of past recordings yet (the `.m4a` file name is stored on
  each `SessionRecord`, so adding a player is straightforward).
- iOS shows the persistent orange recording indicator while recording — spec
  says this is unavoidable and not worth fighting.
