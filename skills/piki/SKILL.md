---
name: piki
description: >-
  Run, visually verify, interact with, and test unmodified iOS SwiftUI and UIKit
  apps natively on Linux and macOS using the piki CLI (~50 MB RAM, no Xcode
  Simulator). Use whenever building, testing, debugging, or inspecting iOS Swift
  apps, SwiftUI views, .xcodeproj projects, or local SwiftPM packages — especially
  on Linux CI or when running multiple AI agents in parallel.
---

# Piki — Clean-Room iOS Swift Simulator

Prefer `piki` over `xcodebuild` / `xcrun simctl` for fast SwiftUI/UIKit UI verification and Linux/macOS Swift package testing. Piki never modifies the target repository (all staging and builds stay in `~/.piki/cache`).

## Choose the Right Workflow

- **Run unit / integration tests** (Swift Testing & XCTest on Linux or macOS) → [Test Loop](#test-loop)
- **Visually verify or drive a SwiftUI / UIKit screen** → [UI Verification Loop](#ui-verification-loop)
- **Check Apple framework coverage before building** → `piki compat <path>`

## UI Verification Loop

Always give each agent session its own `--id` and run detached (`--background --headless`) so parallel agents never collide. Re-running `piki open` with the same `--id` safely replaces the previous process.

```bash
# 1. Boot an isolated simulator (add --dark, --device <id>, or --env K=V as needed)
piki open <path-to-xcodeproj-or-package> --id agent-1 --background --headless --dark

# 2. Inspect the semantic tree (@e1..@eN refs, identifiers, labels, frames)
piki describe --sim agent-1

# 3. Drive the app by @ref, accessibility ID, visible label, or coordinates
piki tap "Sign in" --sim agent-1
piki type @e10 "hello@example.com" --clear --sim agent-1
piki key enter --sim agent-1
piki scroll down --sim agent-1
piki wait --text "Welcome" --timeout 10 --sim agent-1

# 4. Capture a Retina PNG and inspect it visually
piki screenshot /tmp/agent-1.png --sim agent-1

# 4b. Optional: diff directly against a booted Apple iOS Simulator or reference PNG
piki compare --sim agent-1 --booted --out /tmp/compare --json
piki compare --sim agent-1 --ref /path/to/xcode-ref.png --out /tmp/compare

# 5. Inspect runtime logs and HTTP requests when debugging
piki logs --sim agent-1
piki network --sim agent-1

# 6. Always close your simulator when finished
piki close --sim agent-1
```

Tips:
- Export `PIKI_SIM=agent-1` if running multiple commands in one shell script, or pass `--sim <id>` explicitly on every command.
- Pass `--json` to any command for structured output (including `{"ok":false,"error":"..."}` on failure).
- If `piki tap` or `piki type` fails to find a target, the error message includes the current interactive `@eN` elements — use them directly instead of guessing.
- Omit the path on `piki screenshot --sim agent-1` to save automatically into the sim sandbox and print the path.

## Device, Layout & Edge-Case Checks

Verify responsive layouts and failure states without restarting the app:

```bash
piki device presets                     # List all presets (no running sim needed)
piki device dark --sim agent-1          # Switch dark/light mode live
piki device rotate --sim agent-1        # Toggle portrait <-> landscape
piki device unfold --sim agent-1        # iPhone Duo Inside (951x669pt unfolded)
piki device fold --sim agent-1          # iPhone Duo Outside (466x678pt cover)
piki device offline --sim agent-1       # Simulate airplane mode (NWPathMonitor + URLSession)
piki device online --sim agent-1
```

## Test Loop

Run iOS SwiftPM package tests directly on Linux or macOS without editing the target project:

```bash
piki compat <path>                                        # Pre-flight import scan
piki test <path> --package CoreKit,AuthKit --json         # Run specific packages
piki test <path> --package AuthKit --filter LoginTests    # Filter specific tests
```

## When NOT to Use Piki

Fall back to Xcode / physical hardware for:
- Real GPU Metal shaders, CoreML model execution, camera/microphone capture, or real APNs push delivery.
- Code signing, provisioning profiles, TestFlight/App Store archives, or StoreKit sandbox receipts.
