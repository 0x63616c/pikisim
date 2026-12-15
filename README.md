<div align="center">

<img src="docs/assets/piki-logo.png" alt="Piki Logo" width="140" />

# Piki

**Clean-room iOS Swift simulator for Linux CI, local dev, and parallel AI agents.**

Run unmodified iOS SwiftUI & UIKit apps and Swift Testing suites natively on **Linux** and **macOS** — no Xcode Simulator, no macOS CI runners, ~50 MB RAM per instance.

[![Website](https://img.shields.io/badge/Website-piki-FF5A36)](https://0x63616c.github.io/pikisim/)
[![Documentation](https://img.shields.io/badge/Docs-Read%20Guide-18181B)](https://0x63616c.github.io/pikisim/docs/)
[![Swift 6.2+](https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-Linux%20%7C%20macOS-18181B)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-22C55E.svg)](LICENSE)

[**Website**](https://0x63616c.github.io/pikisim/) · [**Documentation**](https://0x63616c.github.io/pikisim/docs/) · [Quick Start](#quick-start) · [Screenshots](#screenshots) · [Examples](#bundled-examples) · [CLI Reference](#cli-reference) · [Architecture](#architecture)

</div>

---

## Why Piki?

Running iOS apps and tests today hits two expensive walls:

1. **CI lock-in** — GitHub Actions macOS runners cost ~10× more than Linux runners and still take minutes to boot CoreSimulator.
2. **Parallel agent bottleneck** — Running 6–10 AI coding agents locally with Xcode Simulators burns 30+ GB of RAM and pegs every CPU core.

**Piki** compiles your unmodified `.xcodeproj` or SwiftPM iOS project directly against a clean-room Swift implementation of SwiftUI, UIKit, CoreGraphics, and iOS system frameworks, executes it as a fast native binary, and exposes a deterministic agent CLI, headless Retina PNG rasterizer, and live multi-simulator browser UI.

| | Xcode Simulator | **Piki** |
|---|---|---|
| **Host OS** | macOS only | **Linux & macOS** |
| **Memory per simulator** | ~3–5 GB RAM | **~50 MB RAM** |
| **Cold boot** | 15–45 seconds | **< 1 second** |
| **Parallel AI agents** | 2–3 before swap | **20+ isolated sandboxes** |
| **Target repo changes** | None | **Zero** (stages into `~/.piki/cache`) |
| **Headless PNG screenshots** | `simctl` + Metal | **Built-in pure-Swift + C rasterizer** (TrueType + SVG) |
| **Foldables & device presets** | Heavy runtime images | **Instant switching** (incl. **iPhone Duo** Outside & Inside) |

---

## Screenshots

### Headless Retina Rendering (`Examples/KansoApp`)

Rendered directly on CPU by `PikiRaster` with custom `.xcassets` vector SVGs (`KansoMark.svg`, template tab bar icons), custom SwiftUI `ButtonStyle`s, dark-mode theming, and instant **iPhone Duo** unfolding:

<table>
  <tr>
    <td align="center" width="27%">
      <img src="docs/assets/kanso-welcome.png" alt="KansoApp Welcome screen rendered by Piki" width="235" /><br />
      <sub><b>KansoApp — Welcome</b> (iPhone 16 Pro, dark)</sub>
    </td>
    <td align="center" width="27%">
      <img src="docs/assets/kanso-studio.png" alt="KansoApp Focus Studio rendered by Piki" width="235" /><br />
      <sub><b>KansoApp — Studio</b> (custom SVG tab bar)</sub>
    </td>
    <td align="center" width="46%">
      <img src="docs/assets/kanso-duo-inside.png" alt="KansoApp unfolded on iPhone Duo Inside display" width="410" /><br />
      <sub><b>KansoApp — iPhone Duo (Inside)</b> (951×669pt unfolded)</sub>
    </td>
  </tr>
</table>

### Live Multi-Simulator Browser UI (`piki ui`)

Inspect all running agents side-by-side in a zero-dependency web dashboard with interactive click/scroll/type, device & orientation switchers, iPhone Duo fold/unfold, live semantic tree, OSLog stream, and HTTP network inspector:

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/ui-fleet-dark.png" alt="Piki Multi-Sim Overview in Dark Mode" width="100%" /><br />
      <sub><b>Multi-Sim Fleet</b> — parallel isolated instances + live semantic tree</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/ui-duo-inspector.png" alt="Piki iPhone Duo Device Inspector" width="100%" /><br />
      <sub><b>iPhone Duo Inspector</b> — live fold/unfold, orientation, appearance & network</sub>
    </td>
  </tr>
</table>

---

## Quick Start

### Install

Requires **Swift 6.2+** on macOS or Linux (`libsqlite3-dev` on Linux if your app uses SQLite/GRDB).

```bash
git clone https://github.com/0x63616c/pikisim.git
cd pikisim
./scripts/install.sh
```

This builds a release `piki` binary, installs it to `~/.local/bin/piki`, copies bundled Web UI resources beside it, and records the SDK root in `~/.piki/piki-root` so `piki` works from any project directory.

### Run an iOS app

```bash
# Open any bundled example, SwiftPM app, .xcodeproj, or single .swift file
piki open Examples/KansoApp --dark

# Open an Xcode project in background for an AI agent, passing launch env vars
piki open path/to/MyApp.xcodeproj --id agent-1 --background --headless --dark --env MY_START_SCREEN=welcome

# Inspect the live accessibility & layout tree
piki describe

# Interact using @ref handles, accessibility IDs, visible labels, or x y coordinates
piki tap "Sign in"
piki type @e3 "Ship Piki v1"
piki key enter

# Capture a crisp Retina PNG screenshot (path optional; works headlessly on Linux!)
piki screenshot screen.png

# Switch devices, rotate, or fold/unfold iPhone Duo live
piki device unfold
piki device rotate
piki device offline

# Inspect or clear live OSLog output and HTTP traffic
piki logs
piki network

# Launch the multi-simulator browser dashboard
piki ui

# Clean up
piki close --all
```

### Use with AI Coding Agents

Piki ships with an Agent Skill at [skills/piki/SKILL.md](skills/piki/SKILL.md) so AI coding agents (Antigravity, Claude Code, Codex, Cursor, etc.) automatically use `piki` for fast iOS testing and visual verification instead of booting Xcode Simulators:

```bash
# Automatically linked by ./scripts/install.sh if ~/.agents/skills exists, or link manually:
ln -sfn "$PWD/skills/piki" ~/.agents/skills/piki
```

### Run iOS Swift Testing & XCTest suites on Linux CI

```bash
# Discovers local SwiftPM packages from .xcodeproj or directory, stages them cleanly
# (without touching your repo), and runs all tests against Piki's clean-room SDK
piki test path/to/MyApp.xcodeproj

# Filter specific packages or test names, with machine-readable JSON output
piki test path/to/MyApp.xcodeproj --package CoreKit,AuthKit --json

# Pre-flight compatibility scan before migrating a repo
piki compat path/to/MyApp.xcodeproj
```

---

## Bundled Examples

Every example in `Examples/` compiles and runs natively on macOS and Linux with `piki open`:

| Example | Highlights | Command |
|---|---|---|
| **`Examples/KansoApp`** | Multi-screen focus studio with custom `.xcassets` SVGs, custom `ButtonStyle`s, dark mode, sign-in flow, and iPhone Duo responsive layout | `piki open Examples/KansoApp --env PIKI_COLOR_SCHEME=dark` |
| **`Examples/TodoApp`** | `NavigationStack`, `TextField`, `Toggle`, `ScrollView`, sheet presentation, and state updates | `piki open Examples/TodoApp` |
| **`Examples/CounterApp`** | Minimal SwiftUI `@State` + button actions for fast smoke testing | `piki open Examples/CounterApp` |

---

## CLI Reference

When a single simulator is running, `--sim` is optional. For parallel agents, pass `--sim <id>` or set `PIKI_SIM=<id>`. Every command supports `--help` and `--json`.

### Lifecycle & Viewer

| Command | Description |
|---|---|
| `piki open [path]` | Compile & boot an `.xcodeproj`, SwiftPM package, or `.swift` file (defaults to `.`). Supports `--device`, `--dark` / `--light`, `--env KEY=VAL`, `--watch`, `--headless`, `--background`, `--id`, `--port`, `--target`, `--config`. |
| `piki ui [--port 4242]` | Launch the multi-simulator browser dashboard for all running sims. |
| `piki list` | List all active simulator instances (`ID`, `PID`, `APP`, `DEVICE`, `PROJECT`). |
| `piki close [--sim <id> \| --all]` | Gracefully shut down one or all simulators. |

### Agent Interaction

| Command | Description |
|---|---|
| `piki describe` | Print the compact semantic tree with `@e1`…`@eN` interactive refs and frames. |
| `piki tap <@ref \| id \| label \| x y>` | Tap a view by ref, accessibility identifier, visible label, or point coordinates. |
| `piki type [@ref] <text> [--clear]` | Type text into the focused or targeted `TextField` / `SecureField`. |
| `piki key <enter\|backspace\|escape\|tab>` | Send a keyboard key event. |
| `piki scroll <up\|down\|left\|right\|dx dy>` | Scroll a `ScrollView` / `List` (optionally targeted via `--ref`). |
| `piki back` | Pop the active `NavigationStack` or dismiss the topmost sheet/alert. |
| `piki wait --text <str> \| --ref <@ref>` | Poll until a label or element appears (supports `--timeout`). |
| `piki screenshot [out.png]` | Render a Retina PNG screenshot directly via `PikiRaster`. |

### Device, Orientation & iPhone Duo

| Command | Description |
|---|---|
| `piki device state` | Inspect current device preset, orientation, appearance, and offline state. |
| `piki device presets` | List all available device presets and dimensions (no running sim required). |
| `piki device preset <id>` | Switch between `iphone-18-pro`, `iphone-17-pro`, `iphone-16-pro`, `iphone-16`, `iphone-se`, `iphone-duo-outside`, `iphone-duo-inside`, `ipad-pro-13`. |
| `piki device portrait \| landscape \| rotate` | Change or toggle device orientation live. |
| `piki device fold \| unfold` | Switch instantly between **iPhone Duo Outside** (`466×678pt`) and **Inside** (`951×669pt`). |
| `piki device dark \| light` | Toggle system color scheme live. |
| `piki device offline \| online` | Simulate airplane mode (notifies `NWPathMonitor` and blocks `URLSession`). |
| `piki device photo <path>` | Inject a local image into the simulator's photo picker. |
| `piki device push <title> <body>` | Deliver a simulated push notification. |

### Inspection & CI

| Command | Description |
|---|---|
| `piki test [path]` | Run Swift Testing / XCTest suites across local packages (supports `--package`, `--filter`, `--fail-fast`, `--json`). |
| `piki compat [path]` | Scan a project's framework imports and report compatibility before building. |
| `piki logs [--clear]` | Inspect captured `OSLog` / `Logger` entries from the running app. |
| `piki network [--clear]` | Inspect captured `URLSession` HTTP requests, statuses, and latencies. |

---

## Architecture

```mermaid
flowchart LR
  Proj["Xcode / SwiftPM Project\n(Unmodified)"] --> Build["PikiBuild\nPBXProj · XCConfig · InfoPlistExpander\nPackageStager (.xcassets / .xcstrings / @Entry)"]
  Build --> SDK["Clean-Room Piki SDK\nSwiftUI · UIKit · CoreGraphics\nLinuxFoundation · SystemShims"]
  SDK --> App["Native App Binary\n(macOS & Linux, ~50 MB RAM)"]
  App <--> Sock["Per-Sim Unix Socket\n~/.piki/sims/<id>/sim.sock"]
  Sock <--> CLI["piki CLI\ndescribe · tap · type · device · test"]
  Sock <--> Raster["PikiRaster\nTrueType · Pure-Swift SVG · Retina PNG"]
  Sock <--> Viewer["PikiViewer\nLocalhost HTTP + Modular Web UI"]
```

### Module Map

- **`Sources/PikiProtocol`** — Shared wire protocol (`ControlRequest`/`ControlResponse`, `DisplayList`, `SemanticTree`, `DeviceProfile`, `OrientationMode`, `SimRegistry`).
- **`Sources/PikiRuntime`** — View reconciliation, `StateStore` (`@State`/`@Observable` + structural JSON snapshots for `--watch` hot reload), SwiftUI `LayoutEngine`, `ViewHost`, `UnixSocketServer`, `PikiLogStore`, and `PikiNetworkInterceptor`.
- **`Sources/PikiRaster` + `Sources/CPikiRaster`** — Zero-dependency Retina RGBA/PNG/JPEG rasterizer (`stb_truetype`, `stb_image`, `stb_image_write`) plus a pure-Swift 4× supersampled SVG vector rasterizer (`SVGRasterizer`) for `.xcassets` icons and logos.
- **`Sources/SDK/`** — Clean-room implementations of `SwiftUI`, `UIKit`, `CoreGraphics` (real RGBA/grayscale `CGContext`, `CGPath`, clip masks), `PikiLinuxFoundation` (`FoundationNetworking` + `FoundationXML` + `CFRunLoop` + `LocalizedStringResource`), and 16 system shims (`OSLog`, `Network`, `ImageIO`, `CryptoKit`, `Security`, `AuthenticationServices`, `PhotosUI`, `CoreText`, `UserNotifications`, `StoreKit`, `AVFoundation`, `CoreML`, `DeviceCheck`, `MarketplaceKit`, `SafariServices`, `UniformTypeIdentifiers`).
- **`Sources/PikiBuild`** — `PBXProjParser`, `XCConfigParser`, `InfoPlistExpander`, `AssetCatalogGenerator` (`.xcassets` + `.xcstrings`), `PackageStager`, `SDKCompiler`, `AppCompiler` (with `.app` bundle assembly), `TestRunner`, and `CompatAnalyzer`.
- **`Sources/PikiViewer`** — Lightweight POSIX HTTP server serving modular Web UI assets (`Resources/index.html`, `styles.css`, `renderer.js`, `app.js`) via `Bundle.module`.
- **`Sources/piki`** — CLI entry point (`Commands`, `ArgParser`, `SimLauncher`).

---

## Development & Testing

```bash
# Run all 5 Piki test suites (Layout, Runtime, Raster/SVG, Build, End-to-End)
swift test

# Build release CLI
swift build -c release --product piki

# Run the full test suite on Linux via Docker
docker run --rm -v "$PWD:/piki" -w /piki swift:6.3-noble swift test
```

## License

MIT — see [LICENSE](LICENSE).
