# Wiring the pocket-safe trigger

The app exposes a URL scheme that a Shortcut calls:

- `salescoach://start` — start recording
- `salescoach://stop` — stop and kick off processing

Both are handled in `SalesCoachApp.onOpenURL`. Pick **one** hardware trigger
based on your iPhone.

## Option A — Action Button (iPhone 15 Pro / 16 series)

Low false-trigger risk since it's a distinct physical button.

1. Create a Shortcut named **Sales Coach Start**:
   - Action: **Open URLs** → `salescoach://start`
2. Create a second Shortcut **Sales Coach Stop**:
   - Action: **Open URLs** → `salescoach://stop`
3. Settings → Action Button → **Shortcut** → choose Sales Coach Start.
   - To use the same button for stop, build a single toggle Shortcut that
     tracks state, or assign start/stop to separate triggers.

## Option B — Back Tap (all iPhones)

Higher false-trigger risk in a pocket, so the app builds in a debounce: on
`start` it buzzes and waits ~2 seconds; a second `start` inside that window
cancels (an accidental bump won't record a client). See
`RecordingCoordinator.arm()`.

1. Create the same two **Open URLs** Shortcuts as above.
2. Settings → Accessibility → Touch → **Back Tap**
   - **Double Tap** → Sales Coach Start
   - **Triple Tap** → Sales Coach Stop

## Notes

- iOS shows the persistent orange recording indicator while recording. Expected.
- The Shortcut only needs to *open the URL*; all logic lives in the app.
- The verb is accepted as either the URL host (`salescoach://start`) or the
  first path component (`salescoach:///start`).
