# Skala

[![Skala's window under the menu bar of a Mac, over a blue scale with one mark at 8%](site/public/share.png)](https://erca-labs.github.io/skala/)

A free, simple and beautiful monitor for your Mac. It sits in the menu bar and shows CPU, memory, battery and more at a glance.

Skala is Swedish for scale, the marks you measure by.

[Download the latest version](https://github.com/erca-labs/skala/releases/latest/download/Skala.dmg). It works on Apple silicon and Intel, with macOS 14 or newer.
Your Mac stops it the first time, because Apple hasn't checked the app. Choose Done, then open System Settings, go to
Privacy & Security, and click Open Anyway.

- **Clean native design** — Tabular digits, hairline dividers, subtle semantic color, zero visual noise, adaptive Light & Dark Mode.
- **Free & open source** — MIT licensed, zero telemetry, zero external dependencies.
- **Low overhead** — Lightweight menu bar polling; per-process sampling runs only while a process list is visible. Live surfaces are plain AppKit/CoreGraphics (SwiftUI is used only for the settings forms), and the main window is fully released when closed.
- **Deeply customizable** — Choose, reorder, and restyle every menu bar item with a live preview. Toggle and reorder popover cards, pick an accent palette, switch presets, and export/import your config as JSON.

## What It Monitors

- **CPU** — Total, user/system split, load averages, live sparkline, expandable per-core grid.
- **Memory** — Used/total, pressure level, Active / Wired / Compressed / Cached breakdown, swap usage.
- **Battery** — Charge, time remaining, live wattage draw, cycle count, health percentage, temperature.
- **Disk** — Real data-volume capacity (`/System/Volumes/Data`) and live read/write throughput.
- **Network** — Live download/upload throughput, dual sparkline, active interface, local IP, session totals.
- **Thermal & GPU** — macOS thermal state, GPU utilization (when exposed by `IOAccelerator`), and best-effort CPU temperature.
- **Processes** — Top CPU and Memory processes with app icons, one-click Reveal in Finder, and safe Quit / Force Quit.
- **Diagnostics Prompt Builder** — Generates a clean, local Markdown prompt with your live snapshot (Explain CPU & RAM, Find Optimizations, or Health Check) ready to paste into any assistant. Local IP and executable paths are off by default.

## Build & Run

Requires macOS 14+ and Swift 6 / Xcode 16+.

```bash
# Quick build & package into dist/Skala.app
chmod +x scripts/build-app.sh
./scripts/build-app.sh

# Launch
open dist/Skala.app

# Build dist/Skala.dmg to share, for both Apple silicon and Intel
./scripts/build-app.sh --dmg

# Check the numbers against the Mac you are on
swift test
```

Or open `Package.swift` directly in Xcode.

## Keyboard Shortcuts (Popover & Windows)

- `⌘D` — Open Full Dashboard window
- `⌘,` — Open Settings & Live Menu Bar Customizer
- `⌘1` / `⌘2` — Switch between Overview and Processes
- `⌘R` — Refresh now
- `⌘Q` — Quit Skala

## Configuration Export / Import

In **Settings → About & Config**, you can copy/export your layout, menu bar widgets, and theme as a JSON file, or import someone else's preset.

## Design

Read [docs/brand.md](docs/brand.md) before changing how Skala looks or sounds. The landing page is plain files in `site/public`. It goes to [erca-labs.github.io/skala](https://erca-labs.github.io/skala/)
when you run ["Landing page"](https://github.com/erca-labs/skala/actions/workflows/pages.yml).

## License

MIT
