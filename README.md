<div align="center">

<img src="https://raw.githubusercontent.com/Sonerbt/Andromeda/main/Geranium/Assets.xcassets/AppIcon.appiconset/geranium.png" width="150" style="border-radius: 32px;" />

# Andromeda
### The Ultimate iOS Utility — by son3ra1n

[![iOS](https://img.shields.io/badge/iOS-15.0%2B-indigo.svg?style=for-the-badge&logo=apple)](https://github.com/Sonerbt/Andromeda)
[![TrollStore](https://img.shields.io/badge/Requires-TrollStore-purple.svg?style=for-the-badge)](https://github.com/opa334/TrollStore)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue.svg?style=for-the-badge)](LICENSE)
[![Version](https://img.shields.io/badge/Version-2.6.0-green.svg?style=for-the-badge)](https://github.com/iBobbySun/Andromeda/releases)

**Andromeda** is a powerful, modern iOS utility app featuring location simulation, system cleaning, daemon management, and much more — all wrapped in a stunning glassmorphism UI.

</div>

---

## ✨ Features

### 🌍 LocSim Pro — Advanced Location Simulator
- **🕹️ Real-time Joystick** — Move your GPS instantly with 4 speed modes (Walk, Run, Bike, Car)
- **🛣️ Route Simulation** — Follow paths automatically with speed multipliers
- **📂 GPX Support** — Import your own route files for automated movement
- **📱 App Profiles** — Custom location presets per app (Tinder, PoGo, etc.)
- **🎛️ Quick Menu** — New sidebar for instant tool access
- **⭐ Favorites v2** — One-tap location saving
- **⏱️ Auto-Stop Timer** — Automatically turn off LocSim (15m to 2h)

### 🧹 Cleaner & Analyzer
- **📊 Storage Dashboard** — Beautiful interactive donut chart for storage breakdown
- **🧹 System Cleaner** — Clean junk, caches, and temp files with real-time progress
- **⚙️ Configurable Filters** — Minimum file size control and Safe Mode

### 🚩 Utilities
- **Daemons Manager** — Enable / Disable system daemons safely
- **Supervise** — Device oversight and supervision tools
- **ByeTime** — Disable Screen Time restrictions (iCloud supported)

---

## 🆕 What's New in v2.6.0

For full details, see [CHANGELOG.md](CHANGELOG.md).

- **🌐 China Coordinate Offset Fix & Overseas Compatibility**: Unified internal storage, favorites, app profiles, route points, and `CLSimulationManager` output on standard **WGS-84**; eliminated double GCJ-02 shift bugs; upgraded boundary detection (Mainland China + Hainan polygon excluding HK/Macau/Taiwan/overseas with zero shift abroad); added iterative GCJ-02 ↔ WGS-84 (< 0.01m), BD-09 conversion, quick coordinate paste, Share Extension sync, and a configurable correction toggle (`Auto / Off / Always`) in Settings.
- **🛣️ Route Favorites & Fine-Grained Speed Control**: Save Apple Maps and full-track GPX routes (with WGS-84 / GCJ-02 / BD-09 source CRS selection) to Favorites for one-tap offline replay; refined navigation speed slider to `0.1x` increments (**5 km/h** steps in driving mode, 5–500 km/h).
- **⭐ Enhanced Favorites Management**: Search places directly via `MKLocalSearch` when adding favorites; swipe left on saved locations or routes to **Edit** or **Delete** (including editing coordinates/CRS, travel mode, default speed, and recalculating/replacing route paths with Apple Maps).
- **🇨🇳 Simplified Chinese Localization**: Added 215+ `zh-Hans` translations across LocSim, Navigation, Favorites, Settings, Quick Menu, and Joystick views, plus fixed the in-app language picker reset bug (`System Default` supported).

---

## 🎥 Demo Video

<div align="center">
  <p>Click the image below to watch Andromeda's realistic route simulation in action:</p>

  [![Watch the video](Media/locsim_main.png)](https://github.com/Sonerbt/Andromeda/raw/main/Media/route_simulation.mov)

  *(Clicking will open the video in a new tab)*
</div>

---

## 📱 Screenshots

<div align="center">
  <h3>✨ New v2.5.2 Features</h3>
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

1. Download the latest `Andromeda_v2.6.0.tipa` from the [**Releases**](https://github.com/iBobbySun/Andromeda/releases) page.
2. Open **TrollStore** on your iPhone.
3. Tap **+** and select the downloaded file.
4. Tap **Install**.
5. Launch **Andromeda** from your home screen. 🌌

---

## 🛠 Building from Source

```bash
# Clone the repository
git clone https://github.com/Sonerbt/Andromeda.git
cd Andromeda

# Open in Xcode
open Geranium.xcodeproj

# Build for your device (requires macOS + Xcode 15+)
# Set scheme to "Geranium" and target to a generic iOS device
```

---

## 📜 Acknowledgments

Andromeda was **inspired by and built upon** the excellent work of:

| Project | Author | Contribution |
|---------|--------|-------------|
| [Geranium](https://github.com/c22dev/Geranium) | [c22dev](https://github.com/c22dev) | Original project & core architecture |
| [Geranium](https://github.com/BomberFish/Geranium) | [BomberFish](https://github.com/BomberFish) | Daemon listing |

---

## 📄 License

This project is licensed under the **GNU General Public License v3.0** — see the [LICENSE](LICENSE) file for details.

---

<div align="center">

Made with ❤️ and 🌌 by **son3ra1n**

*"Reach for the stars."*

⭐ **Star this repo if you find it useful!**

</div>
