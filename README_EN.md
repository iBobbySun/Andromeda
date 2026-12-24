<div align="center">

<img src="Geranium/Assets.xcassets/AppIcon.appiconset/geranium.png" width="150" style="border-radius: 32px;" />

# Andromeda
### The Ultimate iOS Utility — Enhanced Fork of son3ra1n's Andromeda

<p><a href="README.md">简体中文</a> | <b>English</b></p>

[![iOS](https://img.shields.io/badge/iOS-15.0%2B-indigo.svg?style=for-the-badge&logo=apple)](https://github.com/iBobbySun/Andromeda)
[![TrollStore](https://img.shields.io/badge/Requires-TrollStore-purple.svg?style=for-the-badge)](https://github.com/opa334/TrollStore)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=for-the-badge)](LICENSE.md)
[![Version](https://img.shields.io/badge/Version-2.7.2-green.svg?style=for-the-badge)](https://github.com/iBobbySun/Andromeda/releases)

**Andromeda** is a powerful, modern iOS utility app featuring location simulation, route navigation, system cleaning, daemon management, and much more — all wrapped in a glassmorphism UI.

</div>

---

## 🆕 What's New in v2.7.2

For full release notes, see [CHANGELOG.md](CHANGELOG.md).

- **➕ Scheduled Task Add Entry**: Added a clearly labeled **Add Scheduled Task** row above the scheduled task list and switched the trailing toolbar group to `.navigationBarTrailing`, fixing the `+` button not rendering on iOS 15 alongside Batch Import; added an accessibility label, zh-Hans localization, and updated the user guide.

<details>
<summary>Previous highlights in v2.7.1 / v2.7.0 / v2.6.11 / v2.6.10 / v2.6.9 / v2.6.8 / v2.6.7 / v2.6.6 / v2.6.5 / v2.6.4 / v2.6.3 / v2.6.2 / v2.6.0 (Scheduled Task Add Entry / Refactoring / Static Core / 147 Tests / Scheduled Route Map / Live Speed / Batch Import / Scheduled Location / On-Map Route Controls / Sort / Markers / Start-Stop / China CRS Fix)</summary>

- **v2.7.1**:
  - **📍 Scheduled Tasks & Route Fixes**: Fixed manual coordinates being double-converted in the scheduled editor, added comma-decimal input, and cancelled stale search callbacks; changing endpoints or travel mode now invalidates the old route, with explicit selection-version tracking replacing async suppression.
  - **🎮 Simulation Conflicts & State Sync**: Starting map-tap, joystick, favorite, bookmark, or App Profile simulation now stops conflicting local route playback and daemon-held simulation; fixed expired one-off tasks being re-enabled, catch-up stop state, and App Profiles Stop All.
  - **🛠️ Tooling & Cleaner Hardening**: ByeTime now reports preference restore failures; DaemonMan caches labels and fixes Cancel/Reset behavior; Cleaner adds case-insensitive, symlink-aware sensitive path checks; RootHelper uninstall/self-cleanup covers RootHide `.jbroot-*` paths; the share extension save flow is async-safe.
  - **🌐 Other**: Reinstalls the daemon when the helper fingerprint changes, tolerates malformed favorite entries, fixes language picker initialization, adds localization strings, and labels the storage estimate clearly.

- **v2.7.0**:
  - **🧱 Static Core Package `AndromedaCore` & 147 Automated Tests**: Extracted coordinate transforms, GPX parsing, schedule/conflict engines, route interpolation/simplification, batch import parsing, favorite models, Cleaner path planning, and plist coding into a UI-free static Swift Package (88 Swift tests), paired with shared `TestVectors/` and Objective-C host tests in `RootHelperTests/` (59 tests).
  - **🧩 Full App, UI & RootHelper Modularization with Zero Swift Warnings**: Decoupled settings, storage, playback, Daemon v4 client, and plist services; split `ScheduledLocationsView`, `FavoritesView`, `RouteSimView`, and `LocSimView` with a unified `AppNavigationContainer`; split `RootHelper/main.m` into focused modules, aligned the Share Extension to iOS 15.0, and kept protocol v4 and on-disk formats 100% compatible.
  - **🛡️ Permission/Safety Hardening & UI Fixes**: Fixed the `GeraniumRootHelper` `daemonperm` permission bug and file exit codes/strcmp guard; hardened `PlistService` backup staging, ByeTime/DaemonMan error alerts, and Cleaner safe-path validation; fixed bookmark index shifts, double GCJ-02 offsets, saved-route endpoint population, and iOS 15 stack navigation.

- **v2.6.11**:
  - **🗺️ Live Scheduled Route Map Overlay (Protocol v4)**: Displays the active scheduled route polyline, start/destination pins, and 1 Hz moving marker directly on the main map; upgrades the daemon to protocol v4 with seamless **Pause / Resume** support (zero-jump resume).
  - **🎛️ Unified On-Map Route Controls**: Reuses the bottom-left `Pause / Resume`, `Stop Route`, and progress capsule controls for running scheduled routes; stopping returns to real GPS while keeping the route previewed with `Start Route` + `Clear Route`; adds **Show on Map / View on Map** in Scheduled Location and syncs active scheduled route status inside the Route sheet.
  - **📍 Locate Button Fix & Read-Only Daemon Health**: Centers on the active moving/simulated position or real GPS without popping up `"Error"` dialogs, persists local stop timestamps across relaunches, and replaces the side-effectful "Test Daemon Now" button with read-only heartbeat info (PID, protocol version, timestamp).

- **v2.6.10**:
  - **⚡ Live Speed Adjustment for Active Scheduled Routes (Protocol v3)**: Added a live 0.1x–10.0x speed slider right inside the Active Scheduled Route banner with seamless, zero-jump speed transitions, real-time ETA recalculation, saved task speed persistence, and an upcoming-task overlap hint.
  - **🔒 Active Task Guards & Map State Sync**: Blocks disabling, deleting, conflict-disabling, or batch-replacing a currently running scheduled task until manually stopped; ensures stopping cleanly restores real GPS on both daemon and app sides and keeps the main map Start/Stop quick-menu button in sync with daemon-driven simulation (including destination hold after arrival).
  - **📋 Batch Import Template & UI Fixes**: "Template" now lists all current Favorites in `#` comments for easy reference; fixed `"Save"` Chinese mistranslation, fixed saving an in-progress one-off route task, removed redundant `"Next:"` labels on one-off/paused tasks, and auto-disables completed one-off tasks.

- **v2.6.9**:
  - **📋 Batch Import for Scheduled Tasks**: Added a Batch Import entry in Scheduled Location with a `|`-delimited plain-text template supporting **Location / Route / Stop** tasks. Reference saved Favorites by name or enter coordinates directly (configurable default CRS with explicit `wgs84:` / `gcj02:` / `bd09:` overrides).
  - **✅ Strict Validation & Conflict Detection**: Validates syntax, places, repeat rules, dates, and route parameters line by line, sequentially calculates `MKDirections` routes, and checks intra-batch and existing-task time overlaps — blocking import until all errors and conflicts are fixed.
  - **🔁 Append / Replace & Export**: Supports Append (default) and Replace Existing (with confirmation and live conflict re-check), plus Template, Paste, Export Current, Copy, Clear, and tap-to-copy Favorites reference rows.

- **v2.6.8**:
  - **🛣️ Scheduled Route**: Added a **Scheduled Route** action inside the schedule editor with start/destination selection (address search, pasted/manual coordinates with CRS selection, favorites, and swap), Walking/Cycling/Driving modes, **0.1x – 10.0x speed multiplier**, alternate routes, live duration & arrival time preview, and an optional **Stop Simulation on Arrival** toggle.
  - **⚠️ Overlap Detection & Single-Task Mutex**: Detects time overlaps across once/daily/weekly schedules including midnight wrap-around; shows live warnings in the editor and prompts to **delay start / disable conflicting tasks / modify time** when saving or re-enabling, plus an active route progress banner with a Stop button and conflict badges in the task list.
  - **🛡️ Daemon Protocol v2**: `GeraniumRootHelper` replays simplified WGS-84 routes offline at 1 Hz with a single-slot mutex, restart resume, and in-window catch-up; older running daemons auto-upgrade when installing the new app.

- **v2.6.7**:
  - **🧹 Repository maintenance**: RootHelper source is now vendored directly into the main repository (no git submodule); cloning or downloading the ZIP includes the full source. Features are unchanged from v2.6.6.

- **v2.6.6**:
  - **⏰ Scheduled Location (LaunchDaemon)**: Added a Scheduled Location quick-menu entry that switches or stops the simulated location at a fixed time — once / daily / weekly with multi-weekday selection. Tasks run through a resident launchd daemon, so they **keep working after the app is swiped away**; edits hot-reload within 5 seconds without reinstalling.
  - **🛡️ RootHide / jailbreak support**: Resolves the real hidden jbroot (`.jbroot-*`) and uses its launchctl to install the daemon; app and daemon share tasks/state through the App Group container, verified on iOS 15.4 Dopamine (RootHide) + TrollStore.
  - **🔍 Diagnostics & test**: Scheduled Location shows daemon state, heartbeat, last result, log view/copy and Test Daemon Now, and catches up missed tasks within 12 hours when the app opens.

- **v2.6.5**:
  - **🔀 Unified Saved Routes Management Across Navigation Picker & Favorites**: The **Saved Routes** picker inside **Andromeda Navigation** now shares `SavedRoutesListView` and `EditRouteSheet` with the main **Favorites → Routes** tab, supporting **Sort / Done** drag reordering, swipe-to-**Edit** (with route recalculation) / **Delete**, long-press context menu, and consistent travel-mode cards while keeping one-tap loading into the navigation panel (iOS 15+ compatible).

- **v2.6.4**:
  - **🛣️ On-Map Route Start / Pause / Stop Controls**: Added bottom-left **Start Route** / **Pause & Resume** / **Stop Route** capsules with live progress percentage directly on the map; stopping a route now keeps the polyline and endpoint pins so you can restart anytime until you tap **Clear Route**.
  - **↕️ Manual Reordering in Favorites (Locations & Routes)**: Added a **Sort / Done** toolbar toggle in both Locations and Routes tabs with iOS 15-compatible drag handles and persistent ordering.
  - **🚩 Start & Destination Map Markers for Routes**: Selected Apple Maps, GPX, and saved routes now display green **Start Point** and red checkered **Destination** pins on the map during preview and active simulation.

- **v2.6.3**:
  - **⏯️ Dynamic Start / Stop Quick-Menu Toggle**: The map floating quick-menu button dynamically toggles between red **Stop** (`location.slash.fill`) while simulating and green **Start** (`play.fill`) when stopped, remembering the last simulated coordinate so you can resume single-point simulation in one tap (synced across map tap, search, favorites, joystick, route simulation, and app profiles).

- **v2.6.2**:
  - **⭐ Pick Favorite Locations for Route Start / Destination**: In **Andromeda Navigation**, both Start Point and Destination now feature a **Favorites** picker with search (plus Saved Route recalculation support and consolidated iOS 15/16 modal state).
  - **🧹 Clear Unstarted Planned Route**: Added a **Clear Route** button on both the bottom-left map overlay and the navigation sheet whenever a planned route is displayed before starting simulation (without interrupting active single-point spoofing).
  - **🎯 One-Tap Return to Real GPS**: Added a bottom-right **My Location** button on the map that centers the viewport on your real GPS coordinate without starting or stopping location simulation.

- **v2.6.0**:
  - **🌐 China Coordinate Offset Fix & Overseas Compatibility**: Unified internal storage, favorites, app profiles, route points, and `CLSimulationManager` output on standard **WGS-84**; eliminated double GCJ-02 shift bugs; upgraded boundary detection (Mainland China + Hainan polygon excluding HK/Macau/Taiwan/overseas with zero shift abroad); added iterative GCJ-02 ↔ WGS-84 (< 0.01m), BD-09 conversion, quick coordinate paste, Share Extension sync, and a configurable correction toggle (`Auto / Off / Always`) in Settings.
  - **🛣️ Route Favorites & Fine-Grained Speed Control**: Save Apple Maps and full-track GPX routes (with WGS-84 / GCJ-02 / BD-09 source CRS selection) to Favorites for one-tap offline replay; refined navigation speed slider to `0.1x` increments (**5 km/h** steps in driving mode, 5–500 km/h).
  - **⭐ Enhanced Favorites Management**: Search places directly via `MKLocalSearch` when adding favorites; swipe left on saved locations or routes to **Edit** or **Delete** (including editing coordinates/CRS, travel mode, default speed, and recalculating/replacing route paths with Apple Maps).
  - **🇨🇳 Simplified Chinese Localization**: Added 215+ `zh-Hans` translations across LocSim, Navigation, Favorites, Settings, Quick Menu, and Joystick views, plus fixed the in-app language picker reset bug (`System Default` supported).

</details>

---

## ✨ Features

### 🌍 LocSim Pro — Advanced Location Simulator
- **🗺️ Accurate CRS & Global Compatibility** — Automatic Mainland China GCJ-02 correction with zero-shift support for Hong Kong, Macau, Taiwan, and all overseas regions
- **🕹️ Real-time Joystick** — Move your GPS instantly with 4 speed modes (Walk, Run, Bike, Car)
- **🛣️ Route Simulation** — Follow Apple Maps routes automatically with `0.1x`-stepped speed multipliers (5 km/h precision in driving mode)
- **📂 GPX Support** — Import GPX files with WGS-84 / GCJ-02 / BD-09 CRS selection and full-track replay
- **⭐ Favorites v2 (Locations & Routes)** — Search places, enter coordinates manually, swipe left to edit locations or routes (including recalculating route paths)
- **📱 App Profiles** — Custom location presets per app (with coordinate conversion)
- **🎛️ Quick Menu** — Sidebar for instant tool access
- **⏱️ Auto-Stop Timer** — Automatically turn off LocSim (15m to 2h)
- **⏰ Scheduled Location** — Switch or stop the simulated location at a set time (once / daily / weekly), even after the app is swiped away

### 🧹 Cleaner & Analyzer
- **📊 Storage Dashboard** — Interactive donut chart for storage breakdown
- **🧹 System Cleaner** — Clean junk, caches, and temp files with real-time progress
- **⚙️ Configurable Filters** — Minimum file size control and Safe Mode

### 🚩 Utilities
- **Daemons Manager** — Enable / Disable system daemons safely
- **Supervise** — Device oversight and supervision tools
- **ByeTime** — Disable Screen Time restrictions (iCloud supported)

---

## 📖 User Guide

See [docs/USER_GUIDE.md](docs/USER_GUIDE.md) for the complete user guide (Simplified Chinese), including setup, feature walkthroughs, coordinate systems, and troubleshooting.

---

## 🎥 Demo Video

<div align="center">
  <p>Click the image below to watch Andromeda's route simulation in action:</p>

  [![Watch the video](Media/locsim_main.png)](https://github.com/iBobbySun/Andromeda/raw/main/Media/route_simulation.mov)

  *(Clicking will open the video in a new tab)*
</div>

---

## 📱 Screenshots

<div align="center">
  <h3>✨ App Previews</h3>
  <table style="border: none;">
    <tr>
      <td align="center"><b>Storage Analyzer</b><br/><img src="Assets/Screenshots/storage_analyzer.png" width="220" /></td>
      <td align="center"><b>Cleaner (Result)</b><br/><img src="Assets/Screenshots/cleaner_success.png" width="220" /></td>
      <td align="center"><b>LocSim Pro</b><br/><img src="Assets/Screenshots/locsim_pro.png" width="220" /></td>
    </tr>
  </table>

  <h3>📱 App Interface</h3>
  <table style="border: none;">
    <tr>
      <td align="center"><b>Search</b><br/><img src="Media/locsim_search.png" width="180" /></td>
      <td align="center"><b>Route Selection</b><br/><img src="Media/cleaner_view.png" width="180" /></td>
      <td align="center"><b>Route Details</b><br/><img src="Media/settings_view.png" width="180" /></td>
      <td align="center"><b>Map View</b><br/><img src="Media/locsim_main.png" width="180" /></td>
    </tr>
  </table>
</div>

---

## 🚀 Installation

### Requirements
- **iOS 15.0 - 17.0** (TrollStore supported versions)
- [TrollStore](https://github.com/opa334/TrollStore) installed on your device

### Steps

1. Download the latest `Andromeda_v2.7.2.tipa` from the [**Releases**](https://github.com/iBobbySun/Andromeda/releases) page.
2. Open **TrollStore** on your iPhone.
3. Tap **+** and select the downloaded `.tipa` file.
4. Tap **Install**.
5. Launch **Andromeda** from your home screen. 🌌

---

## 🛠 Building from Source

```bash
# Clone the repository
git clone https://github.com/iBobbySun/Andromeda.git
cd Andromeda

# Open in Xcode
open Geranium.xcodeproj

# Build for your device (requires macOS + Xcode 15+)
# Set scheme to "Geranium", Release configuration, and target to Any iOS Device
```

---

## 📜 Acknowledgments

Andromeda was **inspired by and built upon** the excellent work of:

| Project | Author | Contribution |
|---------|--------|-------------|
| [Andromeda](https://github.com/Son3ra1n/Andromeda) | [son3ra1n](https://github.com/Son3ra1n) | Upstream Andromeda fork & LocSim Pro features |
| [Geranium](https://github.com/c22dev/Geranium) | [c22dev](https://github.com/c22dev) | Original project & core architecture |
| [Geranium](https://github.com/BomberFish/Geranium) | [BomberFish](https://github.com/BomberFish) | Daemon listing |

---

## 📄 License

This project is licensed under the **GNU General Public License v3.0** — see the [LICENSE.md](LICENSE.md) file for details.

---

<div align="center">

*"Reach for the stars."*

⭐ **Star this repo if you find it useful!**

</div>
